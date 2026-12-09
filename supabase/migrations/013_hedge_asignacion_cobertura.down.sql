-- ============================================================
-- HedgeDesk Lite · Reversa de 013 · Asignación y reasignación de coberturas
-- Vuelve al estado de 012: borra la tabla de asignaciones (es derivada: las
-- partidas de la designación siguen en cobertura.factura_id / contrato_id),
-- la novedad 'reasignacion', la anulación de facturas, la ventana de designación,
-- registrar_pago_factura y restaura las funciones y la vista de 004/005/012.
-- No corre si ya hay reasignaciones o facturas anuladas: esas no tienen dónde
-- quedar en el esquema anterior (el bloque lo dice y no cambia nada).
-- ============================================================

DO $$
DECLARE v_n int; v_f int;
BEGIN
  SELECT count(*) INTO v_n FROM hedge.novedad WHERE tipo = 'reasignacion';
  SELECT count(*) INTO v_f FROM hedge.factura WHERE status = 'anulada';
  IF v_n > 0 OR v_f > 0 THEN
    RAISE EXCEPTION 'No se puede revertir 013: hay % novedad(es) de reasignación y % factura(s) anulada(s). No se cambió nada.', v_n, v_f;
  END IF;
END $$;

-- vista y funciones como estaban
CREATE OR REPLACE VIEW hedge.v_alerta
WITH (security_invoker = true)
AS
WITH hoy AS (
  SELECT hedge.hoy_bogota() AS d
),
vig AS (
  SELECT c.* FROM hedge.cobertura c
  WHERE c.status = 'aprobada' AND c.estado = 'vigente'
),
alertas AS (
  -- 1 · Coberturas por vencer (días de config) o vencidas y aún vigentes
  SELECT c.empresa_id,
         'cobertura_vence'::text AS tipo,
         CASE WHEN c.fecha_vencimiento - h.d <= cf.dias_alerta_alta THEN 'alta'
              WHEN c.fecha_vencimiento - h.d <= cf.dias_alerta_media THEN 'media'
              ELSE 'baja' END::text AS severidad,
         'cobertura'::text AS entidad,
         c.id AS entidad_id,
         c.codigo::text AS codigo,
         CASE WHEN c.fecha_vencimiento < h.d THEN 'Cobertura vencida y aún vigente'
              WHEN c.fecha_vencimiento = h.d THEN 'Cobertura vence hoy'
              ELSE 'Cobertura por vencer' END::text AS titulo,
         CASE WHEN c.fecha_vencimiento < h.d
              THEN format('Venció el %s. Registra su cierre, ejercicio o expiración en Novedades.', to_char(c.fecha_vencimiento, 'DD/MM/YYYY'))
              ELSE format('Vence el %s. Decide si se cierra, se ejerce o se hace roll-over.', to_char(c.fecha_vencimiento, 'DD/MM/YYYY')) END AS detalle,
         c.fecha_vencimiento AS fecha_ref,
         (c.fecha_vencimiento - h.d)::int AS dias,
         'coberturas.html'::text AS pantalla
  FROM vig c
  JOIN hedge.config cf ON cf.empresa_id = c.empresa_id
  CROSS JOIN hoy h
  WHERE c.fecha_vencimiento - h.d <= cf.dias_alerta_baja

  UNION ALL
  -- 2 · Facturas aprobadas sin pagar que vencen pronto o ya vencieron
  SELECT f.empresa_id, 'factura_vence',
         CASE WHEN f.fecha_vencimiento < h.d THEN 'alta' ELSE 'media' END,
         'factura', f.id, f.numero_factura,
         CASE WHEN f.fecha_vencimiento < h.d THEN 'Factura vencida sin pagar'
              WHEN f.fecha_vencimiento = h.d THEN 'Factura vence hoy'
              ELSE 'Factura por pagar' END,
         format('%s · USD %s · vence el %s.', p.nombre, to_char(f.monto_usd, 'FM999,999,999,990.00'), to_char(f.fecha_vencimiento, 'DD/MM/YYYY')),
         f.fecha_vencimiento, (f.fecha_vencimiento - h.d)::int,
         'facturas.html?factura=' || f.id
  FROM hedge.factura f
  JOIN hedge.contraparte p ON p.id = f.proveedor_id
  JOIN hedge.config cf ON cf.empresa_id = f.empresa_id
  CROSS JOIN hoy h
  WHERE f.status = 'aprobada' AND f.status_pago = 'pendiente'
    AND f.fecha_vencimiento - h.d <= cf.dias_alerta_media

  UNION ALL
  -- 3 · Falta el precio (o la TRM) aprobado de hoy. Solo días hábiles y solo
  --     commodities con coberturas vigentes; la TRM si hay alguna vigente.
  SELECT k.empresa_id, 'precio_faltante', 'media', 'commodity', k.id, k.codigo,
         CASE WHEN k.codigo = 'USDCOP' THEN 'Falta la TRM aprobada de hoy' ELSE 'Falta el precio aprobado de hoy' END,
         CASE WHEN EXISTS (SELECT 1 FROM hedge.precio_mercado p WHERE p.commodity_id = k.id AND p.fecha = h.d AND p.status = 'pendiente')
              THEN format('%s: hay una captura pendiente; otro usuario debe aprobarla.', k.nombre)
              ELSE format('%s: todavía no se ha capturado el precio de hoy.', k.nombre) END,
         h.d, 0, 'precios.html'
  FROM hedge.commodity k
  CROSS JOIN hoy h
  WHERE k.activo
    AND extract(isodow FROM h.d) < 6
    AND (CASE WHEN k.codigo = 'USDCOP'
              THEN EXISTS (SELECT 1 FROM vig c WHERE c.empresa_id = k.empresa_id)
              ELSE EXISTS (SELECT 1 FROM vig c WHERE c.commodity_id = k.id) END)
    AND NOT EXISTS (SELECT 1 FROM hedge.precio_mercado p WHERE p.commodity_id = k.id AND p.fecha = h.d AND p.status = 'aprobada')

  UNION ALL
  -- 4 · Efectividad fuera de la banda interna en la última valoración guardada
  SELECT c.empresa_id, 'fuera_banda', 'alta', 'cobertura', c.id, c.codigo,
         'Efectividad fuera de la banda',
         format('Valoración del %s: efectividad %s %% (banda interna de alerta %s–%s %%). %s USD %s.',
                to_char(v.fecha_valoracion, 'DD/MM/YYYY'), v.efectividad_pct, v.umbral_min, v.umbral_max,
                CASE WHEN v.regla_particion = 'nic39-banda' THEN 'Inefectiva (regla anterior)'
                     WHEN v.tipo_cobertura_niif9 = 'flujo_efectivo' THEN 'Inefectiva'
                     ELSE 'A resultados' END,
                to_char(v.inefectivo_usd, 'FM999,999,999,990.00')),
         v.fecha_valoracion, (h.d - v.fecha_valoracion)::int,
         'mtm.html?fecha=' || v.fecha_valoracion
  FROM vig c
  CROSS JOIN hoy h
  JOIN LATERAL (
    SELECT x.fecha_valoracion, x.efectividad_pct, x.umbral_min, x.umbral_max, x.inefectivo_usd, x.en_rango,
           x.tipo_cobertura_niif9, x.regla_particion
    FROM hedge.valoracion_mtm x
    WHERE x.cobertura_id = c.id
    ORDER BY x.fecha_valoracion DESC, x.en_rango ASC
    LIMIT 1
  ) v ON true
  WHERE NOT v.en_rango

  UNION ALL
  -- 5 · Cobertura vigente sin valoración guardada en más de 3 días
  SELECT c.empresa_id, 'sin_valoracion', 'media', 'cobertura', c.id, c.codigo,
         'Sin valoración guardada reciente',
         CASE WHEN u.ult IS NULL
              THEN format('Nunca se ha guardado su MTM; posición abierta desde el %s.', to_char(a.abierta, 'DD/MM/YYYY'))
              ELSE format('Última valoración guardada: %s, hace %s días.', to_char(u.ult, 'DD/MM/YYYY'), h.d - u.ult) END,
         COALESCE(u.ult, a.abierta), (h.d - COALESCE(u.ult, a.abierta))::int,
         'mtm.html'
  FROM vig c
  CROSS JOIN hoy h
  CROSS JOIN LATERAL (SELECT max(x.fecha_valoracion) AS ult FROM hedge.valoracion_mtm x WHERE x.cobertura_id = c.id) u
  CROSS JOIN LATERAL (SELECT min(p.fecha_valor) AS abierta FROM hedge.v_posicion_vigente p WHERE p.cobertura_id = c.id) a
  WHERE a.abierta IS NOT NULL
    AND h.d - COALESCE(u.ult, a.abierta) > 3

  UNION ALL
  -- 6 · Contrato sobrecubierto: toneladas cubiertas > 101 % del contrato
  --     (1 % de tolerancia por el redondeo de la conversión t ↔ bu/st)
  SELECT k.empresa_id, 'sobrecobertura', 'media', 'contrato', k.id, k.numero_contrato,
         'Contrato sobrecubierto',
         format('Cubiertas %s t de %s t (%s %%). Revisa las coberturas del contrato.',
                to_char(x.cub, 'FM999,999,990.00'), to_char(k.cantidad_total, 'FM999,999,990.00'),
                to_char(x.cub * 100 / k.cantidad_total, 'FM990.0')),
         h.d, NULL::int, 'coberturas.html'
  FROM hedge.contrato_compra k
  JOIN hedge.commodity m ON m.id = k.commodity_id
  CROSS JOIN hoy h
  CROSS JOIN LATERAL (
    SELECT sum(p.cantidad_vigente * c.ratio_cobertura_pct / 100 / m.factor_comercial_a_fisica) AS cub
    FROM hedge.v_posicion_vigente p
    JOIN hedge.cobertura c ON c.id = p.cobertura_id
    WHERE c.contrato_id = k.id AND c.commodity_id = k.commodity_id
  ) x
  WHERE k.status = 'activo'
    AND m.factor_comercial_a_fisica IS NOT NULL
    AND x.cub > k.cantidad_total * 1.01

  UNION ALL
  -- 7 · Cobertura vigente sin partida asignada (compra prevista)
  SELECT c.empresa_id, 'sin_partida', 'info', 'cobertura', c.id, c.codigo,
         'Cobertura sin partida asignada',
         'Cubre: ' || left(COALESCE(c.partida_cubierta, '—'), 140),
         c.fecha_inicio, NULL::int, 'coberturas.html'
  FROM vig c
  WHERE c.contrato_id IS NULL AND c.factura_id IS NULL

  UNION ALL
  -- 8 · Registros por aprobar (uno por tipo), sin contar los que creó quien consulta
  --     (no los puede aprobar él mismo)
  SELECT x.empresa_id, 'por_aprobar', 'info', x.entidad, NULL::uuid, NULL::text,
         x.titulo, format('%s registro(s) esperan que otro operador o administrador los apruebe.', x.n),
         h.d, NULL::int, x.pantalla
  FROM (
    SELECT c.empresa_id, 'cobertura'::text AS entidad, 'Coberturas por aprobar'::text AS titulo, count(*) AS n, 'coberturas.html'::text AS pantalla
      FROM hedge.cobertura c WHERE c.status = 'pendiente' AND COALESCE(c.created_by <> auth.uid(), true) GROUP BY c.empresa_id
    UNION ALL
    SELECT f.empresa_id, 'factura', 'Facturas por aprobar', count(*), 'facturas.html'
      FROM hedge.factura f WHERE f.status = 'pendiente' AND COALESCE(f.created_by <> auth.uid(), true) GROUP BY f.empresa_id
    UNION ALL
    SELECT n.empresa_id, 'novedad', 'Novedades por aprobar', count(*), 'novedades.html'
      FROM hedge.novedad n WHERE n.status = 'pendiente' AND COALESCE(n.created_by <> auth.uid(), true) GROUP BY n.empresa_id
    UNION ALL
    SELECT k.empresa_id, 'precio_mercado', 'Precios por aprobar', count(*), 'precios.html'
      FROM hedge.precio_mercado p JOIN hedge.commodity k ON k.id = p.commodity_id
     WHERE p.status = 'pendiente' AND COALESCE(p.created_by <> auth.uid(), true) GROUP BY k.empresa_id
  ) x
  CROSS JOIN hoy h
)
SELECT a.*,
       CASE a.severidad WHEN 'alta' THEN 1 WHEN 'media' THEN 2 WHEN 'baja' THEN 3 ELSE 4 END AS orden
