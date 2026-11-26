-- Check 04 · Funciones y triggers de hedge
-- Una sola tabla. Esperado:
--   ninguna fila con estado 'SIN search_path'
--   triggers: los de captura, flujo, aprobación, validación, empresa, updated_at,
--             inmutabilidad y auditoría por tabla (referencia)
--   ningún trigger de hedge sobre auth.users
SELECT 'función' AS tipo, p.proname::text AS objeto,
       CASE WHEN p.prosecdef THEN 'security definer' ELSE 'invoker' END
       || CASE WHEN EXISTS (SELECT 1 FROM unnest(COALESCE(p.proconfig, ARRAY[]::text[])) c WHERE c LIKE 'search_path=%')
               THEN ' · search_path fijo' ELSE ' · SIN search_path' END AS estado
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname = 'hedge' AND p.prokind = 'f'
UNION ALL
SELECT 'trigger · ' || c.relname::text, string_agg(t.tgname::text, ', ' ORDER BY t.tgname), count(*)::text || ' triggers'
FROM pg_trigger t
JOIN pg_class c ON c.oid = t.tgrelid
JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname = 'hedge' AND NOT t.tgisinternal
GROUP BY c.relname
UNION ALL
SELECT 'trigger · auth.users', t.tgname::text, 'ejecuta ' || t.tgfoid::regprocedure::text
FROM pg_trigger t
WHERE t.tgrelid = 'auth.users'::regclass AND NOT t.tgisinternal
ORDER BY 1, 2;
