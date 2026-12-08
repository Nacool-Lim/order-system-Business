BEGIN;
DO $$ DECLARE r jsonb;j jsonb;again jsonb;id uuid;cid uuid;
BEGIN
 r:=public.business_checkout('new-dagang',gen_random_uuid(),'{"name":"推播交易測試，請勿出貨","phone":"0900000000","address":"測試地址"}',(SELECT jsonb_build_array(jsonb_build_object('id',p.id,'qty',1)) FROM business_private.products p JOIN business_private.shops s ON s.id=p.shop_id WHERE s.slug='new-dagang' AND p.active ORDER BY p.price LIMIT 1));
 id:=(r->>'orderId')::uuid;
 IF (SELECT count(*) FROM business_private.order_notifications WHERE order_id=id)<>1 THEN RAISE EXCEPTION 'FAIL: no transactional outbox';END IF;
 IF has_function_privilege('anon','public.business_claim_notification(uuid,text[])','EXECUTE') OR has_function_privilege('authenticated','public.business_finish_notification(uuid,uuid,text,bigint,text,integer)','EXECUTE') THEN RAISE EXCEPTION 'FAIL: public worker permissions';END IF;
 IF NOT has_function_privilege('service_role','public.business_claim_notification(uuid,text[])','EXECUTE') THEN RAISE EXCEPTION 'FAIL: missing backend permission';END IF;
 j:=public.business_claim_notification(id,ARRAY['other-shop']);IF j IS NOT NULL THEN RAISE EXCEPTION 'FAIL: cross-shop routing';END IF;
 j:=public.business_claim_notification(id,ARRAY['new-dagang']);IF j->>'orderId'<>id::text THEN RAISE EXCEPTION 'FAIL: claim';END IF;
 cid:=(j->>'claimId')::uuid;
 again:=public.business_claim_notification(id,ARRAY['new-dagang']);IF again IS NOT NULL THEN RAISE EXCEPTION 'FAIL: duplicate claim';END IF;
 IF public.business_finish_notification(id,gen_random_uuid(),'sent',42) THEN RAISE EXCEPTION 'FAIL: wrong claim acknowledged';END IF;
 PERFORM public.business_finish_notification(id,cid,'uncertain',NULL,'DELIVERY_UNCONFIRMED');
 IF public.business_claim_notification(id,ARRAY['new-dagang']) IS NOT NULL THEN RAISE EXCEPTION 'FAIL: auto-retry ambiguous delivery';END IF;
 -- Restore job to test a confirmed acknowledgement, entirely within rollback.
 UPDATE business_private.order_notifications SET status='pending',available_at=now() WHERE order_id=id;
 j:=public.business_claim_notification(id,ARRAY['new-dagang']);
 PERFORM public.business_finish_notification(id,(j->>'claimId')::uuid,'sent',42);
 IF (SELECT status FROM business_private.order_notifications WHERE order_id=id)<>'sent' THEN RAISE EXCEPTION 'FAIL: acknowledgement not recorded';END IF;
 IF public.business_claim_notification(id,ARRAY['new-dagang']) IS NOT NULL THEN RAISE EXCEPTION 'FAIL: resent acknowledged message';END IF;
END $$;
SELECT 'PASS: transactional outbox, service-only access, shop routing, exclusive claim, claim identity, uncertainty handling, delivery acknowledgement, no repeated send' AS result;
ROLLBACK;
