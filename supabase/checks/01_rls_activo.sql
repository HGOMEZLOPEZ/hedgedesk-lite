-- Check 01 · RLS activo en todas las tablas de hedge
-- Esperado: 10 filas, todas con rls = true
SELECT c.relname AS tabla, c.relrowsecurity AS rls
FROM pg_class c
JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname = 'hedge' AND c.relkind IN ('r','p')
ORDER BY c.relrowsecurity, c.relname;
