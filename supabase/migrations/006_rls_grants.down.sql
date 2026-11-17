-- Reversa de 006_rls_grants.sql
-- Deja las tablas con RLS desactivado y SIN grants a authenticated (cerrado, no abierto).
DO $$
DECLARE r record;
BEGIN
  FOR r IN SELECT schemaname, tablename, policyname FROM pg_policies WHERE schemaname = 'public' LOOP
    EXECUTE format('DROP POLICY IF EXISTS %I ON %I.%I', r.policyname, r.schemaname, r.tablename);
  END LOOP;
END $$;

ALTER TABLE IF EXISTS public.empresa              DISABLE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS public.profiles             DISABLE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS public.commodity            DISABLE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS public.contraparte          DISABLE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS public.contrato_compra      DISABLE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS public.factura              DISABLE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS public.precio_mercado       DISABLE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS public.cobertura            DISABLE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS public.novedad              DISABLE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS public.transaccion_derivado DISABLE ROW LEVEL SECURITY;
ALTER TABLE IF EXISTS public.valoracion_mtm       DISABLE ROW LEVEL SECURITY;

REVOKE ALL ON ALL TABLES    IN SCHEMA public FROM anon, authenticated;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA public FROM anon, authenticated;
