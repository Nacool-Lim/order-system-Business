-- Run on a test/new business DB. Everything below is rolled back.
BEGIN;
INSERT INTO auth.users(id,email,email_confirmed_at) VALUES('11111111-1111-4111-8111-111111111111','manager-a@example.invalid',now()),('22222222-2222-4222-8222-222222222222','manager-b@example.invalid',now());
INSERT INTO business_private.shops(id,slug,name,status) VALUES('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','test-a','測試 A','open'),('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','test-b','測試 B','open');
INSERT INTO business_private.members VALUES('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','11111111-1111-4111-8111-111111111111'),('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','22222222-2222-4222-8222-222222222222');
INSERT INTO business_private.products(id,shop_id,name,price) VALUES('aaaaaaaa-1111-4111-8111-111111111111','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','A 餐',80),('bbbbbbbb-2222-4222-8222-222222222222','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','B 餐',90);
SET LOCAL ROLE anon;
SELECT public.business_checkout('test-a','33333333-3333-4333-8333-333333333333','{"name":"測試","phone":"0900000000","address":"測試地址"}','[{"id":"aaaaaaaa-1111-4111-8111-111111111111","qty":2}]') AS original_order;
SELECT public.business_checkout('test-a','33333333-3333-4333-8333-333333333333','{"name":"測試","phone":"0900000000","address":"測試地址"}','[{"id":"aaaaaaaa-1111-4111-8111-111111111111","qty":2}]') AS duplicate_order;
DO $$ BEGIN
 BEGIN PERFORM public.business_checkout('test-a',gen_random_uuid(),'{"name":"測試","phone":"0900000000","address":"測試地址"}','[{"id":"bbbbbbbb-2222-4222-8222-222222222222","qty":1}]');RAISE EXCEPTION 'TEST FAILED: cross-shop product accepted';EXCEPTION WHEN OTHERS THEN IF SQLERRM<>'餐點已下架或不屬於此店' THEN RAISE; END IF;END;
 IF has_table_privilege('anon','business_private.orders','SELECT') THEN RAISE EXCEPTION 'TEST FAILED: anonymous order access';END IF;
 IF has_function_privilege('anon','public.business_manage(text,uuid,jsonb)','EXECUTE') THEN RAISE EXCEPTION 'TEST FAILED: anonymous management';END IF;
END $$;
RESET ROLE;
SELECT set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
SET LOCAL ROLE authenticated;
DO $$ DECLARE r jsonb;BEGIN
 r:=public.business_manage('list');
 IF jsonb_array_length(r->'shops')<>1 OR r->'shops'->0->>'slug'<>'test-a' THEN RAISE EXCEPTION 'TEST FAILED: other shop visible';END IF;
 BEGIN PERFORM public.business_manage('detail','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');RAISE EXCEPTION 'TEST FAILED: other shop accessible';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 BEGIN PERFORM public.business_manage('settings','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','{"status":"closed"}');RAISE EXCEPTION 'TEST FAILED: other shop changed';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 BEGIN PERFORM public.business_manage('create',NULL,'{"slug":"forbidden","name":"forbidden"}');RAISE EXCEPTION 'TEST FAILED: manager created company';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 PERFORM public.business_manage('settings','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','{"status":"closed"}');
 BEGIN PERFORM public.business_checkout('test-a',gen_random_uuid(),'{"name":"測試","phone":"0900000000","address":"測試地址"}','[{"id":"aaaaaaaa-1111-4111-8111-111111111111","qty":1}]');RAISE EXCEPTION 'TEST FAILED: closed shop accepted order';EXCEPTION WHEN OTHERS THEN IF SQLERRM<>'店家目前暫停接單' THEN RAISE;END IF;END;
END $$;
RESET ROLE;
DO $$ BEGIN IF (SELECT count(*) FROM business_private.orders WHERE shop_id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa')<>1 THEN RAISE EXCEPTION 'TEST FAILED: duplicate order';END IF;IF (SELECT total FROM business_private.orders WHERE shop_id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa')<>160 THEN RAISE EXCEPTION 'TEST FAILED: server total';END IF;END $$;
SELECT 'PASS: anonymous permissions, server prices, idempotency, cross-shop products, member isolation, management authorization, store closure' AS result;
ROLLBACK;
