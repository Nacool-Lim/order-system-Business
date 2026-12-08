BEGIN;
ALTER TABLE business_private.shops ADD COLUMN liff_id text NOT NULL DEFAULT '';
CREATE OR REPLACE FUNCTION business_private.store(p_slug text) RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT jsonb_build_object('id',s.id,'name',s.name,'slug',s.slug,'status',s.status,'color',s.color,'description',s.description,'liffId',s.liff_id,'shipping_fee',s.shipping_fee,'free_shipping_threshold',s.free_shipping_threshold,'delivery_method',s.delivery_method,'payment_method',s.payment_method,'products',coalesce((SELECT jsonb_agg(jsonb_build_object('id',p.id,'name',p.name,'price',p.price) ORDER BY p.name) FROM business_private.products p WHERE p.shop_id=s.id AND p.active),'[]'::jsonb)) FROM business_private.shops s WHERE s.slug=p_slug;
$$;
UPDATE business_private.shops SET liff_id='2013061286-44bXr8fK' WHERE slug='new-dagang';
COMMIT;
