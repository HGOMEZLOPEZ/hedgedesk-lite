-- ============================================================
-- HedgeDesk Lite · Migración 008 · Seed de datos de prueba (idempotente)
-- Requiere 007. Reversa: 008_seed.down.sql
--
-- REEMPLAZAR antes de correr: el NIT '000.000.000-0' por el real de la empresa
-- (también en 008_seed.down.sql y en supabase/seed_usuarios.sql).
-- Corre como postgres (auth.uid() NULL): los triggers respetan el status enviado.
-- Las fechas son relativas a hoy_bogota() para que las alertas tengan sentido.
-- ============================================================

DO $$
DECLARE
  v_emp     uuid;
  v_zs      uuid;  v_zc uuid;  v_zm uuid;  v_fx uuid;
  v_bancol  uuid;  v_bbog uuid;  v_marex uuid;  v_cargill uuid;  v_adm uuid;  v_bunge uuid;
  v_ct1     uuid;  v_ct2 uuid;  v_ct3 uuid;
  v_cob1    uuid;
  v_hoy     date := public.hoy_bogota();
  v_ayer    date := public.hoy_bogota() - 1;
  v_fc      date := public.hoy_bogota() - 60;      -- fecha de contratación de las coberturas aprobadas
  v_pref    text := 'COB-' || to_char(public.hoy_bogota() - 60, 'YYYY') || '-';
