-- ============================================================
-- HedgeDesk Lite · Migración 004 · Ledger inmutable, novedad, motor SQL
-- transaccion_derivado, valoracion_mtm, novedad, v_posicion_vigente,
-- fn_resultado_intrinseco. Requiere 003. Reversa: 004_ledger_y_novedad.down.sql
-- ============================================================

-- ------------------------------------------------------------
-- Motor intrínseco en SQL. Espejo exacto de assets/_mtm.js (Lite).
-- Se usa para: resultado realizado en cierres/rollover (ledger) y para
-- verificar lo que guarda mtm.html en valoracion_mtm.
-- Reglas de redondeo (canónicas; el JS debe hacer lo mismo):
--   agrícola: mtm_usd = round2(delta × factor_a_usd × cantidad × ratio/100); mtm_cop = round2(mtm_usd × trm)
--   divisa:   mtm_cop = round2(delta × cantidad × ratio/100);                mtm_usd = round2(mtm_cop / trm)
-- ------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_resultado_intrinseco(
  p_tipo_instrumento text,
  p_posicion         text,
  p_strike           numeric,
  p_strike_2         numeric,
  p_spot             numeric,
  p_cantidad         numeric,
  p_ratio_pct        numeric,
  p_factor_a_usd     numeric,
  p_tipo_commodity   text,
  p_trm              numeric,
  OUT delta_cot      numeric,
  OUT mtm_usd        numeric,
  OUT mtm_cop        numeric)
LANGUAGE plpgsql IMMUTABLE
AS $$
DECLARE
  v_signo numeric := CASE WHEN p_posicion = 'Long' THEN 1 ELSE -1 END;
  v_qty   numeric := p_cantidad * p_ratio_pct / 100;
BEGIN
  CASE p_tipo_instrumento
    WHEN 'futuro', 'forward', 'swap', 'fx_forward' THEN
      delta_cot := (p_spot - p_strike) * v_signo;
    WHEN 'opcion_call' THEN
      delta_cot := GREATEST(p_spot - p_strike, 0) * v_signo;
    WHEN 'opcion_put' THEN
      delta_cot := GREATEST(p_strike - p_spot, 0) * v_signo;
    WHEN 'collar' THEN
      -- Long = comprador: call comprada en strike_2, put vendida en strike
      delta_cot := (GREATEST(p_spot - p_strike_2, 0) - GREATEST(p_strike - p_spot, 0)) * v_signo;
    ELSE
      RAISE EXCEPTION 'tipo_instrumento desconocido: %', p_tipo_instrumento;
  END CASE;

  IF p_tipo_commodity = 'divisa' THEN
    mtm_cop := round(delta_cot * v_qty, 2);
    mtm_usd := round(mtm_cop / p_trm, 2);
  ELSE
    mtm_usd := round(delta_cot * p_factor_a_usd * v_qty, 2);
    mtm_cop := round(mtm_usd * p_trm, 2);
  END IF;
END $$;

-- ------------------------------------------------------------
-- transaccion_derivado · ledger. Solo lo escriben los triggers de aprobación.
-- ------------------------------------------------------------
CREATE TABLE public.transaccion_derivado (
  id                       uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  cobertura_id             uuid NOT NULL REFERENCES public.cobertura(id),
  novedad_id               uuid,                     -- FK se agrega abajo (novedad se crea después)
  tipo                     text NOT NULL CONSTRAINT transaccion_tipo_chk CHECK (tipo IN
                           ('apertura','rollover_cierre','rollover_apertura','cierre','ejercicio','expiracion','margin_call','ajuste')),
  fecha_valor              date NOT NULL,
  posicion                 text NOT NULL CONSTRAINT transaccion_posicion_chk CHECK (posicion IN ('Long','Short')),
  cantidad                 numeric(18,4),
  strike                   numeric(18,6),
  strike_2                 numeric(18,6),
  prima_usd                numeric(18,2) NOT NULL DEFAULT 0,
  precio_liquidacion       numeric(18,6),
  resultado_realizado_usd  numeric(18,2),
  monto_usd                numeric(18,2),
  abre_posicion            boolean NOT NULL DEFAULT false,
  cierra_a                 uuid REFERENCES public.transaccion_derivado(id),
  compensa_a               uuid REFERENCES public.transaccion_derivado(id),
  numero_ticket            text,
  soporte_path             text,
  notas                    text,
  created_by               uuid REFERENCES public.profiles(id),
  created_at               timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT transaccion_abre_chk CHECK (
    (tipo IN ('apertura','rollover_apertura') AND abre_posicion) OR tipo NOT IN ('apertura','rollover_apertura')),
  CONSTRAINT transaccion_pata_chk CHECK (
    NOT abre_posicion OR (cantidad > 0 AND strike > 0)),
  CONSTRAINT transaccion_cierre_chk CHECK (
    (tipo IN ('rollover_cierre','cierre','ejercicio','expiracion') AND cierra_a IS NOT NULL AND cantidad > 0
       AND precio_liquidacion > 0 AND resultado_realizado_usd IS NOT NULL)
    OR tipo NOT IN ('rollover_cierre','cierre','ejercicio','expiracion')),
  CONSTRAINT transaccion_margin_chk CHECK (
    (tipo = 'margin_call' AND monto_usd IS NOT NULL AND monto_usd <> 0) OR tipo <> 'margin_call')
);
CREATE INDEX transaccion_cobertura_idx ON public.transaccion_derivado (cobertura_id, fecha_valor);
CREATE INDEX transaccion_cierra_idx ON public.transaccion_derivado (cierra_a);
CREATE INDEX transaccion_compensa_idx ON public.transaccion_derivado (compensa_a);
COMMENT ON TABLE public.transaccion_derivado IS 'Ledger append-only. Sin UPDATE ni DELETE para nadie; las correcciones son registros compensatorios (ajuste) creados por una novedad aprobada.';

