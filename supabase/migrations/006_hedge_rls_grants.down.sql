-- Reversa de 006_hedge_rls_grants.sql
-- Deja las tablas de hedge sin políticas y SIN grants (cerrado, no abierto).
DO $$
DECLARE r record;
BEGIN
  FOR r IN SELECT tablename, policyname FROM pg_policies WHERE schemaname = 'hedge' LOOP
    EXECUTE format('DROP POLICY IF EXISTS %I ON hedge.%I', r.policyname, r.tablename);
  END LOOP;
END $$;

REVOKE ALL ON ALL TABLES    IN SCHEMA hedge FROM PUBLIC, anon, authenticated;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA hedge FROM PUBLIC, anon, authenticated;
REVOKE USAGE ON SCHEMA hedge FROM authenticated;
-- RLS se deja activo: sin políticas ni grants nadie lee nada.
