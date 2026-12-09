-- ============================================================
-- HedgeDesk Lite · Check 12 · Asignación y reasignación de coberturas (requiere 013)
-- Recorre escenarios completos haciéndose pasar por operador, administrador y
-- consultor: reasignar (parcial, total, desde lo libre), redesignar, pagar con
-- lo usado, anular facturas, y los rechazos esperados con su mensaje.
--
-- NO DEJA NADA ESCRITO: cada escenario corre en un subbloque que termina en un
-- error a propósito (HD000) y Postgres deshace todo lo que hizo.
-- Usa los datos de prueba: una cobertura de dólar asignada a una factura por pagar,
-- otra factura aprobada por pagar, una pagada, una cobertura de dólar sin asignar
-- y una de precio asignada a un contrato con otro contrato activo del mismo commodity.
-- Resultado: la columna "ok" debe salir true en TODAS las filas.
-- ============================================================

CREATE TEMP TABLE IF NOT EXISTS _c12 (n int, prueba text, esperado text, obtenido text, ok boolean);
TRUNCATE _c12;

DO $c12$
DECLARE
  v_emp uuid := (SELECT e.id FROM core.empresa e WHERE e.activa ORDER BY e.created_at LIMIT 1);
  v_ids jsonb;
  s record; v_paso text; v_persona text; v_sql text; v_ver text; k text;
  v_uid uuid; v_ok boolean; v_estado text; v_msg text; v_res text; v_falta boolean;
  v_adm uuid; v_ope uuid; v_con uuid;
  v_fx uuid; v_asig_fx uuid; v_fac_ori uuid; v_fac_dest uuid; v_fac_pag uuid; v_fx_libre uuid;
  v_pr uuid; v_asig_pr uuid; v_ct_ok uuid; v_ct_mal uuid;
