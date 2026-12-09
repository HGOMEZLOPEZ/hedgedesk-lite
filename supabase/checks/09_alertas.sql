-- Check 09 · Alertas (correr después de 009). Solo lectura.
-- En el SQL Editor se ve todo (sin RLS); en la app cada usuario ve solo su empresa.
--
-- Primera tabla: la vista existe con security_invoker y su GRANT.
--   Esperado: security_invoker = true · authenticated SELECT = true · anon SELECT = false
-- Segunda tabla: las alertas de hoy. Esperado si se corre el 08/12/2026 con los
-- datos de prueba actuales (puede variar si ya capturaron o aprobaron precios):
--   alta   cobertura_vence  COB-2026-003   vence en 11 días
--   alta   fuera_banda      COB-2026-001   efectividad 78.30 % (valoración del 07/12)
--   media  cobertura_vence  COB-2026-007   19 días · COB-2026-002   24 días
--   media  factura_vence    FA-SEED-031    19 días · FA-SEED-035    29 días
--   media  precio_faltante  ZS, ZM, USDCOP (el maíz del 08/12 sí está aprobado)
--   baja   cobertura_vence  COB-2026-001   44 días
--   info   sin_partida      COB-2026-004
--   info   por_aprobar      cobertura (1) y factura (1); precios si hay capturas pendientes
--   Ninguna de sobrecobertura ni de sin_valoracion.

SELECT 'vista' AS que,
       (SELECT 'security_invoker = ' || coalesce((SELECT option_value FROM pg_options_to_table(c.reloptions) WHERE option_name = 'security_invoker'), 'false')
          FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
         WHERE n.nspname = 'hedge' AND c.relname = 'v_alerta') AS valor
UNION ALL
SELECT 'authenticated SELECT', has_table_privilege('authenticated', 'hedge.v_alerta', 'SELECT')::text
UNION ALL
SELECT 'anon SELECT', has_table_privilege('anon', 'hedge.v_alerta', 'SELECT')::text;

SELECT severidad, tipo, codigo, titulo, dias, detalle
FROM hedge.v_alerta
ORDER BY orden, tipo, dias NULLS LAST, codigo;
