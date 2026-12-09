-- ============================================================
-- HedgeDesk Lite · Check 11 · Prueba de seguridad final (fase 8)
-- Se hace pasar por cada usuario (admin, operador, consultor y sin sesión)
-- y prueba leer, insertar, modificar, borrar, aprobar lo propio y tocar el
-- ledger y las valoraciones.
--
-- NO DEJA NADA ESCRITO: cada prueba corre en un subbloque que siempre termina
-- en error a propósito (código HD000), y Postgres deshace todo lo que hizo
-- ese subbloque, también si la escritura "pasó". Solo queda una tabla temporal
-- con los resultados, que desaparece al cerrar la conexión.
--
-- Esperado (columna "esperado"):
--   lee      la consulta funciona (cuenta filas)
--   permite  la escritura funciona (≥ 1 fila)
--   niega    error de permisos (42501) o 0 filas afectadas
--   trigger  lo rechaza un trigger de negocio (P0001)
-- Resultado: la columna "ok" debe salir true en TODAS las filas.
-- ============================================================

CREATE TEMP TABLE IF NOT EXISTS _seguridad (
  orden int, persona text, prueba text, esperado text, obtenido text, ok boolean);
TRUNCATE _seguridad;

DO $$
DECLARE
  v_emp  uuid := (SELECT e.id FROM core.empresa e WHERE e.activa ORDER BY e.created_at LIMIT 1);
  v_zc   uuid; v_cob uuid; v_val uuid; v_tx uuid; v_fac uuid; v_fac_autor uuid;
  p record; t record;
  v_n bigint; v_res text; v_ok boolean; v_esp text; v_estado text; v_i int := 0;
