-- Check 03 · Privilegios sobre el esquema hedge
-- Una sola tabla. Esperado:
--   esquema · anon USAGE = no · authenticated USAGE = sí
--   anon: ningún objeto
--   authenticated:
--     config                                   SELECT, UPDATE
--     commodity, contraparte, contrato_compra,
--     factura, precio_mercado, cobertura, novedad   DELETE, INSERT, SELECT, UPDATE
--     transaccion_derivado, v_posicion_vigente  SELECT
--     valoracion_mtm                           INSERT, SELECT
--   funciones authenticated: es_admin, es_operador_o_admin, fn_resultado_intrinseco,
--                            hoy_bogota, mi_empresa_id, mi_rol (y ninguna para anon)
SELECT 'esquema' AS tipo, 'hedge' AS objeto,
       'anon USAGE ' || CASE WHEN has_schema_privilege('anon', 'hedge', 'USAGE') THEN 'SÍ (RIESGO)' ELSE 'no' END
       || ' · authenticated USAGE ' || CASE WHEN has_schema_privilege('authenticated', 'hedge', 'USAGE') THEN 'sí' ELSE 'NO' END AS privilegios
UNION ALL
SELECT 'tabla · ' || a.grantee::regrole::text, c.relname::text, string_agg(DISTINCT a.privilege_type, ', ')
FROM pg_class c
JOIN pg_namespace n ON n.oid = c.relnamespace
CROSS JOIN LATERAL aclexplode(c.relacl) a
WHERE n.nspname = 'hedge' AND c.relkind IN ('r','p','v','m')
  AND a.grantee IN ('anon'::regrole, 'authenticated'::regrole)
GROUP BY a.grantee, c.relname
UNION ALL
SELECT 'función · ' || r.rol, p.proname::text, 'EXECUTE'
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
CROSS JOIN (VALUES ('anon'), ('authenticated')) AS r(rol)
WHERE n.nspname = 'hedge' AND p.prokind = 'f' AND has_function_privilege(r.rol, p.oid, 'EXECUTE')
ORDER BY 1, 2;
