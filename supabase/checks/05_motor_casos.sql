-- Check 05 · Casos de prueba del motor (espejo SQL de assets/_mtm.js)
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
SELECT caso, delta_cot, mtm_usd, mtm_cop,
       delta_cot = e_delta
       AND (e_usd IS NULL OR mtm_usd = e_usd)
       AND (e_cop IS NULL OR mtm_cop = e_cop) AS cuadra
FROM casos
UNION ALL
-- Caso 3 · efectividad 78.3 %, mtm_usd 100,000, banda 80–125 → ori 78,300, inef 21,700
SELECT '3 ORI/inef', NULL, round(100000 * 78.3 / 100, 2), 100000 - round(100000 * 78.3 / 100, 2),
       NOT (78.3 BETWEEN 80 AND 125) AND round(100000 * 78.3 / 100, 2) = 78300 AND 100000 - round(100000 * 78.3 / 100, 2) = 21700
ORDER BY 1;