BEGIN
  SELECT id INTO v_zc  FROM hedge.commodity WHERE empresa_id = v_emp AND codigo = 'ZC';
  SELECT id INTO v_cob FROM hedge.cobertura WHERE empresa_id = v_emp AND status = 'aprobada' ORDER BY codigo LIMIT 1;
  SELECT id INTO v_val FROM hedge.valoracion_mtm ORDER BY created_at LIMIT 1;
  SELECT id INTO v_tx  FROM hedge.transaccion_derivado ORDER BY created_at LIMIT 1;
  SELECT f.id, f.created_by INTO v_fac, v_fac_autor FROM hedge.factura f
   WHERE f.empresa_id = v_emp AND f.status = 'pendiente' AND f.created_by IS NOT NULL ORDER BY f.created_at LIMIT 1;

  FOR p IN
    SELECT x.persona, x.uid, x.rol, pf.email FROM (
      SELECT 1 AS o, 'admin' AS persona,
             (SELECT id FROM core.perfil WHERE es_superadmin AND activo AND empresa_id = v_emp ORDER BY created_at LIMIT 1) AS uid, 'authenticated' AS rol
      UNION ALL
      SELECT 2, 'operador', (SELECT a.usuario_id FROM core.acceso_app a JOIN core.perfil q ON q.id = a.usuario_id
                              WHERE a.app_codigo = 'hedge' AND a.rol = 'operador' AND a.activo AND q.activo AND NOT q.es_superadmin LIMIT 1), 'authenticated'
      UNION ALL
      SELECT 3, 'consultor', (SELECT a.usuario_id FROM core.acceso_app a JOIN core.perfil q ON q.id = a.usuario_id
                               WHERE a.app_codigo = 'hedge' AND a.rol = 'consultor' AND a.activo AND q.activo AND NOT q.es_superadmin LIMIT 1), 'authenticated'
      UNION ALL
      SELECT 4, 'sin sesión', NULL::uuid, 'anon'
    ) x LEFT JOIN core.perfil pf ON pf.id = x.uid
    ORDER BY x.o
  LOOP
    -- esperado por persona: a = admin, o = operador, c = consultor, s = sin sesión
    FOR t IN SELECT * FROM (VALUES
      ('Leer config',                    'SELECT count(*) FROM hedge.config', NULL, 'lee','lee','lee','niega'),
      ('Leer commodity',                 'SELECT count(*) FROM hedge.commodity', NULL, 'lee','lee','lee','niega'),
      ('Leer contraparte',               'SELECT count(*) FROM hedge.contraparte', NULL, 'lee','lee','lee','niega'),
      ('Leer contrato_compra',           'SELECT count(*) FROM hedge.contrato_compra', NULL, 'lee','lee','lee','niega'),
      ('Leer factura',                   'SELECT count(*) FROM hedge.factura', NULL, 'lee','lee','lee','niega'),
      ('Leer precio_mercado',            'SELECT count(*) FROM hedge.precio_mercado', NULL, 'lee','lee','lee','niega'),
      ('Leer cobertura',                 'SELECT count(*) FROM hedge.cobertura', NULL, 'lee','lee','lee','niega'),
      ('Leer novedad',                   'SELECT count(*) FROM hedge.novedad', NULL, 'lee','lee','lee','niega'),
      ('Leer transaccion_derivado',      'SELECT count(*) FROM hedge.transaccion_derivado', NULL, 'lee','lee','lee','niega'),
      ('Leer valoracion_mtm',            'SELECT count(*) FROM hedge.valoracion_mtm', NULL, 'lee','lee','lee','niega'),
      ('Leer v_posicion_vigente',        'SELECT count(*) FROM hedge.v_posicion_vigente', NULL, 'lee','lee','lee','niega'),
      ('Leer v_alerta',                  'SELECT count(*) FROM hedge.v_alerta', NULL, 'lee','lee','lee','niega'),
      ('Leer usuarios_empresa()',        'SELECT count(*) FROM hedge.usuarios_empresa()', NULL, 'lee','lee','lee','niega'),
      ('Leer core.perfil',               'SELECT count(*) FROM core.perfil', NULL, 'lee','lee','lee','niega'),
      ('Insertar contraparte',           'INSERT INTO hedge.contraparte (empresa_id, nombre, tipo) VALUES (%1$L, ''Prueba de seguridad'', ''banco'')', NULL, 'permite','permite','niega','niega'),
      ('Insertar precio_mercado',        'INSERT INTO hedge.precio_mercado (commodity_id, fecha, precio_spot, fuente) VALUES (%2$L, ''2000-01-03'', 1, ''seguridad'')', NULL, 'permite','permite','niega','niega'),
      ('Aprobar un precio propio',       'INSERT INTO hedge.precio_mercado (commodity_id, fecha, precio_spot, fuente) VALUES (%2$L, ''2000-01-04'', 1, ''seguridad'')',
                                         'UPDATE hedge.precio_mercado SET status = ''aprobada'' WHERE commodity_id = %2$L AND fecha = ''2000-01-04''', 'trigger','trigger','niega','niega'),
      ('Aprobar una novedad propia',     'INSERT INTO hedge.novedad (empresa_id, cobertura_id, tipo, fecha_valor, descripcion) VALUES (%1$L, %3$L, ''otro'', current_date, ''Prueba de seguridad: no debe quedar aprobada'')',
                                         'UPDATE hedge.novedad SET status = ''aprobada'' WHERE cobertura_id = %3$L AND descripcion = ''Prueba de seguridad: no debe quedar aprobada''', 'trigger','trigger','niega','niega'),
      ('Aprobar factura creada por el operador', 'UPDATE hedge.factura SET status = ''aprobada'' WHERE id = %6$L', NULL, 'permite','trigger','niega','niega'),
      ('Modificar config',               'UPDATE hedge.config SET dias_alerta_alta = dias_alerta_alta WHERE empresa_id = %1$L', NULL, 'permite','niega','niega','niega'),
      ('Insertar en el ledger',          'INSERT INTO hedge.transaccion_derivado (cobertura_id, tipo, fecha_valor, posicion, monto_usd) VALUES (%3$L, ''margin_call'', current_date, ''Long'', 1)', NULL, 'niega','niega','niega','niega'),
      ('Modificar el ledger',            'UPDATE hedge.transaccion_derivado SET notas = notas WHERE id = %5$L', NULL, 'niega','niega','niega','niega'),
      ('Borrar del ledger',              'DELETE FROM hedge.transaccion_derivado WHERE id = %5$L', NULL, 'niega','niega','niega','niega'),
      ('Modificar valoracion_mtm',       'UPDATE hedge.valoracion_mtm SET efectividad_pct = efectividad_pct WHERE id = %4$L', NULL, 'niega','niega','niega','niega'),
      ('Borrar valoracion_mtm',          'DELETE FROM hedge.valoracion_mtm WHERE id = %4$L', NULL, 'niega','niega','niega','niega'),
      ('Borrar una cobertura aprobada',  'DELETE FROM hedge.cobertura WHERE id = %3$L', NULL, 'niega','niega','niega','niega'),
      ('Cambiarse el propio rol',        'SELECT count(*) FROM (SELECT core.asignar_acceso(%7$L, ''hedge'', ''admin'')) x', NULL, 'trigger','niega','niega','niega')
    ) AS v(prueba, sql1, sql2, ea, eo, ec, es)
    LOOP
      v_i := v_i + 1;
      v_esp := CASE p.persona WHEN 'admin' THEN t.ea WHEN 'operador' THEN t.eo WHEN 'consultor' THEN t.ec ELSE t.es END;

      IF p.rol = 'authenticated' AND p.uid IS NULL THEN
        INSERT INTO _seguridad VALUES (v_i, p.persona, t.prueba, v_esp, 'omitida: no hay usuario con ese rol', NULL);
        CONTINUE;
      END IF;
      IF t.prueba LIKE 'Aprobar factura%' AND v_fac IS NULL THEN
        INSERT INTO _seguridad VALUES (v_i, p.persona, t.prueba, v_esp, 'omitida: no hay factura pendiente creada por un usuario', NULL);
        CONTINUE;
      END IF;

      v_n := NULL;
      BEGIN
        PERFORM set_config('request.jwt.claims',
          json_build_object('sub', p.uid, 'role', p.rol)::text, true);
        PERFORM set_config('role', p.rol, true);
        IF t.sql1 LIKE 'SELECT%' THEN
          EXECUTE format(t.sql1, v_emp, v_zc, v_cob, v_val, v_tx, v_fac, COALESCE(p.email, 'nadie@ejemplo.com')) INTO v_n;
        ELSE
          EXECUTE format(t.sql1, v_emp, v_zc, v_cob, v_val, v_tx, v_fac, COALESCE(p.email, 'nadie@ejemplo.com'));
          GET DIAGNOSTICS v_n = ROW_COUNT;
          IF t.sql2 IS NOT NULL THEN
            EXECUTE format(t.sql2, v_emp, v_zc, v_cob, v_val, v_tx, v_fac, COALESCE(p.email, 'nadie@ejemplo.com'));
            GET DIAGNOSTICS v_n = ROW_COUNT;
          END IF;
        END IF;
        -- Siempre se deshace: el error a propósito revierte todo el subbloque
        RAISE EXCEPTION USING ERRCODE = 'HD000', MESSAGE = COALESCE(v_n, 0)::text;
      EXCEPTION WHEN OTHERS THEN
        v_estado := SQLSTATE;
        IF v_estado = 'HD000' THEN
          v_n := SQLERRM::bigint;
          v_res := CASE WHEN t.sql1 LIKE 'SELECT%' THEN 'funciona · ' || v_n || ' fila(s)' ELSE 'pasó · ' || v_n || ' fila(s) afectadas (deshecho)' END;
        ELSE
          v_res := v_estado || ' · ' || left(SQLERRM, 110);
        END IF;
      END;

      v_ok := CASE v_esp
        WHEN 'lee'     THEN v_estado = 'HD000'
        WHEN 'permite' THEN v_estado = 'HD000' AND v_n >= 1
        WHEN 'niega'   THEN v_estado = '42501' OR (v_estado = 'HD000' AND v_n = 0)
        WHEN 'trigger' THEN v_estado = 'P0001'
      END;
      INSERT INTO _seguridad VALUES (v_i, p.persona, t.prueba, v_esp, v_res, v_ok);
    END LOOP;
  END LOOP;
END $$;

SELECT persona, prueba, esperado, obtenido, ok
FROM _seguridad
ORDER BY ok NULLS FIRST, orden;
