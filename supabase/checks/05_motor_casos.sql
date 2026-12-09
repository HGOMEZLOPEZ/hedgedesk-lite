-- Check 05 · Casos de prueba del motor (espejo SQL de assets/_mtm.js)
-- Requiere la 012 (hedge.fn_particion_niif9). La función auxiliar vive en pg_temp:
-- desaparece al cerrar la sesión y no deja nada en la base.
CREATE OR REPLACE FUNCTION pg_temp.check05_error(p_mtm numeric, p_ef numeric, p_tipo text) RETURNS text
LANGUAGE plpgsql AS $$
BEGIN
  PERFORM hedge.fn_particion_niif9(p_mtm, p_ef, p_tipo);
  RETURN 'no falló';
EXCEPTION WHEN OTHERS THEN
  RETURN SQLERRM;
END $$;

-- Una sola tabla. Deben cuadrar EXACTO con CLAUDE.md. Columna "cuadra" = true en todas.
WITH casos AS (
  SELECT '1 soya Long'            AS caso, r.delta_cot, r.mtm_usd, r.mtm_cop, 16.5::numeric AS e_delta, 6600.00::numeric AS e_usd, 27621000.00::numeric AS e_cop
  FROM hedge.fn_resultado_intrinseco('futuro', 'Long', 1342, NULL, 1358.50, 50000, 80, 0.01, 'agricola', 4185) r
  UNION ALL
  SELECT '2 FX Short', r.delta_cot, r.mtm_usd, r.mtm_cop, 5, 2508.96, 10500000.00
  FROM hedge.fn_resultado_intrinseco('fx_forward', 'Short', 4190, NULL, 4185, 2100000, 100, NULL, 'divisa', 4185) r
  UNION ALL
  SELECT '2b FX Long importador', r.delta_cot, r.mtm_usd, r.mtm_cop, -5, -2508.96, -10500000.00
  FROM hedge.fn_resultado_intrinseco('fx_forward', 'Long', 4190, NULL, 4185, 2100000, 100, NULL, 'divisa', 4185) r
  UNION ALL
  SELECT '4a put spot 500', r.delta_cot, NULL, NULL, 0, NULL, NULL
  FROM hedge.fn_resultado_intrinseco('opcion_put', 'Long', 480, NULL, 500, 1, 100, 0.01, 'agricola', 4185) r
  UNION ALL
  SELECT '4b put spot 460', r.delta_cot, NULL, NULL, 20, NULL, NULL
  FROM hedge.fn_resultado_intrinseco('opcion_put', 'Long', 480, NULL, 460, 1, 100, 0.01, 'agricola', 4185) r
  UNION ALL
  SELECT '5a collar spot 492.75', r.delta_cot, NULL, NULL, 0, NULL, NULL
  FROM hedge.fn_resultado_intrinseco('collar', 'Long', 460, 500, 492.75, 1, 100, 0.01, 'agricola', 4185) r
  UNION ALL
  SELECT '5b collar spot 520', r.delta_cot, NULL, NULL, 20, NULL, NULL
  FROM hedge.fn_resultado_intrinseco('collar', 'Long', 460, 500, 520, 1, 100, 0.01, 'agricola', 4185) r
  UNION ALL
  SELECT '5c collar spot 440', r.delta_cot, NULL, NULL, -20, NULL, NULL
  FROM hedge.fn_resultado_intrinseco('collar', 'Long', 460, 500, 440, 1, 100, 0.01, 'agricola', 4185) r
)
SELECT caso, delta_cot, mtm_usd, mtm_cop, NULL::numeric AS ori_usd, NULL::numeric AS resultados_usd,
       delta_cot = e_delta
       AND (e_usd IS NULL OR mtm_usd = e_usd)
       AND (e_cop IS NULL OR mtm_cop = e_cop) AS cuadra
FROM casos
UNION ALL
-- Caso 3 · Partición NIIF 9 (migración 012): lower of en flujo de efectivo; valor razonable todo a resultados
SELECT p.caso, NULL, p.mtm, NULL, r.ori_usd, r.inefectivo_usd, r.ori_usd = p.e_ori AND r.inefectivo_usd = p.e_res
FROM (VALUES
  ('3a flujo 78.3 %',        10000::numeric,  78.3::numeric, 'flujo_efectivo',  10000.00::numeric,     0.00::numeric),
  ('3b flujo 100 %',         10000,          100,            'flujo_efectivo',  10000.00,              0.00),
  ('3c flujo 110 %',         10000,          110,            'flujo_efectivo',   9090.91,            909.09),
  ('3d flujo 130 %',         10000,          130,            'flujo_efectivo',   7692.31,           2307.69),
  ('3e flujo −10,000 125 %', -10000,         125,            'flujo_efectivo',  -8000.00,          -2000.00),
  ('3f valor razonable 95 %', 10000,          95,            'valor_razonable',     0.00,          10000.00),
  ('3h no designada',        -1234.56,       100,            'no_designada',        0.00,          -1234.56),
  ('7e flujo 333.33 %',          0.05,       333.33,         'flujo_efectivo',      0.02,              0.03)
) p(caso, mtm, ef, tipo, e_ori, e_res)
CROSS JOIN LATERAL hedge.fn_particion_niif9(p.mtm, p.ef, p.tipo) r
UNION ALL
-- Caso 3g · efectividad 0 → rechazada con mensaje claro
SELECT '3g efectividad 0 rechazada', NULL, NULL, NULL, NULL, NULL,
       (SELECT CASE WHEN m LIKE '%mayor que cero%' THEN true ELSE false END
          FROM (SELECT pg_temp.check05_error(10000, 0, 'flujo_efectivo') m) x)
ORDER BY 1;