CREATE OR REPLACE FUNCTION public.fn_ledger_inmutable()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  RAISE EXCEPTION '% es inmutable: no se permite % (id %). Registra una novedad compensatoria.', TG_TABLE_NAME, TG_OP, OLD.id;
END $$;

CREATE TRIGGER trg_00_inmutable BEFORE UPDATE OR DELETE ON public.transaccion_derivado
  FOR EACH ROW EXECUTE FUNCTION public.fn_ledger_inmutable();

-- ------------------------------------------------------------
-- novedad · única vía para mover una cobertura aprobada (con aprobación)
-- ------------------------------------------------------------
CREATE TABLE public.novedad (
  id                        uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  empresa_id                uuid NOT NULL REFERENCES public.empresa(id),
  cobertura_id              uuid NOT NULL REFERENCES public.cobertura(id),
  transaccion_id            uuid REFERENCES public.transaccion_derivado(id),   -- pata afectada (correccion)
  tipo                      text NOT NULL CONSTRAINT novedad_tipo_chk CHECK (tipo IN
                            ('rollover','cierre_anticipado','ejercicio','expiracion','margin_call','correccion','otro')),
  fecha_valor               date NOT NULL,
  precio                    numeric(18,6) CONSTRAINT novedad_precio_chk CHECK (precio IS NULL OR precio > 0),
  cantidad                  numeric(18,4) CONSTRAINT novedad_cantidad_chk CHECK (cantidad IS NULL OR cantidad > 0),
  nuevo_strike              numeric(18,6) CONSTRAINT novedad_nuevo_strike_chk CHECK (nuevo_strike IS NULL OR nuevo_strike > 0),
  nuevo_strike_2            numeric(18,6),
  nueva_fecha_vencimiento   date,
  nuevo_contrato_futuro     text,
  monto_usd                 numeric(18,2),
  campo_corregido           text CONSTRAINT novedad_campo_chk CHECK (campo_corregido IS NULL OR campo_corregido IN
                            ('strike','strike_2','cantidad','prima_usd','numero_ticket','fecha_vencimiento')),
  valor_anterior            text,
  valor_nuevo               text,
  descripcion               text NOT NULL CONSTRAINT novedad_descripcion_chk CHECK (length(btrim(descripcion)) >= 10),
  soporte_path              text,
  status                    text NOT NULL DEFAULT 'pendiente'
                            CONSTRAINT novedad_status_chk CHECK (status IN ('pendiente','aprobada','rechazada','cerrada')),
  approved_by               uuid REFERENCES public.profiles(id),
  approved_at               timestamptz,
  motivo_rechazo            text,
  created_by                uuid REFERENCES public.profiles(id),
  created_at                timestamptz NOT NULL DEFAULT now(),
  updated_at                timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX novedad_empresa_status_idx ON public.novedad (empresa_id, status);
CREATE INDEX novedad_cobertura_idx ON public.novedad (cobertura_id);
COMMENT ON COLUMN public.novedad.status IS 'pendiente → aprobada | rechazada → cerrada. aprobada es transitoria: el trigger aplica el efecto y deja cerrada. rechazada → cerrada = archivar.';

ALTER TABLE public.transaccion_derivado
  ADD CONSTRAINT transaccion_novedad_fk FOREIGN KEY (novedad_id) REFERENCES public.novedad(id);

-- ------------------------------------------------------------
-- valoracion_mtm · una fila por pata vigente y fecha. INSERT sí; UPDATE/DELETE no.
-- El trigger (005) copia los insumos desde las filas fuente y verifica el resultado.
-- ------------------------------------------------------------
CREATE TABLE public.valoracion_mtm (
  id                   uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  transaccion_id       uuid NOT NULL REFERENCES public.transaccion_derivado(id),
  cobertura_id         uuid NOT NULL REFERENCES public.cobertura(id),
  fecha_valoracion     date NOT NULL,
  precio_mercado_id    uuid NOT NULL REFERENCES public.precio_mercado(id),
  precio_trm_id        uuid NOT NULL REFERENCES public.precio_mercado(id),
  -- snapshot de insumos (los fija el trigger)
  tipo_instrumento     text NOT NULL,
  posicion             text NOT NULL,
  precio_spot          numeric(18,6) NOT NULL,
  trm                  numeric(12,4) NOT NULL,
  strike               numeric(18,6) NOT NULL,
  strike_2             numeric(18,6),
  cantidad             numeric(18,4) NOT NULL,
  ratio_cobertura_pct  numeric(5,2) NOT NULL,
  factor_a_usd         numeric(18,8),
  umbral_min           numeric(5,2) NOT NULL,
  umbral_max           numeric(5,2) NOT NULL,
  -- resultados (los calcula _mtm.js; el trigger los verifica contra fn_resultado_intrinseco)
  delta_cot            numeric(18,6) NOT NULL,
  mtm_usd              numeric(18,2) NOT NULL,
  mtm_cop              numeric(18,2) NOT NULL,
  efectividad_pct      numeric(7,2) NOT NULL CONSTRAINT valoracion_efectividad_chk CHECK (efectividad_pct >= 0),
  en_rango             boolean NOT NULL,
  ori_usd              numeric(18,2) NOT NULL,
  inefectivo_usd       numeric(18,2) NOT NULL,
  metodo_calculo       text NOT NULL DEFAULT 'intrinseco',
  version_motor        text,
  created_by           uuid REFERENCES public.profiles(id),
  created_at           timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT valoracion_unica_uq UNIQUE (transaccion_id, fecha_valoracion)
);
CREATE INDEX valoracion_fecha_idx ON public.valoracion_mtm (cobertura_id, fecha_valoracion DESC);
COMMENT ON TABLE public.valoracion_mtm IS 'Valoración diaria inmutable. Si ya existe para la pata y la fecha, el INSERT falla por valoracion_unica_uq: la UI avisa, no sobrescribe.';
COMMENT ON COLUMN public.valoracion_mtm.efectividad_pct IS 'Lite: dollar-offset digitado por el operador. Pro: calculado.';

CREATE TRIGGER trg_00_inmutable BEFORE UPDATE OR DELETE ON public.valoracion_mtm
  FOR EACH ROW EXECUTE FUNCTION public.fn_ledger_inmutable();

-- ------------------------------------------------------------
-- v_posicion_vigente · la pata abierta de cada cobertura aprobada y vigente
-- security_invoker: hereda el RLS del usuario que consulta.
-- ------------------------------------------------------------
CREATE VIEW public.v_posicion_vigente
WITH (security_invoker = true)
AS
SELECT
  t.id,
  t.cobertura_id,
  c.empresa_id,
  c.codigo,
  c.commodity_id,
  c.contraparte_id,
  c.tipo_instrumento,
  c.ratio_cobertura_pct,
  c.fecha_vencimiento,
  c.contrato_futuro,
  c.contrato_id,
  c.factura_id,
  c.status_niif9,
  t.tipo,
  t.fecha_valor,
  t.posicion,
  t.cantidad,
  t.cantidad - COALESCE(z.cerrada, 0) AS cantidad_vigente,
  t.strike,
  t.strike_2,
  t.prima_usd,
  t.numero_ticket,
  t.created_at
FROM public.transaccion_derivado t
JOIN public.cobertura c ON c.id = t.cobertura_id
LEFT JOIN LATERAL (
  SELECT sum(x.cantidad) AS cerrada
  FROM public.transaccion_derivado x
  WHERE x.cierra_a = t.id
) z ON true
WHERE t.abre_posicion
  AND NOT EXISTS (SELECT 1 FROM public.transaccion_derivado r WHERE r.compensa_a = t.id)
  AND c.status = 'aprobada'
  AND c.estado = 'vigente'
  AND t.cantidad - COALESCE(z.cerrada, 0) > 0;

-- ------------------------------------------------------------
-- Validación de novedad por tipo (BEFORE INSERT y edición mientras pendiente)
-- ------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_novedad_validar()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  v_cob public.cobertura%ROWTYPE;
  v_leg record;
BEGIN
  IF TG_OP = 'UPDATE' THEN
    -- Solo se revalida la edición de contenido mientras está pendiente
    IF current_setting('hedgedesk.interno', true) = '1' OR OLD.status <> 'pendiente' OR NEW.status <> 'pendiente' THEN
      RETURN NEW;
    END IF;
  END IF;

  SELECT * INTO v_cob FROM public.cobertura WHERE id = NEW.cobertura_id;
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
        SELECT * INTO v_leg FROM public.v_posicion_vigente WHERE id = NEW.transaccion_id AND cobertura_id = NEW.cobertura_id;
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

CREATE TRIGGER trg_01_empresa BEFORE INSERT OR UPDATE ON public.novedad
  FOR EACH ROW EXECUTE FUNCTION public.fn_set_empresa_id();
CREATE TRIGGER trg_02_validar BEFORE INSERT OR UPDATE ON public.novedad
  FOR EACH ROW EXECUTE FUNCTION public.fn_novedad_validar();
CREATE TRIGGER trg_09_updated_at BEFORE UPDATE ON public.novedad
  FOR EACH ROW EXECUTE FUNCTION public.fn_set_updated_at();