BEGIN
  -- ---------------- empresa ----------------
  INSERT INTO public.empresa (nombre, nit)
  VALUES ('Santa Anita Nápoles S.A.', '000.000.000-0')
  ON CONFLICT (nit) DO NOTHING;
  SELECT id INTO v_emp FROM public.empresa WHERE nit = '000.000.000-0';

  -- ---------------- commodities ----------------
  INSERT INTO public.commodity (empresa_id, codigo, nombre, tipo, unidad_fisica, unidad_cotizacion, factor_a_usd,
                                unidad_comercial, factor_comercial_a_fisica, tamano_contrato, decimales_cotizacion, bolsa, ticker)
  SELECT v_emp, 'ZC', 'Maíz', 'agricola', 'bu', 'cUSD/bu', 0.01, 't', 39.3680, 5000, 2, 'CBOT', 'ZC'
  WHERE NOT EXISTS (SELECT 1 FROM public.commodity WHERE empresa_id = v_emp AND codigo = 'ZC');

  INSERT INTO public.commodity (empresa_id, codigo, nombre, tipo, unidad_fisica, unidad_cotizacion, factor_a_usd,
                                unidad_comercial, factor_comercial_a_fisica, tamano_contrato, decimales_cotizacion, bolsa, ticker)
  SELECT v_emp, 'ZS', 'Soya', 'agricola', 'bu', 'cUSD/bu', 0.01, 't', 36.7437, 5000, 2, 'CBOT', 'ZS'
  WHERE NOT EXISTS (SELECT 1 FROM public.commodity WHERE empresa_id = v_emp AND codigo = 'ZS');

  INSERT INTO public.commodity (empresa_id, codigo, nombre, tipo, unidad_fisica, unidad_cotizacion, factor_a_usd,
                                unidad_comercial, factor_comercial_a_fisica, tamano_contrato, decimales_cotizacion, bolsa, ticker)
  SELECT v_emp, 'ZM', 'Torta de soya', 'agricola', 'st', 'USD/st', 1, 't', 1.10231, 100, 1, 'CBOT', 'ZM'
  WHERE NOT EXISTS (SELECT 1 FROM public.commodity WHERE empresa_id = v_emp AND codigo = 'ZM');

  INSERT INTO public.commodity (empresa_id, codigo, nombre, tipo, unidad_fisica, unidad_cotizacion, factor_a_usd,
                                unidad_comercial, factor_comercial_a_fisica, tamano_contrato, decimales_cotizacion, bolsa, ticker)
  SELECT v_emp, 'USDCOP', 'Dólar USD/COP (TRM)', 'divisa', 'USD', 'COP/USD', NULL, 'USD', 1, NULL, 2, 'SFC', 'USDCOP'
  WHERE NOT EXISTS (SELECT 1 FROM public.commodity WHERE empresa_id = v_emp AND codigo = 'USDCOP');

  SELECT id INTO v_zc FROM public.commodity WHERE empresa_id = v_emp AND codigo = 'ZC';
  SELECT id INTO v_zs FROM public.commodity WHERE empresa_id = v_emp AND codigo = 'ZS';
  SELECT id INTO v_zm FROM public.commodity WHERE empresa_id = v_emp AND codigo = 'ZM';
  SELECT id INTO v_fx FROM public.commodity WHERE empresa_id = v_emp AND codigo = 'USDCOP';

  -- ---------------- contrapartes ----------------
  INSERT INTO public.contraparte (empresa_id, nombre, tipo, pais, rating_credito, cupo_credito_usd)
  SELECT v_emp, 'Bancolombia', 'banco', 'Colombia', 'AAA', 5000000
  WHERE NOT EXISTS (SELECT 1 FROM public.contraparte WHERE empresa_id = v_emp AND lower(nombre) = 'bancolombia');
  INSERT INTO public.contraparte (empresa_id, nombre, tipo, pais, rating_credito, cupo_credito_usd)
  SELECT v_emp, 'Banco de Bogotá', 'banco', 'Colombia', 'AAA', 5000000
  WHERE NOT EXISTS (SELECT 1 FROM public.contraparte WHERE empresa_id = v_emp AND lower(nombre) = 'banco de bogotá');
  INSERT INTO public.contraparte (empresa_id, nombre, tipo, pais, rating_credito, cupo_credito_usd)
  SELECT v_emp, 'Marex', 'broker', 'Estados Unidos', 'BBB+', 2000000
  WHERE NOT EXISTS (SELECT 1 FROM public.contraparte WHERE empresa_id = v_emp AND lower(nombre) = 'marex');
  INSERT INTO public.contraparte (empresa_id, nombre, tipo, pais, rating_credito, cupo_credito_usd)
  SELECT v_emp, 'Cargill', 'proveedor', 'Brasil', 'A', 0
  WHERE NOT EXISTS (SELECT 1 FROM public.contraparte WHERE empresa_id = v_emp AND lower(nombre) = 'cargill');
  INSERT INTO public.contraparte (empresa_id, nombre, tipo, pais, rating_credito, cupo_credito_usd)
  SELECT v_emp, 'ADM', 'proveedor', 'Estados Unidos', 'A+', 0
  WHERE NOT EXISTS (SELECT 1 FROM public.contraparte WHERE empresa_id = v_emp AND lower(nombre) = 'adm');
  INSERT INTO public.contraparte (empresa_id, nombre, tipo, pais, rating_credito, cupo_credito_usd)
  SELECT v_emp, 'Bunge', 'proveedor', 'Argentina', 'A', 0
  WHERE NOT EXISTS (SELECT 1 FROM public.contraparte WHERE empresa_id = v_emp AND lower(nombre) = 'bunge');

  SELECT id INTO v_bancol  FROM public.contraparte WHERE empresa_id = v_emp AND lower(nombre) = 'bancolombia';
  SELECT id INTO v_bbog    FROM public.contraparte WHERE empresa_id = v_emp AND lower(nombre) = 'banco de bogotá';
  SELECT id INTO v_marex   FROM public.contraparte WHERE empresa_id = v_emp AND lower(nombre) = 'marex';
  SELECT id INTO v_cargill FROM public.contraparte WHERE empresa_id = v_emp AND lower(nombre) = 'cargill';
  SELECT id INTO v_adm     FROM public.contraparte WHERE empresa_id = v_emp AND lower(nombre) = 'adm';
  SELECT id INTO v_bunge   FROM public.contraparte WHERE empresa_id = v_emp AND lower(nombre) = 'bunge';

  -- ---------------- precios (ayer y hoy, aprobados) ----------------
  INSERT INTO public.precio_mercado (commodity_id, fecha, precio_spot, fuente, status)
  SELECT x.cid, x.fecha, x.spot, 'seed', 'aprobada'
  FROM (VALUES
    (v_zs, v_ayer, 1342.00), (v_zc, v_ayer, 486.25), (v_zm, v_ayer, 388.40), (v_fx, v_ayer, 4170.00),
    (v_zs, v_hoy,  1358.50), (v_zc, v_hoy,  492.75), (v_zm, v_hoy,  395.20), (v_fx, v_hoy,  4185.00)
  ) AS x(cid, fecha, spot)
  WHERE NOT EXISTS (SELECT 1 FROM public.precio_mercado p WHERE p.commodity_id = x.cid AND p.fecha = x.fecha AND p.status = 'aprobada');

  -- ---------------- contratos de compra (toneladas métricas) ----------------
  INSERT INTO public.contrato_compra (empresa_id, commodity_id, proveedor_id, numero_contrato, cantidad_total, precio_referencia_usd, fecha_inicio, fecha_fin, incoterm, notas)
  SELECT v_emp, v_zs, v_cargill, 'CT-2026-001', 1361, 505.00, v_hoy - 60, v_hoy + 60, 'CFR', 'Seed: 1,361 t ≈ 50,000 bu'
  WHERE NOT EXISTS (SELECT 1 FROM public.contrato_compra WHERE empresa_id = v_emp AND numero_contrato = 'CT-2026-001');
  INSERT INTO public.contrato_compra (empresa_id, commodity_id, proveedor_id, numero_contrato, cantidad_total, precio_referencia_usd, fecha_inicio, fecha_fin, incoterm, notas)
  SELECT v_emp, v_zc, v_adm, 'CT-2026-002', 2032, 232.00, v_hoy - 55, v_hoy + 40, 'CFR', 'Seed: 2,032 t ≈ 80,000 bu'
  WHERE NOT EXISTS (SELECT 1 FROM public.contrato_compra WHERE empresa_id = v_emp AND numero_contrato = 'CT-2026-002');
  INSERT INTO public.contrato_compra (empresa_id, commodity_id, proveedor_id, numero_contrato, cantidad_total, precio_referencia_usd, fecha_inicio, fecha_fin, incoterm, notas)
  SELECT v_emp, v_zm, v_bunge, 'CT-2026-003', 3000, 430.00, v_hoy - 50, v_hoy + 90, 'CFR', 'Seed: 3,000 t ≈ 3,307 st'
  WHERE NOT EXISTS (SELECT 1 FROM public.contrato_compra WHERE empresa_id = v_emp AND numero_contrato = 'CT-2026-003');

  SELECT id INTO v_ct1 FROM public.contrato_compra WHERE empresa_id = v_emp AND numero_contrato = 'CT-2026-001';
  SELECT id INTO v_ct2 FROM public.contrato_compra WHERE empresa_id = v_emp AND numero_contrato = 'CT-2026-002';
  SELECT id INTO v_ct3 FROM public.contrato_compra WHERE empresa_id = v_emp AND numero_contrato = 'CT-2026-003';

  -- ---------------- coberturas aprobadas (el trigger crea la apertura en el ledger) ----------------
  -- 001 · Soya futuro Long 1342 ¢/bu · 50,000 bu · 80 %  → con spot 1358.50: mtm_usd 6,600 (caso de prueba 1)
  INSERT INTO public.cobertura (empresa_id, codigo, commodity_id, contraparte_id, contrato_id, tipo_instrumento, posicion, cantidad, strike, strike_2,
                                prima_usd, ratio_cobertura_pct, fecha_contratacion, fecha_inicio, fecha_vencimiento, contrato_futuro,
                                objetivo_riesgo, riesgo_cubierto, numero_ticket, status)
  SELECT v_emp, v_pref || '001', v_zs, v_marex, v_ct1, 'futuro', 'Long', 50000, 1342, NULL,
         0, 80, v_fc, v_fc, v_hoy + 45, 'ZSF27',
         'Cubrir el 80 % del riesgo de alza del precio de la soya del contrato CT-2026-001 (1,361 t con Cargill) mediante futuros ZS en CBOT, como cobertura de flujo de efectivo de una compra comprometida.',
         'precio_commodity', 'MRX-10231', 'aprobada'
  WHERE NOT EXISTS (SELECT 1 FROM public.cobertura WHERE empresa_id = v_emp AND codigo = v_pref || '001');

  -- 002 · Maíz collar comprador (Long): call comprada 500, put vendida 460 · 80,000 bu · 100 % · vence en 25 días (ámbar)
  INSERT INTO public.cobertura (empresa_id, codigo, commodity_id, contraparte_id, contrato_id, tipo_instrumento, posicion, cantidad, strike, strike_2,
                                prima_usd, ratio_cobertura_pct, fecha_contratacion, fecha_inicio, fecha_vencimiento, contrato_futuro,
                                objetivo_riesgo, riesgo_cubierto, numero_ticket, status)
  SELECT v_emp, v_pref || '002', v_zc, v_bbog, v_ct2, 'collar', 'Long', 80000, 460, 500,
         0, 100, v_fc, v_fc, v_hoy + 25, 'ZCH27',
         'Acotar el costo del maíz del contrato CT-2026-002 (2,032 t con ADM) entre 460 y 500 ¢/bu con un collar costo cero: call comprada a 500 y put vendida a 460, cobertura de flujo de efectivo.',
         'precio_commodity', 'BBO-55120', 'aprobada'
  WHERE NOT EXISTS (SELECT 1 FROM public.cobertura WHERE empresa_id = v_emp AND codigo = v_pref || '002');

  -- 003 · Torta de soya swap Long 380 USD/st · 3,307 st · 100 % · vence en 12 días (rojo)
  INSERT INTO public.cobertura (empresa_id, codigo, commodity_id, contraparte_id, contrato_id, tipo_instrumento, posicion, cantidad, strike, strike_2,
                                prima_usd, ratio_cobertura_pct, fecha_contratacion, fecha_inicio, fecha_vencimiento, contrato_futuro,
                                objetivo_riesgo, riesgo_cubierto, numero_ticket, status)
  SELECT v_emp, v_pref || '003', v_zm, v_bancol, v_ct3, 'swap', 'Long', 3307, 380, NULL,
         0, 100, v_fc, v_fc, v_hoy + 12, 'ZMZ26',
         'Fijar el precio de la torta de soya del contrato CT-2026-003 (3,000 t con Bunge) con un swap OTC pagando fijo 380 USD/st y recibiendo el promedio del ZM, cobertura de flujo de efectivo.',
         'precio_commodity', 'BCL-SW-0091', 'aprobada'
  WHERE NOT EXISTS (SELECT 1 FROM public.cobertura WHERE empresa_id = v_emp AND codigo = v_pref || '003');

  -- 004 · FX forward Long USD 4,190 · USD 2,100,000 · 100 % · sin partida asignada (compra prevista)
  --       con TRM 4,185: mtm_cop -10,500,000 / mtm_usd -2,508.96 (el importador compró caro)
  INSERT INTO public.cobertura (empresa_id, codigo, commodity_id, contraparte_id, contrato_id, factura_id, partida_cubierta, tipo_instrumento, posicion, cantidad, strike, strike_2,
                                prima_usd, ratio_cobertura_pct, fecha_contratacion, fecha_inicio, fecha_vencimiento,
                                objetivo_riesgo, riesgo_cubierto, numero_ticket, status)
  SELECT v_emp, v_pref || '004', v_fx, v_bancol, NULL, NULL, 'Pagos previstos altamente probables a proveedores de materia prima por USD 2,100,000 en los próximos 90 días',
         'fx_forward', 'Long', 2100000, 4190, NULL,
         0, 100, v_fc, v_fc, v_hoy + 90,
         'Cubrir el riesgo de devaluación del peso sobre pagos en dólares previstos a proveedores de materia prima: compra forward de USD 2,100,000 a 4,190 COP/USD con Bancolombia, cobertura de flujo de efectivo.',
         'tipo_cambio', 'BCL-FW-20771', 'aprobada'
  WHERE NOT EXISTS (SELECT 1 FROM public.cobertura WHERE empresa_id = v_emp AND codigo = v_pref || '004');

  -- 005 · pendiente de aprobación: Soya call comprada 1400 · 25,000 bu · prima 12,500 (el trigger asigna el código)
  INSERT INTO public.cobertura (empresa_id, commodity_id, contraparte_id, contrato_id, tipo_instrumento, posicion, cantidad, strike, strike_2,
                                prima_usd, ratio_cobertura_pct, fecha_contratacion, fecha_inicio, fecha_vencimiento, contrato_futuro,
                                objetivo_riesgo, riesgo_cubierto, numero_ticket, status)
  SELECT v_emp, v_zs, v_marex, v_ct1, 'opcion_call', 'Long', 25000, 1400, NULL,
         12500, 100, v_hoy - 2, v_hoy - 2, v_hoy + 120, 'ZSK27',
         'Proteger contra alzas de la soya por encima de 1,400 ¢/bu el saldo no cubierto del contrato CT-2026-001 mediante compra de calls ZS, manteniendo el beneficio si el precio cae.',
         'precio_commodity', 'MRX-20077', 'pendiente'
  WHERE NOT EXISTS (SELECT 1 FROM public.cobertura WHERE empresa_id = v_emp AND numero_ticket = 'MRX-20077');

  SELECT id INTO v_cob1 FROM public.cobertura WHERE empresa_id = v_emp AND codigo = v_pref || '001';

  -- ---------------- facturas ----------------
  -- pagada (aprobada)
  INSERT INTO public.factura (empresa_id, proveedor_id, contrato_id, numero_factura, fecha_emision, fecha_vencimiento, cantidad, monto_usd,
                              status_pago, fecha_pago, trm_pago, monto_cop_pagado, status)
  SELECT v_emp, v_cargill, v_ct1, 'FA-2026-019', v_hoy - 75, v_hoy - 30, 681, 342500.00,
         'pagada', v_hoy - 32, 4120.00, 1411100000.00, 'aprobada'
  WHERE NOT EXISTS (SELECT 1 FROM public.factura WHERE empresa_id = v_emp AND numero_factura = 'FA-2026-019');
  -- pendiente de pago, vence en 20 días (aprobada)
  INSERT INTO public.factura (empresa_id, proveedor_id, contrato_id, numero_factura, fecha_emision, fecha_vencimiento, cantidad, monto_usd, status)
  SELECT v_emp, v_cargill, v_ct1, 'FA-2026-031', v_hoy - 20, v_hoy + 20, 680, 343400.00, 'aprobada'
  WHERE NOT EXISTS (SELECT 1 FROM public.factura WHERE empresa_id = v_emp AND numero_factura = 'FA-2026-031');
  -- vencida sin pago (aprobada)
  INSERT INTO public.factura (empresa_id, proveedor_id, contrato_id, numero_factura, fecha_emision, fecha_vencimiento, cantidad, monto_usd, status)
  SELECT v_emp, v_adm, v_ct2, 'FA-2026-028', v_hoy - 45, v_hoy - 5, 1000, 232000.00, 'aprobada'
  WHERE NOT EXISTS (SELECT 1 FROM public.factura WHERE empresa_id = v_emp AND numero_factura = 'FA-2026-028');
  -- pendiente de aprobación
  INSERT INTO public.factura (empresa_id, proveedor_id, contrato_id, numero_factura, fecha_emision, fecha_vencimiento, cantidad, monto_usd, status)
  SELECT v_emp, v_bunge, v_ct3, 'FA-2026-035', v_hoy - 3, v_hoy + 30, 1500, 645000.00, 'pendiente'
  WHERE NOT EXISTS (SELECT 1 FROM public.factura WHERE empresa_id = v_emp AND numero_factura = 'FA-2026-035');

  -- ---------------- novedad pendiente (tipo otro) ----------------
  INSERT INTO public.novedad (empresa_id, cobertura_id, tipo, fecha_valor, descripcion, status)
  SELECT v_emp, v_cob1, 'otro', v_hoy - 1,
         'Seed: confirmación de la garantía inicial depositada en Marex por la posición de soya; sin efecto en el ledger.',
         'pendiente'
  WHERE NOT EXISTS (SELECT 1 FROM public.novedad WHERE cobertura_id = v_cob1 AND descripcion LIKE 'Seed:%');
END $$;
