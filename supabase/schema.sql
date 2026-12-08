BEGIN;
CREATE SCHEMA IF NOT EXISTS business_private;
REVOKE ALL ON SCHEMA business_private FROM PUBLIC,anon,authenticated;
GRANT USAGE ON SCHEMA business_private TO anon,authenticated;
CREATE TABLE business_private.admins(email text PRIMARY KEY CHECK(email=lower(email)));
CREATE TABLE business_private.shops(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), slug text UNIQUE NOT NULL CHECK(slug ~ '^[a-z0-9][a-z0-9-]{1,48}$'),
 name text NOT NULL CHECK(length(name) BETWEEN 1 AND 100), status text NOT NULL DEFAULT 'closed' CHECK(status IN ('open','stop','closed')),
 color text NOT NULL DEFAULT '#147d64' CHECK(color ~ '^#[0-9a-fA-F]{6}$'), description text NOT NULL DEFAULT '',
 created_at timestamptz NOT NULL DEFAULT now());
CREATE TABLE business_private.members(shop_id uuid REFERENCES business_private.shops(id), user_id uuid REFERENCES auth.users(id) ON DELETE CASCADE, PRIMARY KEY(shop_id,user_id));
CREATE INDEX ON business_private.members(user_id);
CREATE TABLE business_private.products(id uuid PRIMARY KEY DEFAULT gen_random_uuid(), shop_id uuid NOT NULL REFERENCES business_private.shops(id), name text NOT NULL CHECK(length(name) BETWEEN 1 AND 150), price integer NOT NULL CHECK(price BETWEEN 0 AND 1000000), active boolean NOT NULL DEFAULT true, UNIQUE(shop_id,id));
CREATE TABLE business_private.orders(id uuid PRIMARY KEY DEFAULT gen_random_uuid(), shop_id uuid NOT NULL REFERENCES business_private.shops(id), request_id uuid NOT NULL, fingerprint jsonb NOT NULL, number bigint GENERATED ALWAYS AS IDENTITY, customer jsonb NOT NULL, items jsonb NOT NULL, total integer NOT NULL, status text NOT NULL DEFAULT 'pending' CHECK(status IN ('pending','accepted','completed','cancelled')), created_at timestamptz NOT NULL DEFAULT now(), UNIQUE(shop_id,request_id));
CREATE INDEX ON business_private.orders(shop_id,created_at DESC);
ALTER TABLE business_private.admins ENABLE ROW LEVEL SECURITY;
ALTER TABLE business_private.shops ENABLE ROW LEVEL SECURITY;
ALTER TABLE business_private.members ENABLE ROW LEVEL SECURITY;
ALTER TABLE business_private.products ENABLE ROW LEVEL SECURITY;
ALTER TABLE business_private.orders ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON ALL TABLES IN SCHEMA business_private FROM anon,authenticated;
-- Privileged code stays in an unexposed schema. Every management call checks identity
-- against auth.users and the membership tables; user-editable JWT metadata is unused.
CREATE FUNCTION business_private.is_admin() RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT auth.uid() IS NOT NULL AND EXISTS(SELECT 1 FROM business_private.admins a JOIN auth.users u ON lower(u.email)=a.email WHERE u.id=auth.uid() AND u.email_confirmed_at IS NOT NULL);
$$;
CREATE FUNCTION business_private.can_manage(p_shop uuid) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT auth.uid() IS NOT NULL AND (business_private.is_admin() OR EXISTS(SELECT 1 FROM business_private.members WHERE shop_id=p_shop AND user_id=auth.uid()));
$$;
CREATE FUNCTION business_private.store(p_slug text) RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT jsonb_build_object('id',s.id,'name',s.name,'slug',s.slug,'status',s.status,'color',s.color,'description',s.description,'products',coalesce((SELECT jsonb_agg(jsonb_build_object('id',p.id,'name',p.name,'price',p.price) ORDER BY p.name) FROM business_private.products p WHERE p.shop_id=s.id AND p.active),'[]'::jsonb)) FROM business_private.shops s WHERE s.slug=p_slug;
$$;
-- Public guest checkout is intentionally allowed; no order reads are exposed to guests.
CREATE FUNCTION business_private.checkout(p_slug text,p_request uuid,p_customer jsonb,p_items jsonb) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE s business_private.shops; old business_private.orders; i jsonb; p business_private.products; q integer; amount integer:=0; lines jsonb:='[]'; receipt business_private.orders; fp jsonb;
BEGIN
 IF p_request IS NULL OR p_customer IS NULL OR p_items IS NULL OR jsonb_typeof(p_customer)<>'object' OR jsonb_typeof(p_items)<>'array' THEN RAISE EXCEPTION '訂單格式錯誤'; END IF;
 IF jsonb_array_length(p_items) NOT BETWEEN 1 AND 50 OR pg_column_size(p_customer)>10000 THEN RAISE EXCEPTION '訂單內容過長'; END IF;
 IF length(trim(coalesce(p_customer->>'name',''))) NOT BETWEEN 1 AND 100 OR length(trim(coalesce(p_customer->>'phone',''))) NOT BETWEEN 5 AND 50 OR length(trim(coalesce(p_customer->>'address',''))) NOT BETWEEN 1 AND 500 OR length(coalesce(p_customer->>'remark',''))>2000 THEN RAISE EXCEPTION '請填寫姓名、電話及地址'; END IF;
 SELECT * INTO s FROM business_private.shops WHERE slug=p_slug FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION '找不到店家'; END IF;
 fp:=jsonb_build_object('customer',p_customer,'items',p_items);
 PERFORM pg_advisory_xact_lock(hashtextextended(s.id::text||p_request::text,0));
 SELECT * INTO old FROM business_private.orders WHERE shop_id=s.id AND request_id=p_request;
 IF FOUND THEN
  IF old.fingerprint<>fp THEN RAISE EXCEPTION '請重新確認訂單內容'; END IF;
  RETURN jsonb_build_object('orderId',old.id,'number',old.number,'total',old.total,'duplicate',true);
 END IF;
 IF s.status<>'open' THEN RAISE EXCEPTION '店家目前暫停接單'; END IF;
 FOR i IN SELECT value FROM jsonb_array_elements(p_items) LOOP
  IF (i->>'qty') IS NULL OR (i->>'qty') !~ '^[0-9]{1,3}$' THEN RAISE EXCEPTION '數量錯誤'; END IF;
  q:=(i->>'qty')::integer;
  IF q NOT BETWEEN 1 AND 99 THEN RAISE EXCEPTION '數量須為 1 到 99'; END IF;
  SELECT * INTO p FROM business_private.products WHERE shop_id=s.id AND id=(i->>'id')::uuid AND active FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION '餐點已下架或不屬於此店'; END IF;
  amount:=amount+p.price*q;
  lines:=lines||jsonb_build_array(jsonb_build_object('id',p.id,'name',p.name,'price',p.price,'qty',q));
 END LOOP;
 INSERT INTO business_private.orders(shop_id,request_id,fingerprint,customer,items,total) VALUES(s.id,p_request,fp,p_customer,lines,amount) RETURNING * INTO receipt;
 RETURN jsonb_build_object('orderId',receipt.id,'number',receipt.number,'total',amount,'duplicate',false);