FROM alertas a;

CREATE OR REPLACE FUNCTION hedge.fn_flujo_aprobacion()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_meta        text[] := ARRAY['status','approved_by','approved_at','motivo_rechazo','updated_at'];
  v_permitidas  text[] := CASE WHEN TG_NARGS > 0 THEN string_to_array(TG_ARGV[0], ',') ELSE ARRAY[]::text[] END;
  v_cambio      boolean;
  v_uid         uuid := auth.uid();
BEGIN
  IF current_setting('hedge.interno', true) = '1' THEN
    RETURN NEW;
  END IF;

  NEW.created_by := OLD.created_by;
  NEW.created_at := OLD.created_at;
  v_cambio := (to_jsonb(NEW) - v_meta) <> (to_jsonb(OLD) - v_meta);

  -- SQL directo: se completa la auditoría y se deja pasar
  IF hedge.es_sql_directo() THEN
    IF NEW.status IS DISTINCT FROM OLD.status AND NEW.status IN ('aprobada','rechazada') THEN
      NEW.approved_at := COALESCE(NEW.approved_at, now());
    END IF;
    RETURN NEW;
  END IF;

  -- ---------- cambio de estado ----------
  IF NEW.status IS DISTINCT FROM OLD.status THEN
    IF NOT hedge.es_operador_o_admin() THEN
      RAISE EXCEPTION 'Solo un operador o administrador de HedgeDesk puede cambiar el estado (hedge.% %).', TG_TABLE_NAME, OLD.id;
    END IF;

    -- novedad rechazada → cerrada: archivar (cualquier operador/admin, sin tocar contenido)
    IF TG_TABLE_NAME = 'novedad' AND OLD.status = 'rechazada' AND NEW.status = 'cerrada' THEN
      IF v_cambio THEN
        RAISE EXCEPTION 'Al archivar una novedad rechazada no se cambia su contenido (novedad %).', OLD.id;
      END IF;
      NEW.approved_by := OLD.approved_by;
      NEW.approved_at := OLD.approved_at;
      NEW.motivo_rechazo := OLD.motivo_rechazo;
      RETURN NEW;
    END IF;

    IF OLD.status <> 'pendiente' THEN
      RAISE EXCEPTION 'El registro % de hedge.% ya está "%" desde %; su estado no se puede cambiar.', OLD.id, TG_TABLE_NAME, OLD.status, OLD.approved_at;
    END IF;
    IF NEW.status NOT IN ('aprobada','rechazada') THEN
      RAISE EXCEPTION 'Transición no permitida en hedge.%: pendiente → %. Solo aprobada o rechazada.', TG_TABLE_NAME, NEW.status;
    END IF;
    IF OLD.created_by = v_uid THEN
      RAISE EXCEPTION 'No puedes aprobar ni rechazar un registro que tú mismo creaste (hedge.% %). Pide a otro operador o administrador.', TG_TABLE_NAME, OLD.id;
    END IF;
    IF v_cambio THEN
      RAISE EXCEPTION 'No se cambia el contenido y el estado en la misma operación (hedge.% %). Primero edita, luego aprueba.', TG_TABLE_NAME, OLD.id;
    END IF;
    IF NEW.status = 'rechazada' AND COALESCE(btrim(NEW.motivo_rechazo), '') = '' THEN
      RAISE EXCEPTION 'El rechazo exige motivo_rechazo (hedge.% %).', TG_TABLE_NAME, OLD.id;
    END IF;
    IF NEW.status = 'aprobada' THEN
      NEW.motivo_rechazo := NULL;
    END IF;
    NEW.approved_by := v_uid;
    NEW.approved_at := now();
    RETURN NEW;
  END IF;

  -- ---------- estado sin cambio: edición de contenido ----------
  NEW.approved_by := OLD.approved_by;
  NEW.approved_at := OLD.approved_at;
  NEW.motivo_rechazo := OLD.motivo_rechazo;
  IF NOT v_cambio THEN
    RETURN NEW;
  END IF;
  IF NOT hedge.es_operador_o_admin() THEN
    RAISE EXCEPTION 'Solo un operador o administrador de HedgeDesk puede editar (hedge.% %).', TG_TABLE_NAME, OLD.id;
  END IF;
  IF OLD.status = 'pendiente' THEN
    IF OLD.created_by IS DISTINCT FROM v_uid AND NOT hedge.es_admin() THEN
      RAISE EXCEPTION 'Solo quien creó el registro o un administrador puede editarlo mientras está pendiente (hedge.% %).', TG_TABLE_NAME, OLD.id;
    END IF;
    RETURN NEW;
  END IF;
  IF OLD.status = 'aprobada' THEN
    IF (to_jsonb(NEW) - v_meta - v_permitidas) <> (to_jsonb(OLD) - v_meta - v_permitidas) THEN
      RAISE EXCEPTION 'El registro % de hedge.% está aprobado y no se edita. Registra una novedad.', OLD.id, TG_TABLE_NAME;
    END IF;
    RETURN NEW;
  END IF;
  RAISE EXCEPTION 'El registro % de hedge.% está "%" y no se edita. Crea uno nuevo.', OLD.id, TG_TABLE_NAME, OLD.status;
