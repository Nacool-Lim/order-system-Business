BEGIN;
ALTER TABLE business_private.shops ADD COLUMN shipping_fee integer NOT NULL DEFAULT 0 CHECK(shipping_fee BETWEEN 0 AND 100000), ADD COLUMN free_shipping_threshold integer NOT NULL DEFAULT 0 CHECK(free_shipping_threshold BETWEEN 0 AND 10000000), ADD COLUMN delivery_method text NOT NULL DEFAULT '', ADD COLUMN payment_method text NOT NULL DEFAULT '';
ALTER TABLE business_private.orders ADD COLUMN shipping_fee integer NOT NULL DEFAULT 0, ADD COLUMN delivery_method text NOT NULL DEFAULT '', ADD COLUMN payment_method text NOT NULL DEFAULT '';
CREATE OR REPLACE FUNCTION business_private.store(p_slug text) RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT jsonb_build_object('id',s.id,'name',s.name,'slug',s.slug,'status',s.status,'color',s.color,'description',s.description,'shipping_fee',s.shipping_fee,'free_shipping_threshold',s.free_shipping_threshold,'delivery_method',s.delivery_method,'payment_method',s.payment_method,'products',coalesce((SELECT jsonb_agg(jsonb_build_object('id',p.id,'name',p.name,'price',p.price) ORDER BY p.name) FROM business_private.products p WHERE p.shop_id=s.id AND p.active),'[]'::jsonb)) FROM business_private.shops s WHERE s.slug=p_slug;
$$;
CREATE OR REPLACE FUNCTION business_private.checkout(p_slug text,p_request uuid,p_customer jsonb,p_items jsonb) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE s business_private.shops; old business_private.orders; i jsonb; p business_private.products; q integer; amount integer:=0; lines jsonb:='[]'; receipt business_private.orders; fp jsonb; delivery_fee integer:=0;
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
  RETURN jsonb_build_object('orderId',old.id,'number',old.number,'total',old.total,'duplicate',true,'shippingFee',old.shipping_fee,'subtotal',old.total-old.shipping_fee,'deliveryMethod',old.delivery_method,'paymentMethod',old.payment_method);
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
 delivery_fee:=CASE WHEN amount>=s.free_shipping_threshold THEN 0 ELSE s.shipping_fee END;
 INSERT INTO business_private.orders(shop_id,request_id,fingerprint,customer,items,total,shipping_fee,delivery_method,payment_method) VALUES(s.id,p_request,fp,p_customer,lines,amount+delivery_fee,delivery_fee,s.delivery_method,s.payment_method) RETURNING * INTO receipt;
 RETURN jsonb_build_object('orderId',receipt.id,'number',receipt.number,'total',receipt.total,'shippingFee',delivery_fee,'subtotal',amount,'deliveryMethod',s.delivery_method,'paymentMethod',s.payment_method,'duplicate',false);
END; $$;

COMMIT;
