-- Check 01 · RLS activo en todas las tablas de public
-- Esperado: 0 filas
SELECT tablename
FROM pg_tables
WHERE schemaname = 'public' AND NOT rowsecurity
ORDER BY tablename;

-- Referencia: las 11 tablas con RLS
SELECT tablename, rowsecurity
FROM pg_tables
WHERE schemaname = 'public'
ORDER BY tablename;