END $$;

CREATE OR REPLACE FUNCTION hedge.fn_novedad_validar()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_cob hedge.cobertura%ROWTYPE;
  v_leg record;
BEGIN
  IF TG_OP = 'UPDATE' THEN
    -- Solo se revalida la edición de contenido mientras está pendiente
    IF current_setting('hedge.interno', true) = '1' OR OLD.status <> 'pendiente' OR NEW.status <> 'pendiente' THEN
      RETURN NEW;
    END IF;
  END IF;

  SELECT * INTO v_cob FROM hedge.cobertura WHERE id = NEW.cobertura_id;
  IF NOT FOUND OR v_cob.empresa_id <> NEW.empresa_id THEN
    RAISE EXCEPTION 'cobertura_id % no existe en tu empresa', NEW.cobertura_id;
  END IF;

  IF NEW.tipo <> 'otro' THEN
    IF v_cob.status <> 'aprobada' THEN
      RAISE EXCEPTION 'La cobertura % está "%": solo se registran novedades sobre coberturas aprobadas', v_cob.codigo, v_cob.status;
    END IF;
    IF v_cob.estado <> 'vigente' THEN
      RAISE EXCEPTION 'La cobertura % ya está cerrada', v_cob.codigo;
    END IF;
  END IF;

  CASE NEW.tipo
    WHEN 'rollover' THEN
      IF NEW.precio IS NULL THEN
        RAISE EXCEPTION 'rollover: precio (de cierre de la pata vigente) es obligatorio';
      END IF;
      IF NEW.nuevo_strike IS NULL THEN
        RAISE EXCEPTION 'rollover: nuevo_strike es obligatorio';
      END IF;
      IF NEW.nueva_fecha_vencimiento IS NULL OR NEW.nueva_fecha_vencimiento <= NEW.fecha_valor THEN
        RAISE EXCEPTION 'rollover: nueva_fecha_vencimiento es obligatoria y posterior a fecha_valor (%)', NEW.fecha_valor;
      END IF;
      IF v_cob.tipo_instrumento = 'collar' THEN
        IF NEW.nuevo_strike_2 IS NULL OR NEW.nuevo_strike_2 <= NEW.nuevo_strike THEN
          RAISE EXCEPTION 'rollover de collar: nuevo_strike_2 (call) es obligatorio y mayor que nuevo_strike (put)';
        END IF;
      ELSIF NEW.nuevo_strike_2 IS NOT NULL THEN
        RAISE EXCEPTION 'nuevo_strike_2 solo aplica a collares';
      END IF;
    WHEN 'cierre_anticipado', 'ejercicio', 'expiracion' THEN
      IF NEW.precio IS NULL THEN
        RAISE EXCEPTION '%: precio (de liquidación del subyacente) es obligatorio', NEW.tipo;
      END IF;
    WHEN 'margin_call' THEN
      IF NEW.monto_usd IS NULL OR NEW.monto_usd = 0 THEN
        RAISE EXCEPTION 'margin_call: monto_usd es obligatorio (+ aporte, - devolución)';
      END IF;
      IF COALESCE(btrim(NEW.soporte_path), '') = '' THEN
        RAISE EXCEPTION 'margin_call: el soporte documental es obligatorio (soporte_path)';
      END IF;
    WHEN 'correccion' THEN
      IF NEW.campo_corregido IS NULL THEN
        RAISE EXCEPTION 'correccion: campo_corregido es obligatorio (strike, strike_2, cantidad, prima_usd, numero_ticket, fecha_vencimiento)';
      END IF;
      IF COALESCE(btrim(NEW.valor_nuevo), '') = '' THEN
        RAISE EXCEPTION 'correccion: valor_nuevo es obligatorio';
      END IF;
      IF NEW.campo_corregido = 'fecha_vencimiento' THEN
        IF NEW.transaccion_id IS NOT NULL THEN
          RAISE EXCEPTION 'correccion de fecha_vencimiento: no lleva transaccion_id (es un campo de la cobertura)';
        END IF;
        BEGIN
          PERFORM NEW.valor_nuevo::date;
        EXCEPTION WHEN others THEN
          RAISE EXCEPTION 'correccion de fecha_vencimiento: valor_nuevo "%" no es una fecha AAAA-MM-DD', NEW.valor_nuevo;
        END;
        NEW.valor_anterior := COALESCE(NEW.valor_anterior, v_cob.fecha_vencimiento::text);
      ELSE
        IF NEW.transaccion_id IS NULL THEN
          RAISE EXCEPTION 'correccion de %: transaccion_id (pata vigente a corregir) es obligatorio', NEW.campo_corregido;
        END IF;
        SELECT * INTO v_leg FROM hedge.v_posicion_vigente WHERE id = NEW.transaccion_id AND cobertura_id = NEW.cobertura_id;
        IF NOT FOUND THEN
          RAISE EXCEPTION 'La transacción % no es una pata vigente de la cobertura %', NEW.transaccion_id, v_cob.codigo;
        END IF;
        IF NEW.campo_corregido = 'strike_2' AND v_cob.tipo_instrumento <> 'collar' THEN
          RAISE EXCEPTION 'strike_2 solo existe en collares';
        END IF;
        IF NEW.campo_corregido IN ('strike','strike_2','cantidad','prima_usd') THEN
          BEGIN
            PERFORM NEW.valor_nuevo::numeric;
          EXCEPTION WHEN others THEN
            RAISE EXCEPTION 'correccion de %: valor_nuevo "%" no es numérico', NEW.campo_corregido, NEW.valor_nuevo;
          END;
        END IF;
        NEW.valor_anterior := COALESCE(NEW.valor_anterior,
          CASE NEW.campo_corregido
            WHEN 'strike' THEN v_leg.strike::text
            WHEN 'strike_2' THEN v_leg.strike_2::text
            WHEN 'cantidad' THEN v_leg.cantidad::text
            WHEN 'prima_usd' THEN v_leg.prima_usd::text
            WHEN 'numero_ticket' THEN v_leg.numero_ticket
          END);
      END IF;
    WHEN 'otro' THEN
      NULL;
  END CASE;
  RETURN NEW;
