-- SVASTHA OUTDOOR
-- Enable permanent order deletion from Admin.
-- Project reference: umnflheyjhyhjestlplp
-- Only role super_admin may permanently delete orders.
-- The related order_items rows are removed automatically by the existing
-- foreign key ON DELETE CASCADE. QRIS proof files are removed by Admin UI
-- after the database deletion succeeds.

-- 1) A dedicated role checker for destructive actions.
CREATE OR REPLACE FUNCTION public.is_super_admin()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT EXISTS (
    SELECT 1
    FROM public.profiles AS p
    WHERE p.id = (SELECT auth.uid())
      AND p.role = 'super_admin'
  );
$function$;

REVOKE ALL ON FUNCTION public.is_super_admin() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.is_super_admin() TO authenticated;

-- 2) Ensure RLS remains enabled and remove any older permissive DELETE/ALL
-- policy on orders so that another policy cannot bypass the Super Admin rule.
ALTER TABLE public.orders ENABLE ROW LEVEL SECURITY;

DO $block$
DECLARE
  pol record;
BEGIN
  FOR pol IN
    SELECT policyname
    FROM pg_policies
    WHERE schemaname = 'public'
      AND tablename = 'orders'
      AND cmd IN ('DELETE', 'ALL')
  LOOP
    EXECUTE format('DROP POLICY IF EXISTS %I ON public.orders', pol.policyname);
  END LOOP;
END;
$block$;

CREATE POLICY orders_super_admin_delete
ON public.orders
FOR DELETE
TO authenticated
USING (public.is_super_admin());

GRANT DELETE ON public.orders TO authenticated;

-- 3) Allow only Super Admin to remove private QRIS proof files from Storage.
-- Keep read access governed by the existing admin-read policy.
DROP POLICY IF EXISTS payment_proofs_admin_delete ON storage.objects;
DROP POLICY IF EXISTS "admin delete qris proofs" ON storage.objects;
DROP POLICY IF EXISTS payment_proofs_super_admin_delete ON storage.objects;

CREATE POLICY payment_proofs_super_admin_delete
ON storage.objects
FOR DELETE
TO authenticated
USING (
  bucket_id = 'payment-proofs'
  AND public.is_super_admin()
);

-- 4) Refresh PostgREST schema cache.
NOTIFY pgrst, 'reload schema';

-- 5) Verify function permissions and policies.
SELECT
  schemaname,
  tablename,
  policyname,
  roles,
  cmd,
  qual
FROM pg_policies
WHERE (schemaname = 'public' AND tablename = 'orders')
   OR (schemaname = 'storage' AND tablename = 'objects'
       AND policyname = 'payment_proofs_super_admin_delete')
ORDER BY schemaname, tablename, policyname;

SELECT
  grantee,
  privilege_type
FROM information_schema.role_table_grants
WHERE table_schema = 'public'
  AND table_name = 'orders'
  AND grantee = 'authenticated'
  AND privilege_type = 'DELETE';
