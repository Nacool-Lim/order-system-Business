BEGIN;
CREATE TABLE business_private.order_notifications(
 order_id uuid PRIMARY KEY REFERENCES business_private.orders(id),
 status text NOT NULL DEFAULT 'pending' CHECK(status IN ('pending','sending','sent','failed','uncertain','cancelled')),
 attempts integer NOT NULL DEFAULT 0, available_at timestamptz NOT NULL DEFAULT now(),
 claim_id uuid, locked_at timestamptz, sent_at timestamptz, message_id bigint,
 last_error text, updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX notification_ready ON business_private.order_notifications(available_at) WHERE status IN ('pending','failed');
ALTER TABLE business_private.order_notifications ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON business_private.order_notifications FROM PUBLIC,anon,authenticated;
-- Trigger is transactional: rollback of the order also removes the outbox row.
CREATE FUNCTION business_private.enqueue_notification() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN INSERT INTO business_private.order_notifications(order_id) VALUES(NEW.id);RETURN NEW;END;$$;
REVOKE ALL ON FUNCTION business_private.enqueue_notification() FROM PUBLIC,anon,authenticated;
CREATE TRIGGER order_notification_outbox AFTER INSERT ON business_private.orders FOR EACH ROW EXECUTE FUNCTION business_private.enqueue_notification();

-- Only backend service_role may claim a job. SKIP LOCKED prevents concurrent sends.
CREATE FUNCTION business_private.claim_notification(p_order uuid,p_slugs text[]) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE job business_private.order_notifications; result jsonb;
BEGIN
 UPDATE business_private.order_notifications SET status='uncertain',last_error='DELIVERY_UNCONFIRMED',updated_at=now()
 WHERE status='sending' AND locked_at<now()-interval '5 minutes';
 UPDATE business_private.order_notifications n SET status='cancelled',updated_at=now()
 FROM business_private.orders o WHERE o.id=n.order_id AND o.status='cancelled' AND n.status IN ('pending','failed');
 SELECT n.* INTO job FROM business_private.order_notifications n
 JOIN business_private.orders o ON o.id=n.order_id JOIN business_private.shops s ON s.id=o.shop_id
 WHERE (p_order IS NULL OR n.order_id=p_order) AND s.slug=ANY(p_slugs) AND n.status IN ('pending','failed')
 AND n.available_at<=now() AND n.attempts<5 AND o.status<>'cancelled'
 ORDER BY n.available_at,n.order_id LIMIT 1 FOR UPDATE OF n SKIP LOCKED;
 IF NOT FOUND THEN RETURN NULL;END IF;
 UPDATE business_private.order_notifications SET status='sending',claim_id=gen_random_uuid(),locked_at=now(),attempts=attempts+1,updated_at=now()
 WHERE order_id=job.order_id RETURNING * INTO job;
 SELECT jsonb_build_object('claimId',job.claim_id,'orderId',o.id,'number',o.number,'shopSlug',s.slug,'shopName',s.name,
 'customer',o.customer,'items',o.items,'total',o.total,'shippingFee',o.shipping_fee,'deliveryMethod',o.delivery_method,'paymentMethod',o.payment_method,'createdAt',o.created_at)
 INTO result FROM business_private.orders o JOIN business_private.shops s ON s.id=o.shop_id WHERE o.id=job.order_id;
 RETURN result;
END;$$;
CREATE FUNCTION business_private.finish_notification(p_order uuid,p_claim uuid,p_status text,p_message bigint DEFAULT NULL,p_error text DEFAULT NULL,p_delay integer DEFAULT 60)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF p_status NOT IN ('sent','failed','uncertain') THEN RAISE EXCEPTION 'Invalid notification state';END IF;
 UPDATE business_private.order_notifications SET status=p_status,message_id=p_message,last_error=left(p_error,100),
 sent_at=CASE WHEN p_status='sent' THEN now() ELSE NULL END,
 available_at=now()+make_interval(secs=>greatest(60,least(coalesce(p_delay,60),86400))),updated_at=now()
 WHERE order_id=p_order AND claim_id=p_claim AND status='sending';
 RETURN FOUND;
END;$$;
CREATE FUNCTION public.business_claim_notification(p_order uuid DEFAULT NULL,p_slugs text[] DEFAULT '{}') RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path='' AS $$ SELECT business_private.claim_notification(p_order,p_slugs);$$;
CREATE FUNCTION public.business_finish_notification(p_order uuid,p_claim uuid,p_status text,p_message bigint DEFAULT NULL,p_error text DEFAULT NULL,p_delay integer DEFAULT 60) RETURNS boolean LANGUAGE sql SECURITY INVOKER SET search_path='' AS $$ SELECT business_private.finish_notification(p_order,p_claim,p_status,p_message,p_error,p_delay);$$;
GRANT USAGE ON SCHEMA business_private TO service_role;
REVOKE ALL ON FUNCTION business_private.claim_notification(uuid,text[]),business_private.finish_notification(uuid,uuid,text,bigint,text,integer),public.business_claim_notification(uuid,text[]),public.business_finish_notification(uuid,uuid,text,bigint,text,integer) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION business_private.claim_notification(uuid,text[]),business_private.finish_notification(uuid,uuid,text,bigint,text,integer),public.business_claim_notification(uuid,text[]),public.business_finish_notification(uuid,uuid,text,bigint,text,integer) TO service_role;
COMMIT;

BEGIN;
CREATE OR REPLACE FUNCTION business_private.manage(p_action text,p_shop uuid DEFAULT NULL,p_data jsonb DEFAULT '{}') RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE result jsonb; s business_private.shops; uid uuid;
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION '請先登入' USING ERRCODE='42501'; END IF;
 IF p_action='list' THEN
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.created_at),'[]') INTO result FROM business_private.shops x WHERE business_private.can_manage(x.id);
  RETURN jsonb_build_object('shops',result,'isAdmin',business_private.is_admin());
 END IF;
 IF p_action='create' THEN
  IF NOT business_private.is_admin() THEN RAISE EXCEPTION '僅總管理員可以建立店家' USING ERRCODE='42501'; END IF;
  INSERT INTO business_private.shops(slug,name) VALUES(p_data->>'slug',p_data->>'name') RETURNING * INTO s;
  RETURN to_jsonb(s);
 END IF;
 IF NOT business_private.can_manage(p_shop) THEN RAISE EXCEPTION '無此店家管理權限' USING ERRCODE='42501'; END IF;
 IF p_action='detail' THEN
  SELECT jsonb_build_object('products',coalesce((SELECT jsonb_agg(to_jsonb(p) ORDER BY p.name) FROM business_private.products p WHERE p.shop_id=p_shop),'[]'),'orders',coalesce((SELECT jsonb_agg(to_jsonb(o) - 'fingerprint' - 'request_id') FROM (SELECT * FROM business_private.orders WHERE shop_id=p_shop ORDER BY created_at DESC LIMIT 100) o),'[]'),'notifications',coalesce((SELECT jsonb_agg(jsonb_build_object('order_id',n.order_id,'status',n.status,'attempts',n.attempts,'last_error',n.last_error,'sent_at',n.sent_at)) FROM business_private.order_notifications n JOIN business_private.orders no ON no.id=n.order_id WHERE no.shop_id=p_shop),'[]'),'members',CASE WHEN business_private.is_admin() THEN coalesce((SELECT jsonb_agg(jsonb_build_object('id',u.id,'email',u.email)) FROM business_private.members m JOIN auth.users u ON u.id=m.user_id WHERE m.shop_id=p_shop),'[]') ELSE '[]'::jsonb END) INTO result;
  RETURN result;
 ELSIF p_action='retry_notification' THEN
  IF NOT EXISTS(SELECT 1 FROM business_private.orders WHERE shop_id=p_shop AND id=(p_data->>'id')::uuid AND status<>'cancelled') THEN RAISE EXCEPTION '找不到可通知訂單'; END IF;
  UPDATE business_private.order_notifications SET status='pending',attempts=0,available_at=now(),claim_id=NULL,updated_at=now()
  WHERE order_id=(p_data->>'id')::uuid AND (status IN ('pending','failed') OR (status='uncertain' AND coalesce((p_data->>'confirmUncertain')::boolean,false)));
  IF NOT FOUND THEN RAISE EXCEPTION '通知已送出、傳送中或需先確認狀態';END IF;
 ELSIF p_action='settings' THEN
  UPDATE business_private.shops SET status=coalesce(p_data->>'status',status),name=coalesce(p_data->>'name',name),color=coalesce(p_data->>'color',color),description=coalesce(p_data->>'description',description) WHERE id=p_shop;
 ELSIF p_action='product' THEN
  IF p_data->>'id' IS NULL THEN
   INSERT INTO business_private.products(shop_id,name,price) VALUES(p_shop,p_data->>'name',(p_data->>'price')::integer);
  ELSE
   UPDATE business_private.products SET name=coalesce(p_data->>'name',name),price=coalesce((p_data->>'price')::integer,price),active=coalesce((p_data->>'active')::boolean,active) WHERE shop_id=p_shop AND id=(p_data->>'id')::uuid;
   IF NOT FOUND THEN RAISE EXCEPTION '找不到餐點'; END IF;
  END IF;
 ELSIF p_action='order' THEN
  UPDATE business_private.orders SET status=p_data->>'status' WHERE shop_id=p_shop AND id=(p_data->>'id')::uuid;
  IF NOT FOUND THEN RAISE EXCEPTION '找不到訂單'; END IF;
 ELSIF p_action IN ('member','remove_member') THEN
  IF NOT business_private.is_admin() THEN RAISE EXCEPTION '僅總管理員可以指派權限' USING ERRCODE='42501'; END IF;
  SELECT id INTO uid FROM auth.users WHERE lower(email)=lower(p_data->>'email') AND email_confirmed_at IS NOT NULL;
  IF uid IS NULL THEN RAISE EXCEPTION '此 Email 尚未註冊並驗證'; END IF;
  IF p_action='member' THEN INSERT INTO business_private.members VALUES(p_shop,uid) ON CONFLICT DO NOTHING;
  ELSE DELETE FROM business_private.members WHERE shop_id=p_shop AND user_id=uid; END IF;
 ELSE RAISE EXCEPTION '不支援的操作'; END IF;
 RETURN jsonb_build_object('success',true);
END; $$;
COMMIT;