END $$;

CREATE OR REPLACE FUNCTION hedge.fn_novedad_aprobada()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_cob       hedge.cobertura%ROWTYPE;
  v_com       hedge.commodity%ROWTYPE;
  v_leg       record;
  v_res       record;
  v_cant      numeric;
  v_cant_new  numeric;
  v_uid       uuid := COALESCE(NEW.approved_by, auth.uid());
  v_tipo_tx   text;
BEGIN
  IF NEW.status <> 'aprobada' OR OLD.status = 'aprobada' THEN
    RETURN NULL;
  END IF;
  PERFORM set_config('hedge.interno', '1', true);

  SELECT * INTO v_cob FROM hedge.cobertura WHERE id = NEW.cobertura_id FOR UPDATE;
  SELECT * INTO v_com FROM hedge.commodity WHERE id = v_cob.commodity_id;

  IF NEW.tipo <> 'otro' THEN
    IF v_cob.status <> 'aprobada' OR v_cob.estado <> 'vigente' THEN
      RAISE EXCEPTION 'La cobertura % no está vigente (status %, estado %); la novedad no se puede aplicar', v_cob.codigo, v_cob.status, v_cob.estado;
    END IF;
    SELECT * INTO v_leg FROM hedge.v_posicion_vigente
     WHERE cobertura_id = v_cob.id
     ORDER BY fecha_valor DESC, created_at DESC
     LIMIT 1;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'La cobertura % no tiene pata vigente en el ledger', v_cob.codigo;
    END IF;
  END IF;

  CASE NEW.tipo
    -- ---------------- rollover: cierre de la pata vigente + apertura nueva ----------------
    WHEN 'rollover' THEN
      v_res := hedge.fn_resultado_intrinseco(v_cob.tipo_instrumento, v_leg.posicion, v_leg.strike, v_leg.strike_2,
                 NEW.precio, v_leg.cantidad_vigente, v_cob.ratio_cobertura_pct, v_com.factor_a_usd, v_com.tipo, NEW.precio);
      INSERT INTO hedge.transaccion_derivado
        (cobertura_id, novedad_id, tipo, fecha_valor, posicion, cantidad, strike, strike_2, prima_usd,
         precio_liquidacion, resultado_realizado_usd, abre_posicion, cierra_a, notas, created_by)
      VALUES
        (v_cob.id, NEW.id, 'rollover_cierre', NEW.fecha_valor, v_leg.posicion, v_leg.cantidad_vigente, v_leg.strike, v_leg.strike_2, 0,
         NEW.precio, v_res.mtm_usd, false, v_leg.id, NEW.descripcion, v_uid);
      INSERT INTO hedge.transaccion_derivado
        (cobertura_id, novedad_id, tipo, fecha_valor, posicion, cantidad, strike, strike_2, prima_usd,
         abre_posicion, numero_ticket, soporte_path, notas, created_by)
      VALUES
        (v_cob.id, NEW.id, 'rollover_apertura', NEW.fecha_valor, v_leg.posicion, COALESCE(NEW.cantidad, v_leg.cantidad_vigente),
         NEW.nuevo_strike, NEW.nuevo_strike_2, 0, true, v_leg.numero_ticket, NEW.soporte_path, NEW.descripcion, v_uid);
      UPDATE hedge.cobertura
         SET strike = NEW.nuevo_strike,
             strike_2 = NEW.nuevo_strike_2,
             fecha_vencimiento = NEW.nueva_fecha_vencimiento,
             contrato_futuro = COALESCE(NEW.nuevo_contrato_futuro, contrato_futuro)
       WHERE id = v_cob.id;

    -- ---------------- cierres: anticipado, ejercicio, expiración ----------------
    WHEN 'cierre_anticipado', 'ejercicio', 'expiracion' THEN
      v_cant := COALESCE(NEW.cantidad, v_leg.cantidad_vigente);
      IF v_cant > v_leg.cantidad_vigente THEN
        RAISE EXCEPTION 'La cantidad a cerrar (%) supera la vigente (%) de la cobertura %', v_cant, v_leg.cantidad_vigente, v_cob.codigo;
      END IF;
      v_tipo_tx := CASE NEW.tipo WHEN 'cierre_anticipado' THEN 'cierre' ELSE NEW.tipo END;
      v_res := hedge.fn_resultado_intrinseco(v_cob.tipo_instrumento, v_leg.posicion, v_leg.strike, v_leg.strike_2,
                 NEW.precio, v_cant, v_cob.ratio_cobertura_pct, v_com.factor_a_usd, v_com.tipo, NEW.precio);
      INSERT INTO hedge.transaccion_derivado
        (cobertura_id, novedad_id, tipo, fecha_valor, posicion, cantidad, strike, strike_2, prima_usd,
         precio_liquidacion, resultado_realizado_usd, abre_posicion, cierra_a, soporte_path, notas, created_by)
      VALUES
        (v_cob.id, NEW.id, v_tipo_tx, NEW.fecha_valor, v_leg.posicion, v_cant, v_leg.strike, v_leg.strike_2, 0,
         NEW.precio, v_res.mtm_usd, false, v_leg.id, NEW.soporte_path, NEW.descripcion, v_uid);
      IF NOT EXISTS (SELECT 1 FROM hedge.v_posicion_vigente WHERE cobertura_id = v_cob.id) THEN
        UPDATE hedge.cobertura SET estado = 'cerrada' WHERE id = v_cob.id;
      END IF;

    -- ---------------- margin call: flujo de caja, no cambia la posición ----------------
    WHEN 'margin_call' THEN
      INSERT INTO hedge.transaccion_derivado
        (cobertura_id, novedad_id, tipo, fecha_valor, posicion, monto_usd, abre_posicion, soporte_path, notas, created_by)
      VALUES
        (v_cob.id, NEW.id, 'margin_call', NEW.fecha_valor, v_leg.posicion, NEW.monto_usd, false, NEW.soporte_path, NEW.descripcion, v_uid);

    -- ---------------- corrección: reversa + reemplazo (nunca se edita el original) ----------------
    WHEN 'correccion' THEN
      IF NEW.campo_corregido = 'fecha_vencimiento' THEN
        UPDATE hedge.cobertura SET fecha_vencimiento = NEW.valor_nuevo::date WHERE id = v_cob.id;
        INSERT INTO hedge.transaccion_derivado
          (cobertura_id, novedad_id, tipo, fecha_valor, posicion, abre_posicion, notas, created_by)
        VALUES
          (v_cob.id, NEW.id, 'ajuste', NEW.fecha_valor, v_leg.posicion, false,
           format('Corrección de fecha_vencimiento: %s → %s. %s', NEW.valor_anterior, NEW.valor_nuevo, NEW.descripcion), v_uid);
      ELSE
        SELECT * INTO v_leg FROM hedge.v_posicion_vigente WHERE id = NEW.transaccion_id AND cobertura_id = v_cob.id;
        IF NOT FOUND THEN
          RAISE EXCEPTION 'La transacción % ya no es una pata vigente de %', NEW.transaccion_id, v_cob.codigo;
        END IF;
        v_cant_new := CASE WHEN NEW.campo_corregido = 'cantidad'
                           THEN NEW.valor_nuevo::numeric - (v_leg.cantidad - v_leg.cantidad_vigente)
                           ELSE v_leg.cantidad_vigente END;
        IF v_cant_new <= 0 THEN
          RAISE EXCEPTION 'La cantidad corregida (%) no deja posición vigente tras los cierres ya registrados', NEW.valor_nuevo;
        END IF;
        -- reversa de la pata vigente
        INSERT INTO hedge.transaccion_derivado
          (cobertura_id, novedad_id, tipo, fecha_valor, posicion, cantidad, strike, strike_2, prima_usd,
           abre_posicion, compensa_a, notas, created_by)
        VALUES
          (v_cob.id, NEW.id, 'ajuste', NEW.fecha_valor, v_leg.posicion, v_leg.cantidad_vigente, v_leg.strike, v_leg.strike_2, -v_leg.prima_usd,
           false, v_leg.id, format('Reversa por corrección de %s (%s → %s)', NEW.campo_corregido, NEW.valor_anterior, NEW.valor_nuevo), v_uid);
        -- reemplazo con el valor corregido
        INSERT INTO hedge.transaccion_derivado
          (cobertura_id, novedad_id, tipo, fecha_valor, posicion, cantidad, strike, strike_2, prima_usd,
           abre_posicion, numero_ticket, notas, created_by)
        VALUES
          (v_cob.id, NEW.id, 'ajuste', NEW.fecha_valor, v_leg.posicion,
           v_cant_new,
           CASE WHEN NEW.campo_corregido = 'strike'    THEN NEW.valor_nuevo::numeric ELSE v_leg.strike END,
           CASE WHEN NEW.campo_corregido = 'strike_2'  THEN NEW.valor_nuevo::numeric ELSE v_leg.strike_2 END,
           CASE WHEN NEW.campo_corregido = 'prima_usd' THEN NEW.valor_nuevo::numeric ELSE v_leg.prima_usd END,
           true,
           CASE WHEN NEW.campo_corregido = 'numero_ticket' THEN NEW.valor_nuevo ELSE v_leg.numero_ticket END,
           format('Pata corregida: %s = %s. %s', NEW.campo_corregido, NEW.valor_nuevo, NEW.descripcion), v_uid);
        -- encabezado de la cobertura en línea con la pata
        UPDATE hedge.cobertura
           SET strike        = CASE WHEN NEW.campo_corregido = 'strike'        THEN NEW.valor_nuevo::numeric ELSE strike END,
               strike_2      = CASE WHEN NEW.campo_corregido = 'strike_2'      THEN NEW.valor_nuevo::numeric ELSE strike_2 END,
               cantidad      = CASE WHEN NEW.campo_corregido = 'cantidad'      THEN NEW.valor_nuevo::numeric ELSE cantidad END,
               prima_usd     = CASE WHEN NEW.campo_corregido = 'prima_usd'     THEN NEW.valor_nuevo::numeric ELSE prima_usd END,
               numero_ticket = CASE WHEN NEW.campo_corregido = 'numero_ticket' THEN NEW.valor_nuevo ELSE numero_ticket END
         WHERE id = v_cob.id;
      END IF;

    WHEN 'otro' THEN
      NULL;
  END CASE;

  UPDATE hedge.novedad SET status = 'cerrada' WHERE id = NEW.id;
  PERFORM set_config('hedge.interno', '0', true);
  RETURN NULL;
