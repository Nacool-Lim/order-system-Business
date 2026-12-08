BEGIN;
REVOKE ALL ON FUNCTION public.business_directory() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION business_private.directory() FROM PUBLIC,anon,authenticated;
COMMIT;
