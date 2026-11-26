-- Check 02 · Políticas RLS de hedge y del bucket hedge-soportes
-- Una sola tabla. Esperado:
--   ninguna fila con alerta = 'ABIERTA'
--   config: SELECT, UPDATE · transaccion_derivado: SELECT · valoracion_mtm: INSERT, SELECT
--   commodity, contraparte, contrato_compra, factura, precio_mercado, cobertura, novedad: DELETE, INSERT, SELECT, UPDATE
--   storage.objects (hedge-soportes): INSERT, SELECT
SELECT p.schemaname || '.' || p.tablename AS tabla,
       string_agg(p.cmd::text, ', ' ORDER BY p.cmd) AS comandos,
       count(*) AS politicas,
       CASE WHEN bool_or(p.qual = 'true' OR p.with_check = 'true' OR p.roles::text ~ '(public|anon)')
            THEN 'ABIERTA' ELSE 'ok' END AS alerta
FROM pg_policies p
WHERE p.schemaname = 'hedge'
   OR (p.schemaname = 'storage' AND p.tablename = 'objects' AND p.policyname LIKE 'hedge_soportes_%')
GROUP BY p.schemaname, p.tablename
ORDER BY 1;