END $$;

CREATE OR REPLACE FUNCTION hedge.fn_cobertura_aprobada()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.status = 'aprobada' AND (TG_OP = 'INSERT' OR OLD.status IS DISTINCT FROM 'aprobada') THEN
    INSERT INTO hedge.transaccion_derivado
      (cobertura_id, tipo, fecha_valor, posicion, cantidad, strike, strike_2, prima_usd,
       abre_posicion, numero_ticket, soporte_path, notas, created_by)
    VALUES
      (NEW.id, 'apertura', NEW.fecha_contratacion, NEW.posicion, NEW.cantidad, NEW.strike, NEW.strike_2, NEW.prima_usd,
       true, NEW.numero_ticket, NEW.soporte_path, 'Apertura por aprobación de ' || NEW.codigo, COALESCE(NEW.approved_by, auth.uid()));
  END IF;
  RETURN NULL;
END $$;

-- factura
DROP TRIGGER IF EXISTS trg_60_pago_asignacion ON hedge.factura;
DROP TRIGGER IF EXISTS trg_02b_anulacion ON hedge.factura;
DROP TRIGGER trg_03_flujo ON hedge.factura;
CREATE TRIGGER trg_03_flujo BEFORE UPDATE ON hedge.factura
  FOR EACH ROW EXECUTE FUNCTION hedge.fn_flujo_aprobacion('status_pago,fecha_pago,trm_pago,monto_cop_pagado,notas');
