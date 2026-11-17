-- Check 05 · Casos de prueba del motor (espejo SQL de assets/_mtm.js)
-- Deben cuadrar EXACTO con los de CLAUDE.md.

-- Caso 1 · Soya Long, strike 1342, spot 1358.50, 50,000 bu, ratio 80 %, TRM 4185
-- Esperado: delta_cot 16.500000 · mtm_usd 6600.00 · mtm_cop 27621000.00
SELECT 'caso 1 soya Long' AS caso, *
FROM public.fn_resultado_intrinseco('futuro', 'Long', 1342, NULL, 1358.50, 50000, 80, 0.01, 'agricola', 4185);

-- Caso 2 · FX Short (vendedor de USD), strike 4190, spot 4185, nocional 2,100,000, ratio 100 %
-- Esperado: delta_cot 5.000000 · mtm_cop 10500000.00 · mtm_usd 2508.96
SELECT 'caso 2 FX Short' AS caso, *
FROM public.fn_resultado_intrinseco('fx_forward', 'Short', 4190, NULL, 4185, 2100000, 100, NULL, 'divisa', 4185);

-- Caso 2b · El mismo forward como lo contrata un importador: Long USD
-- Esperado: delta_cot -5.000000 · mtm_cop -10500000.00 · mtm_usd -2508.96
SELECT 'caso 2b FX Long importador' AS caso, *
FROM public.fn_resultado_intrinseco('fx_forward', 'Long', 4190, NULL, 4185, 2100000, 100, NULL, 'divisa', 4185);

-- Caso 3 · Efectividad 78.3 %, mtm_usd 100,000, banda 80–125 → fuera de rango
-- Esperado: en_rango false · ori 78300.00 · inef 21700.00
SELECT 'caso 3 ORI/inef' AS caso,
       (78.3 BETWEEN 80 AND 125) AS en_rango,
       round(100000 * 78.3 / 100, 2) AS ori_usd,
       100000 - round(100000 * 78.3 / 100, 2) AS inefectivo_usd;

-- Caso 4a · Put comprada strike 480, spot 500 → intrínseco 0
-- Esperado: delta_cot 0.000000
SELECT 'caso 4a put spot 500' AS caso, *
FROM public.fn_resultado_intrinseco('opcion_put', 'Long', 480, NULL, 500, 1, 100, 0.01, 'agricola', 4185);

-- Caso 4b · Put comprada strike 480, spot 460 → delta 20 ¢/bu
-- Esperado: delta_cot 20.000000
SELECT 'caso 4b put spot 460' AS caso, *
FROM public.fn_resultado_intrinseco('opcion_put', 'Long', 480, NULL, 460, 1, 100, 0.01, 'agricola', 4185);

-- Caso 5 · Collar comprador (importador): put vendida 460, call comprada 500
-- Esperado: spot 492.75 → 0 · spot 520 → 20 · spot 440 → -20
SELECT 'caso 5 collar spot 492.75' AS caso, delta_cot FROM public.fn_resultado_intrinseco('collar', 'Long', 460, 500, 492.75, 1, 100, 0.01, 'agricola', 4185)
UNION ALL
SELECT 'caso 5 collar spot 520', delta_cot FROM public.fn_resultado_intrinseco('collar', 'Long', 460, 500, 520, 1, 100, 0.01, 'agricola', 4185)
UNION ALL
SELECT 'caso 5 collar spot 440', delta_cot FROM public.fn_resultado_intrinseco('collar', 'Long', 460, 500, 440, 1, 100, 0.01, 'agricola', 4185);
