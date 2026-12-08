BEGIN;
DO $$ DECLARE sausage uuid; intestine uuid; r jsonb; req uuid:=gen_random_uuid(); customer jsonb:='{"name":"系統測試，不出貨","phone":"0900000000","address":"測試地址，不出貨"}'; lines jsonb;
BEGIN
 SELECT p.id INTO sausage FROM business_private.products p JOIN business_private.shops s ON s.id=p.shop_id WHERE s.slug='new-dagang' AND p.price=250;
 SELECT p.id INTO intestine FROM business_private.products p JOIN business_private.shops s ON s.id=p.shop_id WHERE s.slug='new-dagang' AND p.price=225;
 lines:=jsonb_build_array(jsonb_build_object('id',sausage,'qty',1,'price',1),jsonb_build_object('id',intestine,'qty',1));
 r:=public.business_checkout('new-dagang',req,customer,lines);
 IF (r->>'subtotal')::integer<>475 OR (r->>'shippingFee')::integer<>160 OR (r->>'total')::integer<>635 THEN RAISE EXCEPTION 'FAILED: mixed order shipping or trusted prices'; END IF;
 r:=public.business_checkout('new-dagang',req,customer,lines);
 IF NOT (r->>'duplicate')::boolean OR (r->>'total')::integer<>635 THEN RAISE EXCEPTION 'FAILED: duplicate receipt';END IF;
 r:=public.business_checkout('new-dagang',gen_random_uuid(),customer,jsonb_build_array(jsonb_build_object('id',sausage,'qty',12)));
 IF (r->>'shippingFee')::integer<>0 OR (r->>'total')::integer<>3000 THEN RAISE EXCEPTION 'FAILED: exact free-shipping threshold';END IF;
 IF NOT EXISTS(SELECT 1 FROM business_private.orders WHERE id=(r->>'orderId')::uuid AND delivery_method='黑貓冷凍宅配' AND payment_method='貨到付款' AND shipping_fee=0) THEN RAISE EXCEPTION 'FAILED: fulfillment snapshot';END IF;
END $$;
SELECT 'PASS: trusted pricing, 160 shipping, exactly 3000 free shipping, duplicate receipt, fulfillment stored' AS result;
ROLLBACK;