DROP FUNCTION IF EXISTS hedge.registrar_pago_factura(uuid, date, numeric, numeric, jsonb);
DROP FUNCTION IF EXISTS hedge.fn_factura_pago_asignacion();
DROP FUNCTION IF EXISTS hedge.fn_factura_anulacion();
DROP FUNCTION IF EXISTS hedge.fn_reasignacion_verificar(hedge.novedad, hedge.cobertura);
DROP FUNCTION IF EXISTS hedge.fn_asignacion_comprometida(uuid);

-- novedad
ALTER TABLE hedge.novedad
  DROP CONSTRAINT IF EXISTS novedad_asignacion_origen_fk,
  DROP CONSTRAINT IF EXISTS novedad_destino_chk,
  DROP COLUMN IF EXISTS asignacion_origen_id,
  DROP COLUMN IF EXISTS factura_destino_id,
  DROP COLUMN IF EXISTS contrato_destino_id,
  DROP COLUMN IF EXISTS clasificacion_niif9,
  DROP COLUMN IF EXISTS objetivo_riesgo_nuevo,
  DROP COLUMN IF EXISTS nueva_designacion_desde,
  DROP COLUMN IF EXISTS nueva_designacion_hasta,
  DROP CONSTRAINT novedad_tipo_chk,
  ADD CONSTRAINT novedad_tipo_chk CHECK (tipo IN
    ('rollover','cierre_anticipado','ejercicio','expiracion','margin_call','correccion','otro'));
