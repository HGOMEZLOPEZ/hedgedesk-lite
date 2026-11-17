-- Check 06 · Seed y posiciones vigentes (correr después de 008_seed.sql)

-- 6a · Conteos. Esperado:
--   empresas 1 · commodities 4 · contrapartes 6 · contratos 3 · precios_aprobados 8
--   coberturas 5 (aprobadas 4, pendientes 1) · aperturas_ledger 4 · patas_vigentes 4
--   facturas 4 (aprobadas 3, pendientes 1) · novedades 1
SELECT
  (SELECT count(*) FROM public.empresa)                                            AS empresas,
  (SELECT count(*) FROM public.commodity)                                          AS commodities,
  (SELECT count(*) FROM public.contraparte)                                        AS contrapartes,
  (SELECT count(*) FROM public.contrato_compra)                                    AS contratos,
  (SELECT count(*) FROM public.precio_mercado WHERE status = 'aprobada')           AS precios_aprobados,
  (SELECT count(*) FROM public.cobertura)                                          AS coberturas,
  (SELECT count(*) FROM public.cobertura WHERE status = 'aprobada')                AS coberturas_aprobadas,
  (SELECT count(*) FROM public.cobertura WHERE status = 'pendiente')               AS coberturas_pendientes,
  (SELECT count(*) FROM public.transaccion_derivado WHERE tipo = 'apertura')       AS aperturas_ledger,
  (SELECT count(*) FROM public.v_posicion_vigente)                                 AS patas_vigentes,
  (SELECT count(*) FROM public.factura)                                            AS facturas,
  (SELECT count(*) FROM public.factura WHERE status = 'aprobada')                  AS facturas_aprobadas,
  (SELECT count(*) FROM public.novedad)                                            AS novedades;

-- 6b · Código asignado por el trigger a la cobertura pendiente. Esperado: COB-AAAA-005
SELECT codigo, status, numero_ticket FROM public.cobertura WHERE numero_ticket = 'MRX-20077';

-- 6c · MTM de hoy por posición vigente con el motor SQL. Esperado (TRM 4185):
--   COB-…-001 soya futuro      mtm_usd 6600.00      mtm_cop 27621000.00
--   COB-…-002 maíz collar      mtm_usd 0.00         mtm_cop 0.00
--   COB-…-003 torta swap       mtm_usd 50266.40     mtm_cop 210364884.00
--   COB-…-004 FX forward Long  mtm_usd -2508.96     mtm_cop -10500000.00
SELECT v.codigo, v.tipo_instrumento, v.posicion, v.cantidad_vigente, v.strike, v.strike_2,
       p.precio_spot, t.precio_spot AS trm, r.delta_cot, r.mtm_usd, r.mtm_cop
FROM public.v_posicion_vigente v
JOIN public.cobertura c ON c.id = v.cobertura_id
JOIN public.commodity k ON k.id = c.commodity_id
JOIN public.precio_mercado p ON p.commodity_id = k.id AND p.fecha = public.hoy_bogota() AND p.status = 'aprobada'
JOIN public.commodity kfx ON kfx.empresa_id = c.empresa_id AND kfx.codigo = 'USDCOP'
JOIN public.precio_mercado t ON t.commodity_id = kfx.id AND t.fecha = public.hoy_bogota() AND t.status = 'aprobada'
CROSS JOIN LATERAL public.fn_resultado_intrinseco(c.tipo_instrumento, v.posicion, v.strike, v.strike_2, p.precio_spot,
                                                  v.cantidad_vigente, c.ratio_cobertura_pct, k.factor_a_usd, k.tipo, t.precio_spot) r
ORDER BY v.codigo;

-- 6d · Facturas con estado derivado. Esperado: FA-2026-028 vencida, FA-2026-031 pendiente, FA-2026-019 pagada
SELECT numero_factura, status, status_pago,
       CASE WHEN status_pago = 'pendiente' AND fecha_vencimiento < public.hoy_bogota() THEN 'vencida' ELSE status_pago END AS estado_derivado,
       fecha_vencimiento - public.hoy_bogota() AS dias_al_vencimiento
FROM public.factura
ORDER BY numero_factura;
