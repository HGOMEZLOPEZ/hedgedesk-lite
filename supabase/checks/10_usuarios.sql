-- Check 10 · Usuarios (correr después de 010). Solo lectura.
-- Esperado:
--   función usuarios_empresa        · security definer = true · search_path = ''
--   authenticated EXECUTE           · true
--   anon EXECUTE                    · false
--   v_alerta por aprobar            · en el SQL Editor (sin usuario) cuenta todos los pendientes,
--                                     igual que el check 09: coberturas 1, facturas 1
-- En el SQL Editor usuarios_empresa() devuelve 0 filas (no hay usuario con acceso hedge):
-- eso es correcto. La lista con nombres se prueba en la app.

SELECT 'función usuarios_empresa' AS que,
       'security definer = ' || p.prosecdef || ' · ' || COALESCE(array_to_string(p.proconfig, ', '), 'sin search_path') AS valor
FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname = 'hedge' AND p.proname = 'usuarios_empresa'
UNION ALL
SELECT 'authenticated EXECUTE', has_function_privilege('authenticated', 'hedge.usuarios_empresa()', 'EXECUTE')::text
UNION ALL
SELECT 'anon EXECUTE', has_function_privilege('anon', 'hedge.usuarios_empresa()', 'EXECUTE')::text
UNION ALL
SELECT 'v_alerta por aprobar', COALESCE(string_agg(titulo || ' ' || substring(detalle FROM '^\d+'), ' · ' ORDER BY titulo), 'ninguna')
FROM hedge.v_alerta WHERE tipo = 'por_aprobar';
