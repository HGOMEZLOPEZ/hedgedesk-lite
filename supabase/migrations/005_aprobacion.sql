-- ============================================================
-- HedgeDesk Lite · Migración 005 · Flujo de aprobación y efectos en el ledger
-- Requiere 004. Reversa: 005_aprobacion.down.sql
--
-- Patrón: captura → pendiente (forzado) → otro usuario aprueba o rechaza →
-- el trigger AFTER aplica el efecto (apertura, rollover, cierre, ajuste).
-- La bandera de sesión hedgedesk.interno = '1' marca escrituras hechas por
-- estos triggers, para que los guardias de contenido no las bloqueen.
-- Con auth.uid() NULL (SQL Editor / service role) las reglas de rol no aplican:
-- así corre el seed y así Hermann puede intervenir en emergencias.
-- ============================================================

-- ------------------------------------------------------------
-- BEFORE INSERT · todo entra pendiente y con created_by = quien inserta
-- ------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_captura_insert()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
BEGIN
  IF auth.uid() IS NOT NULL THEN
    NEW.status := 'pendiente';
    NEW.created_by := auth.uid();
    NEW.approved_by := NULL;
    NEW.approved_at := NULL;
    NEW.motivo_rechazo := NULL;
  ELSE
    NEW.status := COALESCE(NEW.status, 'pendiente');
    IF NEW.status IN ('aprobada','rechazada','cerrada') THEN
      NEW.approved_at := COALESCE(NEW.approved_at, now());
    END IF;
  END IF;
  NEW.created_at := now();
  RETURN NEW;
END $$;

-- ------------------------------------------------------------
-- BEFORE UPDATE · reglas de transición y de edición
-- TG_ARGV[0] = columnas que sí pueden cambiar después de aprobada (separadas por coma)
-- ------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_flujo_aprobacion()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  v_meta        text[] := ARRAY['status','approved_by','approved_at','motivo_rechazo','updated_at'];
  v_permitidas  text[] := CASE WHEN TG_NARGS > 0 THEN string_to_array(TG_ARGV[0], ',') ELSE ARRAY[]::text[] END;
  v_cambio      boolean;
  v_uid         uuid := auth.uid();
BEGIN
  IF current_setting('hedgedesk.interno', true) = '1' THEN
    RETURN NEW;
  END IF;

  NEW.created_by := OLD.created_by;
  NEW.created_at := OLD.created_at;
  v_cambio := (to_jsonb(NEW) - v_meta) <> (to_jsonb(OLD) - v_meta);

  -- Sin sesión de usuario (SQL Editor / service role): se completa la auditoría y se deja pasar
  IF v_uid IS NULL THEN
    IF NEW.status IS DISTINCT FROM OLD.status AND NEW.status IN ('aprobada','rechazada') THEN
      NEW.approved_at := COALESCE(NEW.approved_at, now());
    END IF;
    RETURN NEW;
  END IF;

  -- ---------- cambio de estado ----------
  IF NEW.status IS DISTINCT FROM OLD.status THEN
    IF NOT public.is_operador_or_admin() THEN
      RAISE EXCEPTION 'Solo un operador o administrador puede cambiar el estado (% %).', TG_TABLE_NAME, OLD.id;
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
      RAISE EXCEPTION 'El registro % de % ya está "%" desde %; su estado no se puede cambiar.', OLD.id, TG_TABLE_NAME, OLD.status, OLD.approved_at;
    END IF;
    IF NEW.status NOT IN ('aprobada','rechazada') THEN
      RAISE EXCEPTION 'Transición no permitida en %: pendiente → %. Solo aprobada o rechazada.', TG_TABLE_NAME, NEW.status;
    END IF;
    IF OLD.created_by = v_uid THEN
      RAISE EXCEPTION 'No puedes aprobar ni rechazar un registro que tú mismo creaste (% %). Pide a otro operador o administrador.', TG_TABLE_NAME, OLD.id;
    END IF;
    IF v_cambio THEN
      RAISE EXCEPTION 'No se cambia el contenido y el estado en la misma operación (% %). Primero edita, luego aprueba.', TG_TABLE_NAME, OLD.id;
    END IF;
    IF NEW.status = 'rechazada' AND COALESCE(btrim(NEW.motivo_rechazo), '') = '' THEN
      RAISE EXCEPTION 'El rechazo exige motivo_rechazo (% %).', TG_TABLE_NAME, OLD.id;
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
  IF NOT public.is_operador_or_admin() THEN
    RAISE EXCEPTION 'Solo un operador o administrador puede editar (% %).', TG_TABLE_NAME, OLD.id;
  END IF;
  IF OLD.status = 'pendiente' THEN
    IF OLD.created_by <> v_uid AND NOT public.is_admin() THEN
      RAISE EXCEPTION 'Solo quien creó el registro o un administrador puede editarlo mientras está pendiente (% %).', TG_TABLE_NAME, OLD.id;
    END IF;
    RETURN NEW;
  END IF;
  IF OLD.status = 'aprobada' THEN
    IF (to_jsonb(NEW) - v_meta - v_permitidas) <> (to_jsonb(OLD) - v_meta - v_permitidas) THEN
      RAISE EXCEPTION 'El registro % de % está aprobado y no se edita. Registra una novedad.', OLD.id, TG_TABLE_NAME;
    END IF;
    RETURN NEW;
  END IF;
  RAISE EXCEPTION 'El registro % de % está "%" y no se edita. Crea uno nuevo.', OLD.id, TG_TABLE_NAME, OLD.status;