BEGIN
  v_adm := (SELECT id FROM core.perfil WHERE es_superadmin AND activo AND empresa_id = v_emp ORDER BY created_at LIMIT 1);
  v_ope := (SELECT a.usuario_id FROM core.acceso_app a JOIN core.perfil q ON q.id = a.usuario_id
             WHERE a.app_codigo = 'hedge' AND a.rol = 'operador' AND a.activo AND q.activo AND NOT q.es_superadmin LIMIT 1);
  v_con := (SELECT a.usuario_id FROM core.acceso_app a JOIN core.perfil q ON q.id = a.usuario_id
             WHERE a.app_codigo = 'hedge' AND a.rol = 'consultor' AND a.activo AND q.activo AND NOT q.es_superadmin LIMIT 1);

  -- cobertura de dólar vigente con asignación vigente a una factura por pagar (> 100,000 USD)
  SELECT c.id, a.id, a.factura_id INTO v_fx, v_asig_fx, v_fac_ori
    FROM hedge.cobertura c
    JOIN hedge.asignacion_cobertura a ON a.cobertura_id = c.id AND a.vigente_hasta IS NULL
    JOIN hedge.factura f ON f.id = a.factura_id AND f.status = 'aprobada' AND f.status_pago = 'pendiente'
   WHERE c.empresa_id = v_emp AND c.status = 'aprobada' AND c.estado = 'vigente' AND c.riesgo_cubierto = 'tipo_cambio'
     AND a.cantidad > 100000
   ORDER BY c.codigo LIMIT 1;
  SELECT f.id INTO v_fac_dest FROM hedge.factura f
   WHERE f.empresa_id = v_emp AND f.status = 'aprobada' AND f.status_pago = 'pendiente' AND f.id IS DISTINCT FROM v_fac_ori
     AND NOT EXISTS (SELECT 1 FROM hedge.asignacion_cobertura a WHERE a.factura_id = f.id)
   ORDER BY f.numero_factura LIMIT 1;
  SELECT f.id INTO v_fac_pag FROM hedge.factura f
   WHERE f.empresa_id = v_emp AND f.status = 'aprobada' AND f.status_pago = 'pagada' ORDER BY f.numero_factura LIMIT 1;
  SELECT c.id INTO v_fx_libre FROM hedge.cobertura c
   WHERE c.empresa_id = v_emp AND c.status = 'aprobada' AND c.estado = 'vigente' AND c.riesgo_cubierto = 'tipo_cambio'
     AND c.cantidad * c.ratio_cobertura_pct / 100 > 500000
     AND NOT EXISTS (SELECT 1 FROM hedge.asignacion_cobertura a WHERE a.cobertura_id = c.id)
   ORDER BY c.codigo LIMIT 1;
  -- cobertura de precio asignada a un contrato, con otro contrato activo del mismo commodity
  SELECT c.id, a.id, k2.id INTO v_pr, v_asig_pr, v_ct_ok
    FROM hedge.cobertura c
    JOIN hedge.asignacion_cobertura a ON a.cobertura_id = c.id AND a.vigente_hasta IS NULL AND a.contrato_id IS NOT NULL
    JOIN hedge.contrato_compra k2 ON k2.empresa_id = c.empresa_id AND k2.commodity_id = c.commodity_id
                                  AND k2.status = 'activo' AND k2.id <> a.contrato_id
   WHERE c.empresa_id = v_emp AND c.status = 'aprobada' AND c.estado = 'vigente' AND c.riesgo_cubierto = 'precio_commodity'
   ORDER BY c.codigo, k2.numero_contrato LIMIT 1;
  SELECT k.id INTO v_ct_mal FROM hedge.contrato_compra k
   WHERE k.empresa_id = v_emp AND k.status = 'activo'
     AND k.commodity_id <> (SELECT commodity_id FROM hedge.cobertura WHERE id = v_pr)
   ORDER BY k.numero_contrato LIMIT 1;

  v_ids := jsonb_build_object('emp', v_emp, 'fx', v_fx, 'asig_fx', v_asig_fx, 'fac_ori', v_fac_ori, 'fac_dest', v_fac_dest,
             'fac_pag', v_fac_pag, 'fx_libre', v_fx_libre, 'pr', v_pr, 'asig_pr', v_asig_pr, 'ct_ok', v_ct_ok, 'ct_mal', v_ct_mal);

  FOR s IN SELECT * FROM (VALUES
    -- n, prueba, pasos (persona|sql), esperado (ok o SQLSTATE), verificación (boolean) o fragmento del mensaje
    (1, 'Relleno: cada cobertura aprobada con factura o contrato tiene su asignación', ARRAY[]::text[], 'ok',
        $q$SELECT NOT EXISTS (SELECT 1 FROM hedge.cobertura c WHERE c.status = 'aprobada' AND (c.factura_id IS NOT NULL OR c.contrato_id IS NOT NULL)
                    AND NOT EXISTS (SELECT 1 FROM hedge.asignacion_cobertura a WHERE a.cobertura_id = c.id))
              AND EXISTS (SELECT 1 FROM hedge.asignacion_cobertura)$q$),
    (2, 'Consultor lee las asignaciones', ARRAY[$q$con|SELECT count(*) FROM hedge.asignacion_cobertura$q$], 'ok', NULL),
    (3, 'Admin no inserta directo en asignacion_cobertura',
        ARRAY[$q$adm|INSERT INTO hedge.asignacion_cobertura (empresa_id, cobertura_id, factura_id, cantidad, vigente_desde, origen) VALUES ('{emp}', '{fx}', '{fac_dest}', 1, current_date, 'reasignacion')$q$],
        '42501', NULL),
    (4, 'Operador no modifica una asignación', ARRAY[$q$ope|UPDATE hedge.asignacion_cobertura SET cantidad = 1 WHERE id = '{asig_fx}'$q$], '42501', NULL),
    (5, 'Consultor no registra una reasignación',
        ARRAY[$q$con|INSERT INTO hedge.novedad (empresa_id, cobertura_id, tipo, fecha_valor, descripcion, asignacion_origen_id, factura_destino_id, cantidad, clasificacion_niif9) VALUES ('{emp}', '{fx}', 'reasignacion', current_date, 'C12 escenario 5', '{asig_fx}', '{fac_dest}', 1000, 'operativa')$q$],
        '42501', NULL),
    (6, 'Reasignación parcial de dólar: operador registra, admin aprueba',
        ARRAY[$q$ope|INSERT INTO hedge.novedad (empresa_id, cobertura_id, tipo, fecha_valor, descripcion, asignacion_origen_id, factura_destino_id, cantidad, clasificacion_niif9) VALUES ('{emp}', '{fx}', 'reasignacion', current_date, 'C12 escenario 6', '{asig_fx}', '{fac_dest}', 100000, 'operativa')$q$,
              $q$adm|UPDATE hedge.novedad SET status = 'aprobada' WHERE descripcion = 'C12 escenario 6'$q$],
        'ok',
        $q$SELECT (SELECT vigente_hasta = current_date FROM hedge.asignacion_cobertura WHERE id = '{asig_fx}')
              AND EXISTS (SELECT 1 FROM hedge.asignacion_cobertura a JOIN hedge.asignacion_cobertura o ON o.id = '{asig_fx}'
                          WHERE a.cobertura_id = '{fx}' AND a.factura_id = '{fac_ori}' AND a.vigente_hasta IS NULL AND a.cantidad = o.cantidad - 100000)
              AND EXISTS (SELECT 1 FROM hedge.asignacion_cobertura WHERE cobertura_id = '{fx}' AND factura_id = '{fac_dest}' AND vigente_hasta IS NULL AND cantidad = 100000)
              AND (SELECT status FROM hedge.novedad WHERE descripcion = 'C12 escenario 6') = 'cerrada'$q$),
    (7, 'Quien registra la reasignación no la aprueba',
        ARRAY[$q$ope|INSERT INTO hedge.novedad (empresa_id, cobertura_id, tipo, fecha_valor, descripcion, asignacion_origen_id, factura_destino_id, cantidad, clasificacion_niif9) VALUES ('{emp}', '{fx}', 'reasignacion', current_date, 'C12 escenario 7', '{asig_fx}', '{fac_dest}', 1000, 'operativa')$q$,
              $q$ope|UPDATE hedge.novedad SET status = 'aprobada' WHERE descripcion = 'C12 escenario 7'$q$],
        'P0001', 'tú mismo'),
    (8, 'No se mueve más de lo disponible',
        ARRAY[$q$ope|INSERT INTO hedge.novedad (empresa_id, cobertura_id, tipo, fecha_valor, descripcion, asignacion_origen_id, factura_destino_id, cantidad, clasificacion_niif9) VALUES ('{emp}', '{fx}', 'reasignacion', current_date, 'C12 escenario 8', '{asig_fx}', '{fac_dest}', 999999999, 'operativa')$q$],
        'P0001', 'disponibles'),
    (9, 'Destino ya pagado: rechazado',
        ARRAY[$q$ope|INSERT INTO hedge.novedad (empresa_id, cobertura_id, tipo, fecha_valor, descripcion, asignacion_origen_id, factura_destino_id, cantidad, clasificacion_niif9) VALUES ('{emp}', '{fx}', 'reasignacion', current_date, 'C12 escenario 9', '{asig_fx}', '{fac_pag}', 1000, 'operativa')$q$],
        'P0001', 'ya está pagada'),
    (10, 'Dólar hacia un contrato: rechazado',
        ARRAY[$q$ope|INSERT INTO hedge.novedad (empresa_id, cobertura_id, tipo, fecha_valor, descripcion, asignacion_origen_id, contrato_destino_id, cantidad, clasificacion_niif9) VALUES ('{emp}', '{fx}', 'reasignacion', current_date, 'C12 escenario 10', '{asig_fx}', '{ct_ok}', 1000, 'operativa')$q$],
        'P0001', 'no a contratos'),
    (11, 'Precio hacia un contrato de otro commodity: rechazado',
        ARRAY[$q$ope|INSERT INTO hedge.novedad (empresa_id, cobertura_id, tipo, fecha_valor, descripcion, asignacion_origen_id, contrato_destino_id, clasificacion_niif9) VALUES ('{emp}', '{pr}', 'reasignacion', current_date, 'C12 escenario 11', '{asig_pr}', '{ct_mal}', 'operativa')$q$],
        'P0001', 'otro commodity'),
    (12, 'Precio: todo de un contrato a otro del mismo commodity',
        ARRAY[$q$ope|INSERT INTO hedge.novedad (empresa_id, cobertura_id, tipo, fecha_valor, descripcion, asignacion_origen_id, contrato_destino_id, clasificacion_niif9) VALUES ('{emp}', '{pr}', 'reasignacion', current_date, 'C12 escenario 12', '{asig_pr}', '{ct_ok}', 'operativa')$q$,
              $q$adm|UPDATE hedge.novedad SET status = 'aprobada' WHERE descripcion = 'C12 escenario 12'$q$],
        'ok',
        $q$SELECT (SELECT vigente_hasta IS NOT NULL FROM hedge.asignacion_cobertura WHERE id = '{asig_pr}')
              AND (SELECT count(*) FROM hedge.asignacion_cobertura WHERE cobertura_id = '{pr}' AND vigente_hasta IS NULL) = 1
              AND EXISTS (SELECT 1 FROM hedge.asignacion_cobertura a JOIN hedge.asignacion_cobertura o ON o.id = '{asig_pr}'
                          WHERE a.cobertura_id = '{pr}' AND a.contrato_id = '{ct_ok}' AND a.vigente_hasta IS NULL AND a.cantidad = o.cantidad)$q$),
    (13, 'Asignar la parte libre de una cobertura sin partida',
        ARRAY[$q$ope|INSERT INTO hedge.novedad (empresa_id, cobertura_id, tipo, fecha_valor, descripcion, factura_destino_id, cantidad, clasificacion_niif9) VALUES ('{emp}', '{fx_libre}', 'reasignacion', current_date, 'C12 escenario 13', '{fac_dest}', 500000, 'operativa')$q$,
              $q$adm|UPDATE hedge.novedad SET status = 'aprobada' WHERE descripcion = 'C12 escenario 13'$q$],
        'ok',
        $q$SELECT EXISTS (SELECT 1 FROM hedge.asignacion_cobertura WHERE cobertura_id = '{fx_libre}' AND factura_id = '{fac_dest}' AND cantidad = 500000 AND vigente_hasta IS NULL AND origen = 'reasignacion')$q$),
    (14, 'Sin asignación origen y sin parte libre: rechazado',
        ARRAY[$q$ope|INSERT INTO hedge.novedad (empresa_id, cobertura_id, tipo, fecha_valor, descripcion, factura_destino_id, cantidad, clasificacion_niif9) VALUES ('{emp}', '{pr}', 'reasignacion', current_date, 'C12 escenario 14', '{fac_dest}', 1, 'operativa')$q$],
        'P0001', 'asignada por completo'),
    (15, 'Redesignación sin el objetivo nuevo: rechazada',
        ARRAY[$q$ope|INSERT INTO hedge.novedad (empresa_id, cobertura_id, tipo, fecha_valor, descripcion, asignacion_origen_id, factura_destino_id, cantidad, clasificacion_niif9) VALUES ('{emp}', '{fx}', 'reasignacion', current_date, 'C12 escenario 15', '{asig_fx}', '{fac_dest}', 1000, 'redesignacion')$q$],
        'P0001', 'nuevo objetivo'),
    (16, 'Redesignación: cambia el objetivo y guarda el anterior',
        ARRAY[$q$ope|INSERT INTO hedge.novedad (empresa_id, cobertura_id, tipo, fecha_valor, descripcion, asignacion_origen_id, factura_destino_id, cantidad, clasificacion_niif9, objetivo_riesgo_nuevo) VALUES ('{emp}', '{fx}', 'reasignacion', current_date, 'C12 escenario 16', '{asig_fx}', '{fac_dest}', 50000, 'redesignacion', 'C12 objetivo nuevo: cubrir el riesgo de tipo de cambio de los pagos de materia prima del trimestre')$q$,
              $q$adm|UPDATE hedge.novedad SET status = 'aprobada' WHERE descripcion = 'C12 escenario 16'$q$],
        'ok',
        $q$SELECT (SELECT objetivo_riesgo LIKE 'C12 objetivo nuevo%' AND designacion_desde = current_date FROM hedge.cobertura WHERE id = '{fx}')
              AND (SELECT valor_anterior IS NOT NULL AND valor_anterior NOT LIKE 'C12%' FROM hedge.novedad WHERE descripcion = 'C12 escenario 16')$q$),
    (17, 'Pago con uso parcial y reasignación de lo que quedó libre',
        ARRAY[$q$ope|SELECT hedge.registrar_pago_factura('{fac_ori}', current_date - 1, 4000, 1, jsonb_build_array(jsonb_build_object('asignacion_id', '{asig_fx}', 'cantidad_usada', 100000)))$q$,
              $q$ope|INSERT INTO hedge.novedad (empresa_id, cobertura_id, tipo, fecha_valor, descripcion, asignacion_origen_id, factura_destino_id, clasificacion_niif9) VALUES ('{emp}', '{fx}', 'reasignacion', current_date, 'C12 escenario 17', '{asig_fx}', '{fac_dest}', 'operativa')$q$,
              $q$adm|UPDATE hedge.novedad SET status = 'aprobada' WHERE descripcion = 'C12 escenario 17'$q$],
        'ok',
        $q$SELECT (SELECT vigente_hasta IS NOT NULL AND cantidad_usada = 100000 FROM hedge.asignacion_cobertura WHERE id = '{asig_fx}')
              AND EXISTS (SELECT 1 FROM hedge.asignacion_cobertura a JOIN hedge.asignacion_cobertura o ON o.id = '{asig_fx}'
                          WHERE a.cobertura_id = '{fx}' AND a.factura_id = '{fac_dest}' AND a.vigente_hasta IS NULL AND a.cantidad = o.cantidad - 100000)
              AND NOT EXISTS (SELECT 1 FROM hedge.asignacion_cobertura WHERE cobertura_id = '{fx}' AND factura_id = '{fac_ori}' AND vigente_hasta IS NULL)$q$),
    (18, 'Lo usado en el pago no se reasigna',
        ARRAY[$q$ope|SELECT hedge.registrar_pago_factura('{fac_ori}', current_date - 1, 4000, 1)$q$,
              $q$ope|INSERT INTO hedge.novedad (empresa_id, cobertura_id, tipo, fecha_valor, descripcion, asignacion_origen_id, factura_destino_id, cantidad, clasificacion_niif9) VALUES ('{emp}', '{fx}', 'reasignacion', current_date, 'C12 escenario 18', '{asig_fx}', '{fac_dest}', 1, 'operativa')$q$],
        'P0001', 'se usó en su pago'),
    (19, 'Reasignar lo libre con fecha anterior al pago: rechazado',
        ARRAY[$q$ope|SELECT hedge.registrar_pago_factura('{fac_ori}', current_date, 4000, 1, jsonb_build_array(jsonb_build_object('asignacion_id', '{asig_fx}', 'cantidad_usada', 100000)))$q$,
              $q$ope|INSERT INTO hedge.novedad (empresa_id, cobertura_id, tipo, fecha_valor, descripcion, asignacion_origen_id, factura_destino_id, cantidad, clasificacion_niif9) VALUES ('{emp}', '{fx}', 'reasignacion', current_date - 1, 'C12 escenario 19', '{asig_fx}', '{fac_dest}', 1000, 'operativa')$q$],
        'P0001', 'se pagó el'),
    (20, 'No se deshace un pago cuya parte libre ya se reasignó',
        ARRAY[$q$ope|SELECT hedge.registrar_pago_factura('{fac_ori}', current_date - 1, 4000, 1, jsonb_build_array(jsonb_build_object('asignacion_id', '{asig_fx}', 'cantidad_usada', 100000)))$q$,
              $q$ope|INSERT INTO hedge.novedad (empresa_id, cobertura_id, tipo, fecha_valor, descripcion, asignacion_origen_id, factura_destino_id, clasificacion_niif9) VALUES ('{emp}', '{fx}', 'reasignacion', current_date, 'C12 escenario 20', '{asig_fx}', '{fac_dest}', 'operativa')$q$,
              $q$adm|UPDATE hedge.novedad SET status = 'aprobada' WHERE descripcion = 'C12 escenario 20'$q$,
              $q$adm|UPDATE hedge.factura SET status_pago = 'pendiente', fecha_pago = NULL, trm_pago = NULL, monto_cop_pagado = NULL WHERE id = '{fac_ori}'$q$],
        'P0001', 'ya se reasignó'),
    (21, 'Consultor no registra pagos', ARRAY[$q$con|SELECT hedge.registrar_pago_factura('{fac_dest}', current_date, 4000, 1)$q$], '42501', NULL),
    (22, 'No se anula una factura con coberturas asignadas',
        ARRAY[$q$ope|UPDATE hedge.factura SET anulacion_motivo = 'C12: el proveedor la reemplazó por otra' WHERE id = '{fac_ori}'$q$,
              $q$adm|UPDATE hedge.factura SET status = 'anulada' WHERE id = '{fac_ori}'$q$],
        'P0001', 'todavía tiene coberturas'),
    (23, 'Quien solicita la anulación no la aprueba',
        ARRAY[$q$ope|UPDATE hedge.factura SET anulacion_motivo = 'C12: el proveedor la reemplazó por otra' WHERE id = '{fac_dest}'$q$,
              $q$ope|UPDATE hedge.factura SET status = 'anulada' WHERE id = '{fac_dest}'$q$],
        'P0001', 'tú mismo'),
    (24, 'Anulación completa: operador solicita, admin aprueba',
        ARRAY[$q$ope|UPDATE hedge.factura SET anulacion_motivo = 'C12: el proveedor la reemplazó por otra' WHERE id = '{fac_dest}'$q$,
              $q$adm|UPDATE hedge.factura SET status = 'anulada' WHERE id = '{fac_dest}'$q$],
        'ok',
        $q$SELECT (SELECT status = 'anulada' AND anulada_por IS NOT NULL AND anulacion_solicitada_por IS NOT NULL
                   AND anulada_por <> anulacion_solicitada_por FROM hedge.factura WHERE id = '{fac_dest}')$q$),
    (25, 'Con anulación pendiente no se registra el pago',
        ARRAY[$q$ope|UPDATE hedge.factura SET anulacion_motivo = 'C12: el proveedor la reemplazó por otra' WHERE id = '{fac_dest}'$q$,
              $q$adm|SELECT hedge.registrar_pago_factura('{fac_dest}', current_date, 4000, 1)$q$],
        'P0001', 'anulación pendiente'),
    (26, 'No se anula una factura pagada',
        ARRAY[$q$ope|UPDATE hedge.factura SET anulacion_motivo = 'C12: el proveedor la reemplazó por otra' WHERE id = '{fac_pag}'$q$],
        'P0001', 'ya está pagada'),
    (27, 'Una factura anulada ya no se edita',
        ARRAY[$q$ope|UPDATE hedge.factura SET anulacion_motivo = 'C12: el proveedor la reemplazó por otra' WHERE id = '{fac_dest}'$q$,
              $q$adm|UPDATE hedge.factura SET status = 'anulada' WHERE id = '{fac_dest}'$q$,
              $q$adm|UPDATE hedge.factura SET notas = 'C12' WHERE id = '{fac_dest}'$q$],
        'P0001', 'anulada')
  ) AS t(n, prueba, pasos, esperado, verificar)
  ORDER BY 1
  LOOP
    v_falta := false;
    v_estado := NULL; v_msg := NULL;
    BEGIN
      FOREACH v_paso IN ARRAY s.pasos LOOP
        v_persona := split_part(v_paso, '|', 1);
        v_sql := substr(v_paso, length(v_persona) + 2);
        FOR k IN SELECT jsonb_object_keys(v_ids) LOOP
          IF position('{' || k || '}' IN v_sql) > 0 THEN
            IF v_ids->>k IS NULL THEN v_falta := true; END IF;
            v_sql := replace(v_sql, '{' || k || '}', COALESCE(v_ids->>k, ''));
          END IF;
        END LOOP;
        v_uid := CASE v_persona WHEN 'adm' THEN v_adm WHEN 'ope' THEN v_ope WHEN 'con' THEN v_con END;
        IF v_uid IS NULL THEN v_falta := true; END IF;
        IF v_falta THEN
          RAISE EXCEPTION USING ERRCODE = 'HD001', MESSAGE = 'omitido: faltan datos de prueba o un usuario con ese rol';
        END IF;
        PERFORM set_config('request.jwt.claims', json_build_object('sub', v_uid, 'role', 'authenticated')::text, true);
        PERFORM set_config('role', 'authenticated', true);
        EXECUTE v_sql;
      END LOOP;
      EXECUTE 'RESET ROLE';
      PERFORM set_config('request.jwt.claims', '', true);
      v_ok := true;
      IF s.esperado = 'ok' AND s.verificar IS NOT NULL THEN
        v_ver := s.verificar;
        FOR k IN SELECT jsonb_object_keys(v_ids) LOOP
          v_ver := replace(v_ver, '{' || k || '}', COALESCE(v_ids->>k, '00000000-0000-0000-0000-000000000000'));
        END LOOP;
        EXECUTE v_ver INTO v_ok;
      END IF;
      RAISE EXCEPTION USING ERRCODE = 'HD000', MESSAGE = CASE WHEN v_ok THEN 'funcionó y cuadra' ELSE 'funcionó pero el resultado no cuadra' END;
    EXCEPTION WHEN OTHERS THEN
      v_estado := SQLSTATE;
      v_msg := SQLERRM;
    END;

    IF v_estado = 'HD001' THEN
      INSERT INTO _c12 VALUES (s.n, s.prueba, s.esperado, v_msg, NULL);
      CONTINUE;
    END IF;
    v_res := CASE WHEN v_estado = 'HD000' THEN v_msg ELSE v_estado || ' · ' || left(v_msg, 140) END;
    v_ok := CASE WHEN s.esperado = 'ok' THEN v_estado = 'HD000' AND v_msg = 'funcionó y cuadra'
                 ELSE v_estado = s.esperado AND (s.verificar IS NULL OR v_msg ILIKE '%' || s.verificar || '%') END;
    INSERT INTO _c12 VALUES (s.n, s.prueba,
      CASE WHEN s.esperado = 'ok' THEN 'funciona' ELSE s.esperado || COALESCE(' · "' || s.verificar || '"', '') END, v_res, v_ok);
  END LOOP;
END $c12$;

SELECT n, prueba, esperado, obtenido, ok
FROM _c12
ORDER BY ok NULLS FIRST, n;
