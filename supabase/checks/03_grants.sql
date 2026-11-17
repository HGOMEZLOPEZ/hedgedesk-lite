-- Check 03 · GRANTs

-- 3a · anon sin privilegios sobre tablas de public. Esperado: 0 filas
SELECT table_name, privilege_type
FROM information_schema.role_table_grants
WHERE grantee = 'anon' AND table_schema = 'public';

-- 3b · anon sin funciones ejecutables en public. Esperado: 0 filas
SELECT routine_name
FROM information_schema.routine_privileges
WHERE grantee = 'anon' AND specific_schema = 'public';

-- 3c · Matriz de authenticated. Esperado:
--   empresa, profiles                      SELECT, UPDATE
--   commodity, contraparte, contrato_compra,
--   factura, precio_mercado, cobertura, novedad   DELETE, INSERT, SELECT, UPDATE
--   transaccion_derivado                   SELECT
--   valoracion_mtm                         INSERT, SELECT
--   v_posicion_vigente                     SELECT
SELECT table_name, string_agg(privilege_type, ', ' ORDER BY privilege_type) AS privilegios
FROM information_schema.role_table_grants
WHERE grantee = 'authenticated' AND table_schema = 'public'
GROUP BY table_name
ORDER BY table_name;

-- 3d · Funciones ejecutables por authenticated. Esperado exactamente:
--   fn_resultado_intrinseco, hoy_bogota, is_admin, is_operador_or_admin, my_empresa_id, my_rol
SELECT DISTINCT routine_name
FROM information_schema.routine_privileges
WHERE grantee = 'authenticated' AND specific_schema = 'public'
ORDER BY routine_name;