COMMENT ON COLUMN hedge.novedad.cantidad IS NULL;

-- asignaciones
DROP TABLE IF EXISTS hedge.asignacion_cobertura;
DROP FUNCTION IF EXISTS hedge.fn_asignacion_guardia();

-- factura
DROP INDEX hedge.factura_numero_uq;
CREATE UNIQUE INDEX factura_numero_uq ON hedge.factura (empresa_id, proveedor_id, numero_factura)
  WHERE status <> 'rechazada';
ALTER TABLE hedge.factura
  DROP CONSTRAINT IF EXISTS factura_anulacion_chk,
  DROP COLUMN IF EXISTS anulacion_motivo,
  DROP COLUMN IF EXISTS anulacion_solicitada_por,
  DROP COLUMN IF EXISTS anulacion_solicitada_at,
  DROP COLUMN IF EXISTS anulada_por,
  DROP COLUMN IF EXISTS anulada_at,
  DROP CONSTRAINT factura_status_chk,
  ADD CONSTRAINT factura_status_chk CHECK (status IN ('pendiente','aprobada','rechazada'));

-- cobertura
ALTER TABLE hedge.cobertura
  DROP CONSTRAINT IF EXISTS cobertura_designacion_chk,
  DROP COLUMN IF EXISTS designacion_desde,
  DROP COLUMN IF EXISTS designacion_hasta;

SELECT 'Reversa de 013 aplicada' AS resultado;