END $$;

-- ------------------------------------------------------------
-- AFTER · cobertura aprobada ⇒ apertura en el ledger
-- ------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_cobertura_aprobada()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
BEGIN
  IF NEW.status = 'aprobada' AND (TG_OP = 'INSERT' OR OLD.status IS DISTINCT FROM 'aprobada') THEN
    INSERT INTO public.transaccion_derivado
      (cobertura_id, tipo, fecha_valor, posicion, cantidad, strike, strike_2, prima_usd,
       abre_posicion, numero_ticket, soporte_path, notas, created_by)
    VALUES
      (NEW.id, 'apertura', NEW.fecha_contratacion, NEW.posicion, NEW.cantidad, NEW.strike, NEW.strike_2, NEW.prima_usd,
       true, NEW.numero_ticket, NEW.soporte_path, 'Apertura por aprobación de ' || NEW.codigo, COALESCE(NEW.approved_by, auth.uid()));
  END IF;
  RETURN NULL;
END $$;

-- ------------------------------------------------------------
-- AFTER · novedad aprobada ⇒ transacciones + actualización de la cobertura + cerrada
-- ------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_novedad_aprobada()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  v_cob       public.cobertura%ROWTYPE;
  v_com       public.commodity%ROWTYPE;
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
  PERFORM set_config('hedgedesk.interno', '1', true);

  SELECT * INTO v_cob FROM public.cobertura WHERE id = NEW.cobertura_id FOR UPDATE;
  SELECT * INTO v_com FROM public.commodity WHERE id = v_cob.commodity_id;

  IF NEW.tipo <> 'otro' THEN
    IF v_cob.status <> 'aprobada' OR v_cob.estado <> 'vigente' THEN
      RAISE EXCEPTION 'La cobertura % no está vigente (status %, estado %); la novedad no se puede aplicar', v_cob.codigo, v_cob.status, v_cob.estado;
    END IF;
    SELECT * INTO v_leg FROM public.v_posicion_vigente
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
      v_res := public.fn_resultado_intrinseco(v_cob.tipo_instrumento, v_leg.posicion, v_leg.strike, v_leg.strike_2,
                 NEW.precio, v_leg.cantidad_vigente, v_cob.ratio_cobertura_pct, v_com.factor_a_usd, v_com.tipo, NEW.precio);
      INSERT INTO public.transaccion_derivado
        (cobertura_id, novedad_id, tipo, fecha_valor, posicion, cantidad, strike, strike_2, prima_usd,
         precio_liquidacion, resultado_realizado_usd, abre_posicion, cierra_a, notas, created_by)
      VALUES
        (v_cob.id, NEW.id, 'rollover_cierre', NEW.fecha_valor, v_leg.posicion, v_leg.cantidad_vigente, v_leg.strike, v_leg.strike_2, 0,
         NEW.precio, v_res.mtm_usd, false, v_leg.id, NEW.descripcion, v_uid);
      INSERT INTO public.transaccion_derivado
        (cobertura_id, novedad_id, tipo, fecha_valor, posicion, cantidad, strike, strike_2, prima_usd,
         abre_posicion, numero_ticket, soporte_path, notas, created_by)
      VALUES
        (v_cob.id, NEW.id, 'rollover_apertura', NEW.fecha_valor, v_leg.posicion, COALESCE(NEW.cantidad, v_leg.cantidad_vigente),
         NEW.nuevo_strike, NEW.nuevo_strike_2, 0, true, v_leg.numero_ticket, NEW.soporte_path, NEW.descripcion, v_uid);
      UPDATE public.cobertura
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
      v_res := public.fn_resultado_intrinseco(v_cob.tipo_instrumento, v_leg.posicion, v_leg.strike, v_leg.strike_2,
                 NEW.precio, v_cant, v_cob.ratio_cobertura_pct, v_com.factor_a_usd, v_com.tipo, NEW.precio);
      INSERT INTO public.transaccion_derivado
        (cobertura_id, novedad_id, tipo, fecha_valor, posicion, cantidad, strike, strike_2, prima_usd,
         precio_liquidacion, resultado_realizado_usd, abre_posicion, cierra_a, soporte_path, notas, created_by)
      VALUES
        (v_cob.id, NEW.id, v_tipo_tx, NEW.fecha_valor, v_leg.posicion, v_cant, v_leg.strike, v_leg.strike_2, 0,
         NEW.precio, v_res.mtm_usd, false, v_leg.id, NEW.soporte_path, NEW.descripcion, v_uid);
      IF NOT EXISTS (SELECT 1 FROM public.v_posicion_vigente WHERE cobertura_id = v_cob.id) THEN
        UPDATE public.cobertura SET estado = 'cerrada' WHERE id = v_cob.id;
      END IF;

    -- ---------------- margin call: flujo de caja, no cambia la posición ----------------
    WHEN 'margin_call' THEN
      INSERT INTO public.transaccion_derivado
        (cobertura_id, novedad_id, tipo, fecha_valor, posicion, monto_usd, abre_posicion, soporte_path, notas, created_by)
      VALUES
        (v_cob.id, NEW.id, 'margin_call', NEW.fecha_valor, v_leg.posicion, NEW.monto_usd, false, NEW.soporte_path, NEW.descripcion, v_uid);

    -- ---------------- corrección: reversa + reemplazo (nunca se edita el original) ----------------
    WHEN 'correccion' THEN
      IF NEW.campo_corregido = 'fecha_vencimiento' THEN
        UPDATE public.cobertura SET fecha_vencimiento = NEW.valor_nuevo::date WHERE id = v_cob.id;
        INSERT INTO public.transaccion_derivado
          (cobertura_id, novedad_id, tipo, fecha_valor, posicion, abre_posicion, notas, created_by)
        VALUES
          (v_cob.id, NEW.id, 'ajuste', NEW.fecha_valor, v_leg.posicion, false,
           format('Corrección de fecha_vencimiento: %s → %s. %s', NEW.valor_anterior, NEW.valor_nuevo, NEW.descripcion), v_uid);
      ELSE
        SELECT * INTO v_leg FROM public.v_posicion_vigente WHERE id = NEW.transaccion_id AND cobertura_id = v_cob.id;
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
        INSERT INTO public.transaccion_derivado
          (cobertura_id, novedad_id, tipo, fecha_valor, posicion, cantidad, strike, strike_2, prima_usd,
           abre_posicion, compensa_a, notas, created_by)
        VALUES
          (v_cob.id, NEW.id, 'ajuste', NEW.fecha_valor, v_leg.posicion, v_leg.cantidad_vigente, v_leg.strike, v_leg.strike_2, -v_leg.prima_usd,
           false, v_leg.id, format('Reversa por corrección de %s (%s → %s)', NEW.campo_corregido, NEW.valor_anterior, NEW.valor_nuevo), v_uid);
        -- reemplazo con el valor corregido
        INSERT INTO public.transaccion_derivado
          (cobertura_id, novedad_id, tipo, fecha_valor, posicion, cantidad, strike, strike_2, prima_usd,
           abre_posicion, numero_ticket, notas, created_by)
        VALUES
          (v_cob.id, NEW.id, 'ajuste', NEW.fecha_valor, v_leg.posicion,
           v_cant_new,
           CASE WHEN NEW.campo_corregido = 'strike'   THEN NEW.valor_nuevo::numeric ELSE v_leg.strike END,
           CASE WHEN NEW.campo_corregido = 'strike_2' THEN NEW.valor_nuevo::numeric ELSE v_leg.strike_2 END,
           CASE WHEN NEW.campo_corregido = 'prima_usd' THEN NEW.valor_nuevo::numeric ELSE v_leg.prima_usd END,
           true,
           CASE WHEN NEW.campo_corregido = 'numero_ticket' THEN NEW.valor_nuevo ELSE v_leg.numero_ticket END,
           format('Pata corregida: %s = %s. %s', NEW.campo_corregido, NEW.valor_nuevo, NEW.descripcion), v_uid);
        -- encabezado de la cobertura en línea con la pata
        UPDATE public.cobertura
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

  UPDATE public.novedad SET status = 'cerrada' WHERE id = NEW.id;
  PERFORM set_config('hedgedesk.interno', '0', true);
  RETURN NULL;