END; $$;
CREATE FUNCTION business_private.manage(p_action text,p_shop uuid DEFAULT NULL,p_data jsonb DEFAULT '{}') RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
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
  SELECT jsonb_build_object('products',coalesce((SELECT jsonb_agg(to_jsonb(p) ORDER BY p.name) FROM business_private.products p WHERE p.shop_id=p_shop),'[]'),'orders',coalesce((SELECT jsonb_agg(to_jsonb(o) - 'fingerprint' - 'request_id') FROM (SELECT * FROM business_private.orders WHERE shop_id=p_shop ORDER BY created_at DESC LIMIT 100) o),'[]'),'members',CASE WHEN business_private.is_admin() THEN coalesce((SELECT jsonb_agg(jsonb_build_object('id',u.id,'email',u.email)) FROM business_private.members m JOIN auth.users u ON u.id=m.user_id WHERE m.shop_id=p_shop),'[]') ELSE '[]'::jsonb END) INTO result;
  RETURN result;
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
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA business_private FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION business_private.store(text),business_private.checkout(text,uuid,jsonb,jsonb) TO anon,authenticated;
GRANT EXECUTE ON FUNCTION business_private.manage(text,uuid,jsonb) TO authenticated;
CREATE FUNCTION public.business_store(p_slug text) RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path='' AS $$ SELECT business_private.store(p_slug); $$;
CREATE FUNCTION public.business_checkout(p_slug text,p_request uuid,p_customer jsonb,p_items jsonb) RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path='' AS $$ SELECT business_private.checkout(p_slug,p_request,p_customer,p_items); $$;
CREATE FUNCTION public.business_manage(p_action text,p_shop uuid DEFAULT NULL,p_data jsonb DEFAULT '{}') RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path='' AS $$ SELECT business_private.manage(p_action,p_shop,p_data); $$;
REVOKE ALL ON FUNCTION public.business_store(text),public.business_checkout(text,uuid,jsonb,jsonb),public.business_manage(text,uuid,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.business_store(text),public.business_checkout(text,uuid,jsonb,jsonb) TO anon,authenticated;
GRANT EXECUTE ON FUNCTION public.business_manage(text,uuid,jsonb) TO authenticated;
INSERT INTO business_private.admins VALUES('kjes79007@gmail.com');
INSERT INTO business_private.shops(slug,name) VALUES('new-dagang','新大港香腸'),('lin-mama','林媽媽雞排'),('ginza-pudding','銀座布丁');
COMMIT;
BEGIN;
CREATE FUNCTION business_private.directory() RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$ SELECT coalesce(jsonb_agg(jsonb_build_object('name',name,'slug',slug,'status',status) ORDER BY created_at),'[]') FROM business_private.shops; $$;
REVOKE ALL ON FUNCTION business_private.directory() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION business_private.directory() TO anon,authenticated;
CREATE FUNCTION public.business_directory() RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path='' AS $$ SELECT business_private.directory(); $$;
REVOKE ALL ON FUNCTION public.business_directory() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.business_directory() TO anon,authenticated;
COMMIT;
