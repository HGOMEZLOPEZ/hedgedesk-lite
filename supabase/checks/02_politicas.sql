-- Check 02 · Políticas RLS

-- 2a · Listado completo (para comparar con docs/fase0-diseno.md §3)
SELECT tablename, policyname, cmd, roles, qual, with_check
FROM pg_policies
WHERE schemaname = 'public'
ORDER BY tablename, cmd, policyname;

-- 2b · Políticas abiertas o para public/anon. Esperado: 0 filas
SELECT tablename, policyname, cmd, roles
FROM pg_policies
WHERE schemaname = 'public'
  AND (qual = 'true' OR with_check = 'true'
       OR roles::text ILIKE '%public%' OR roles::text ILIKE '%anon%');

-- 2c · Conteo por tabla y comando. Esperado:
--   transaccion_derivado: solo SELECT · valoracion_mtm: SELECT, INSERT
--   empresa, profiles: SELECT, UPDATE · el resto: SELECT, INSERT, UPDATE, DELETE
SELECT tablename, string_agg(cmd::text, ', ' ORDER BY cmd) AS comandos
FROM pg_policies
WHERE schemaname = 'public'
GROUP BY tablename
ORDER BY tablename;

-- 2d · Políticas del bucket soportes. Esperado: 2 (SELECT, INSERT)
SELECT policyname, cmd, roles
FROM pg_policies
WHERE schemaname = 'storage' AND tablename = 'objects' AND policyname LIKE 'soportes_%';