END $$;

-- ------------------------------------------------------------
-- BEFORE INSERT valoracion_mtm · insumos desde la fuente, verificación del motor
-- ------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_valoracion_validar()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  v_leg  record;
  v_cob  public.cobertura%ROWTYPE;
  v_com  public.commodity%ROWTYPE;
  v_emp  public.empresa%ROWTYPE;
  v_pm   public.precio_mercado%ROWTYPE;
  v_trm  public.precio_mercado%ROWTYPE;
  v_res  record;
  v_ori  numeric;
BEGIN
  SELECT * INTO v_leg FROM public.v_posicion_vigente WHERE id = NEW.transaccion_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'La transacción % no es una pata vigente de una cobertura aprobada de tu empresa', NEW.transaccion_id;
  END IF;
  SELECT * INTO v_cob FROM public.cobertura WHERE id = v_leg.cobertura_id;
  SELECT * INTO v_com FROM public.commodity WHERE id = v_cob.commodity_id;
  SELECT * INTO v_emp FROM public.empresa WHERE id = v_cob.empresa_id;
  IF auth.uid() IS NOT NULL AND v_cob.empresa_id IS DISTINCT FROM public.my_empresa_id() THEN
    RAISE EXCEPTION 'La cobertura % no es de tu empresa', v_cob.codigo;
  END IF;

  SELECT * INTO v_pm FROM public.precio_mercado WHERE id = NEW.precio_mercado_id;
  IF NOT FOUND OR v_pm.commodity_id <> v_cob.commodity_id OR v_pm.status <> 'aprobada' OR v_pm.fecha <> NEW.fecha_valoracion THEN
    RAISE EXCEPTION 'precio_mercado_id debe ser el precio APROBADO de % para el % (cobertura %)', v_com.nombre, NEW.fecha_valoracion, v_cob.codigo;
  END IF;
  SELECT p.* INTO v_trm
    FROM public.precio_mercado p
    JOIN public.commodity c ON c.id = p.commodity_id
   WHERE p.id = NEW.precio_trm_id AND c.empresa_id = v_cob.empresa_id AND c.codigo = 'USDCOP';
  IF NOT FOUND OR v_trm.status <> 'aprobada' OR v_trm.fecha <> NEW.fecha_valoracion THEN
    RAISE EXCEPTION 'precio_trm_id debe ser la TRM (USDCOP) APROBADA del %', NEW.fecha_valoracion;
  END IF;

  -- snapshot desde la fuente (se ignora lo que mande el cliente)
  NEW.cobertura_id        := v_cob.id;
  NEW.tipo_instrumento    := v_cob.tipo_instrumento;
  NEW.posicion            := v_leg.posicion;
  NEW.precio_spot         := v_pm.precio_spot;
  NEW.trm                 := v_trm.precio_spot;
  NEW.strike              := v_leg.strike;
  NEW.strike_2            := v_leg.strike_2;
  NEW.cantidad            := v_leg.cantidad_vigente;
  NEW.ratio_cobertura_pct := v_cob.ratio_cobertura_pct;
  NEW.factor_a_usd        := v_com.factor_a_usd;
  NEW.umbral_min          := v_emp.umbral_niif9_min;
  NEW.umbral_max          := v_emp.umbral_niif9_max;
  NEW.en_rango            := NEW.efectividad_pct BETWEEN v_emp.umbral_niif9_min AND v_emp.umbral_niif9_max;
  NEW.metodo_calculo      := COALESCE(NEW.metodo_calculo, 'intrinseco');
  IF auth.uid() IS NOT NULL THEN
    NEW.created_by := auth.uid();
  END IF;
  NEW.created_at := now();

  -- verificación contra el motor SQL (solo método intrínseco)
  IF NEW.metodo_calculo = 'intrinseco' THEN
    v_res := public.fn_resultado_intrinseco(v_cob.tipo_instrumento, v_leg.posicion, v_leg.strike, v_leg.strike_2,
               v_pm.precio_spot, v_leg.cantidad_vigente, v_cob.ratio_cobertura_pct, v_com.factor_a_usd, v_com.tipo, v_trm.precio_spot);
    IF abs(NEW.delta_cot - v_res.delta_cot) > 0.000001 OR abs(NEW.mtm_usd - v_res.mtm_usd) > 0.011 OR abs(NEW.mtm_cop - v_res.mtm_cop) > 0.011 THEN
      RAISE EXCEPTION 'Valoración de % no cuadra con el motor: recibido mtm_usd=% mtm_cop=% delta=%; esperado mtm_usd=% mtm_cop=% delta=%',
        v_cob.codigo, NEW.mtm_usd, NEW.mtm_cop, NEW.delta_cot, v_res.mtm_usd, v_res.mtm_cop, v_res.delta_cot;
    END IF;
    v_ori := CASE WHEN NEW.en_rango THEN NEW.mtm_usd ELSE round(NEW.mtm_usd * NEW.efectividad_pct / 100, 2) END;
    IF abs(NEW.ori_usd - v_ori) > 0.011 OR abs(NEW.inefectivo_usd - (NEW.mtm_usd - v_ori)) > 0.011 THEN
      RAISE EXCEPTION 'Partición ORI/inefectiva de % no cuadra: recibido ori=% inef=%; esperado ori=% inef=% (efectividad % por ciento, en_rango %)',
        v_cob.codigo, NEW.ori_usd, NEW.inefectivo_usd, v_ori, NEW.mtm_usd - v_ori, NEW.efectividad_pct, NEW.en_rango;
    END IF;
  END IF;
  RETURN NEW;
