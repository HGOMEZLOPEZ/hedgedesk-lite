-- Check 06 · Seed y posiciones vigentes (correr después de 008)
-- Una sola tabla. Esperado:
--   conteos: commodities 4 · contrapartes 6 · contratos 3 · precios aprobados 8 ·
--            coberturas 5 (4 aprobadas, 1 pendiente) · aperturas 4 · patas vigentes 4 ·
--            facturas 4 (3 aprobadas, 1 pendiente) · novedades 1 · config 1
--   MTM de hoy (TRM 4185):
--     soya futuro      mtm_usd 6600.00      mtm_cop 27621000.00
--     maíz collar      mtm_usd 0.00         mtm_cop 0.00
--     torta swap       mtm_usd 50266.40     mtm_cop 210364884.00
--     FX forward Long  mtm_usd -2508.96     mtm_cop -10500000.00
SELECT 1 AS orden, 'conteo' AS tipo, x.objeto, x.valor::text AS valor, '' AS detalle
FROM (VALUES
  ('config',              (SELECT count(*) FROM hedge.config)),
  ('commodities',         (SELECT count(*) FROM hedge.commodity)),
  ('contrapartes',        (SELECT count(*) FROM hedge.contraparte)),
  ('contratos',           (SELECT count(*) FROM hedge.contrato_compra)),
  ('precios aprobados',   (SELECT count(*) FROM hedge.precio_mercado WHERE status = 'aprobada')),
  ('coberturas',          (SELECT count(*) FROM hedge.cobertura)),
  ('coberturas aprobadas',(SELECT count(*) FROM hedge.cobertura WHERE status = 'aprobada')),
  ('coberturas pendientes',(SELECT count(*) FROM hedge.cobertura WHERE status = 'pendiente')),
  ('aperturas en ledger', (SELECT count(*) FROM hedge.transaccion_derivado WHERE tipo = 'apertura')),
  ('patas vigentes',      (SELECT count(*) FROM hedge.v_posicion_vigente)),
  ('facturas',            (SELECT count(*) FROM hedge.factura)),
  ('facturas aprobadas',  (SELECT count(*) FROM hedge.factura WHERE status = 'aprobada')),
  ('novedades',           (SELECT count(*) FROM hedge.novedad))
) AS x(objeto, valor)
UNION ALL
SELECT 2, 'mtm hoy', v.codigo || ' · ' || v.tipo_instrumento || ' ' || v.posicion,
       'mtm_usd ' || r.mtm_usd || ' · mtm_cop ' || r.mtm_cop,
       'spot ' || p.precio_spot || ' · TRM ' || t.precio_spot || ' · strike ' || v.strike || COALESCE(' / ' || v.strike_2, '')
FROM hedge.v_posicion_vigente v
JOIN hedge.cobertura c ON c.id = v.cobertura_id
JOIN hedge.commodity k ON k.id = c.commodity_id
JOIN hedge.precio_mercado p ON p.commodity_id = k.id AND p.fecha = hedge.hoy_bogota() AND p.status = 'aprobada'
JOIN hedge.commodity kfx ON kfx.empresa_id = c.empresa_id AND kfx.codigo = 'USDCOP'
JOIN hedge.precio_mercado t ON t.commodity_id = kfx.id AND t.fecha = hedge.hoy_bogota() AND t.status = 'aprobada'
CROSS JOIN LATERAL hedge.fn_resultado_intrinseco(c.tipo_instrumento, v.posicion, v.strike, v.strike_2, p.precio_spot,
                                                 v.cantidad_vigente, c.ratio_cobertura_pct, k.factor_a_usd, k.tipo, t.precio_spot) r
UNION ALL
SELECT 3, 'cobertura', c.codigo, c.status, c.numero_ticket || ' · vence en ' || (c.fecha_vencimiento - hedge.hoy_bogota()) || ' días'
FROM hedge.cobertura c
UNION ALL
SELECT 4, 'factura', f.numero_factura,
       CASE WHEN f.status_pago = 'pendiente' AND f.fecha_vencimiento < hedge.hoy_bogota() THEN 'vencida' ELSE f.status_pago END,
       'aprobación ' || f.status || ' · vence en ' || (f.fecha_vencimiento - hedge.hoy_bogota()) || ' días'
FROM hedge.factura f
ORDER BY 1, 3;