END $$;

-- ------------------------------------------------------------
-- Triggers
-- ------------------------------------------------------------
-- factura: tras aprobada solo cambian los campos de pago
CREATE TRIGGER trg_00_captura BEFORE INSERT ON public.factura
  FOR EACH ROW EXECUTE FUNCTION public.fn_captura_insert();
CREATE TRIGGER trg_03_flujo BEFORE UPDATE ON public.factura
  FOR EACH ROW EXECUTE FUNCTION public.fn_flujo_aprobacion('status_pago,fecha_pago,trm_pago,monto_cop_pagado,notas');

-- precio_mercado: tras aprobada no cambia nada
CREATE TRIGGER trg_00_captura BEFORE INSERT ON public.precio_mercado
  FOR EACH ROW EXECUTE FUNCTION public.fn_captura_insert();
CREATE TRIGGER trg_03_flujo BEFORE UPDATE ON public.precio_mercado
  FOR EACH ROW EXECUTE FUNCTION public.fn_flujo_aprobacion();

-- cobertura: tras aprobada solo cambia status_niif9 (y lo que hagan los triggers internos)
CREATE TRIGGER trg_00_captura BEFORE INSERT ON public.cobertura
  FOR EACH ROW EXECUTE FUNCTION public.fn_captura_insert();
CREATE TRIGGER trg_03_flujo BEFORE UPDATE ON public.cobertura
  FOR EACH ROW EXECUTE FUNCTION public.fn_flujo_aprobacion('status_niif9,notas');
CREATE TRIGGER trg_50_aprobada AFTER INSERT OR UPDATE OF status ON public.cobertura
  FOR EACH ROW EXECUTE FUNCTION public.fn_cobertura_aprobada();

-- novedad
CREATE TRIGGER trg_00_captura BEFORE INSERT ON public.novedad
  FOR EACH ROW EXECUTE FUNCTION public.fn_captura_insert();
CREATE TRIGGER trg_03_flujo BEFORE UPDATE ON public.novedad
  FOR EACH ROW EXECUTE FUNCTION public.fn_flujo_aprobacion();
CREATE TRIGGER trg_50_aprobada AFTER UPDATE OF status ON public.novedad
  FOR EACH ROW EXECUTE FUNCTION public.fn_novedad_aprobada();

-- valoracion_mtm
CREATE TRIGGER trg_02_validar BEFORE INSERT ON public.valoracion_mtm
  FOR EACH ROW EXECUTE FUNCTION public.fn_valoracion_validar();
