-- ============================================================
-- HedgeDesk Lite · Migración 003 · Operación: contrato_compra, factura,
-- precio_mercado, cobertura. Requiere 002. Reversa: 003_operacion.down.sql
-- Los triggers del flujo de aprobación (status/created_by) se agregan en 005.
-- ============================================================

-- ------------------------------------------------------------
-- contrato_compra · contrato físico de importación (sin aprobación)
-- ------------------------------------------------------------
CREATE TABLE public.contrato_compra (
  id                     uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  empresa_id             uuid NOT NULL REFERENCES public.empresa(id),
  commodity_id           uuid NOT NULL REFERENCES public.commodity(id),
  proveedor_id           uuid NOT NULL REFERENCES public.contraparte(id),
  numero_contrato        text NOT NULL,
  cantidad_total         numeric(18,4) NOT NULL CONSTRAINT contrato_cantidad_chk CHECK (cantidad_total > 0),
  precio_referencia_usd  numeric(18,6) CONSTRAINT contrato_precio_chk CHECK (precio_referencia_usd IS NULL OR precio_referencia_usd > 0),
  fecha_inicio           date NOT NULL,
  fecha_fin              date NOT NULL,
  incoterm               text,
  status                 text NOT NULL DEFAULT 'activo'
                         CONSTRAINT contrato_status_chk CHECK (status IN ('activo','cerrado','cancelado')),
  notas                  text,
  created_by             uuid REFERENCES public.profiles(id),
  created_at             timestamptz NOT NULL DEFAULT now(),
  updated_at             timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT contrato_numero_uq UNIQUE (empresa_id, numero_contrato),
  CONSTRAINT contrato_fechas_chk CHECK (fecha_fin >= fecha_inicio)
);
CREATE INDEX contrato_commodity_idx ON public.contrato_compra (commodity_id);
CREATE INDEX contrato_proveedor_idx ON public.contrato_compra (proveedor_id);
COMMENT ON COLUMN public.contrato_compra.cantidad_total IS 'En unidad_comercial del commodity (toneladas métricas).';
COMMENT ON COLUMN public.contrato_compra.precio_referencia_usd IS 'USD por unidad comercial. NULL = precio por fijar.';

CREATE OR REPLACE FUNCTION public.fn_contrato_validar()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  v_tipo text;
BEGIN
  IF TG_OP = 'INSERT' THEN
    IF auth.uid() IS NOT NULL THEN NEW.created_by := auth.uid(); END IF;
    NEW.created_at := now();
  ELSE
    NEW.created_by := OLD.created_by;
    NEW.created_at := OLD.created_at;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.commodity c WHERE c.id = NEW.commodity_id AND c.empresa_id = NEW.empresa_id AND c.tipo = 'agricola') THEN
    RAISE EXCEPTION 'commodity_id % no es un commodity agrícola de tu empresa', NEW.commodity_id;
  END IF;
  SELECT tipo INTO v_tipo FROM public.contraparte WHERE id = NEW.proveedor_id AND empresa_id = NEW.empresa_id;
  IF v_tipo IS NULL THEN
    RAISE EXCEPTION 'proveedor_id % no existe en tu empresa', NEW.proveedor_id;
  ELSIF v_tipo <> 'proveedor' THEN
    RAISE EXCEPTION 'La contraparte % es de tipo "%"; un contrato de compra exige tipo proveedor', NEW.proveedor_id, v_tipo;
  END IF;
  RETURN NEW;
END $$;

CREATE TRIGGER trg_01_empresa BEFORE INSERT OR UPDATE ON public.contrato_compra
  FOR EACH ROW EXECUTE FUNCTION public.fn_set_empresa_id();
CREATE TRIGGER trg_02_validar BEFORE INSERT OR UPDATE ON public.contrato_compra
  FOR EACH ROW EXECUTE FUNCTION public.fn_contrato_validar();
CREATE TRIGGER trg_09_updated_at BEFORE UPDATE ON public.contrato_compra
  FOR EACH ROW EXECUTE FUNCTION public.fn_set_updated_at();

-- ------------------------------------------------------------
-- factura · factura del proveedor en USD (con aprobación)
-- ------------------------------------------------------------
CREATE TABLE public.factura (
  id                 uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  empresa_id         uuid NOT NULL REFERENCES public.empresa(id),
  proveedor_id       uuid NOT NULL REFERENCES public.contraparte(id),
  contrato_id        uuid REFERENCES public.contrato_compra(id),
  commodity_id       uuid NOT NULL REFERENCES public.commodity(id),  -- se deriva del contrato si no viene
  numero_factura     text NOT NULL,
  fecha_emision      date NOT NULL,
  fecha_vencimiento  date NOT NULL,
  cantidad           numeric(18,4) CONSTRAINT factura_cantidad_chk CHECK (cantidad IS NULL OR cantidad > 0),
  monto_usd          numeric(18,2) NOT NULL CONSTRAINT factura_monto_chk CHECK (monto_usd > 0),
  status_pago        text NOT NULL DEFAULT 'pendiente'
                     CONSTRAINT factura_status_pago_chk CHECK (status_pago IN ('pendiente','pagada')),
  fecha_pago         date,
  trm_pago           numeric(12,4),
  monto_cop_pagado   numeric(18,2),
  notas              text,
  -- flujo de aprobación
  status             text NOT NULL DEFAULT 'pendiente'
                     CONSTRAINT factura_status_chk CHECK (status IN ('pendiente','aprobada','rechazada')),
  approved_by        uuid REFERENCES public.profiles(id),
  approved_at        timestamptz,
  motivo_rechazo     text,
  created_by         uuid REFERENCES public.profiles(id),
  created_at         timestamptz NOT NULL DEFAULT now(),
  updated_at         timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT factura_fechas_chk CHECK (fecha_vencimiento >= fecha_emision),
  CONSTRAINT factura_pago_chk CHECK (
    (status_pago = 'pendiente' AND fecha_pago IS NULL AND trm_pago IS NULL AND monto_cop_pagado IS NULL)
    OR (status_pago = 'pagada' AND fecha_pago IS NOT NULL AND trm_pago > 0 AND monto_cop_pagado > 0))
);
-- Varias capturas pendientes o rechazadas del mismo número son legítimas; aprobada solo una.
CREATE UNIQUE INDEX factura_numero_uq ON public.factura (empresa_id, proveedor_id, numero_factura)
  WHERE status <> 'rechazada';
CREATE INDEX factura_contrato_idx ON public.factura (contrato_id);
CREATE INDEX factura_vencimiento_idx ON public.factura (empresa_id, status_pago, fecha_vencimiento);
COMMENT ON COLUMN public.factura.status_pago IS '"vencida" no se almacena: se deriva (pendiente y fecha_vencimiento < hoy_bogota()).';

CREATE OR REPLACE FUNCTION public.fn_factura_validar()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  v_tipo text;
  v_contrato public.contrato_compra%ROWTYPE;
BEGIN
  SELECT tipo INTO v_tipo FROM public.contraparte WHERE id = NEW.proveedor_id AND empresa_id = NEW.empresa_id;
  IF v_tipo IS NULL THEN
    RAISE EXCEPTION 'proveedor_id % no existe en tu empresa', NEW.proveedor_id;
  ELSIF v_tipo <> 'proveedor' THEN
    RAISE EXCEPTION 'La contraparte % es de tipo "%"; una factura exige tipo proveedor', NEW.proveedor_id, v_tipo;
  END IF;
  IF NEW.contrato_id IS NOT NULL THEN
    SELECT * INTO v_contrato FROM public.contrato_compra WHERE id = NEW.contrato_id AND empresa_id = NEW.empresa_id;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'contrato_id % no existe en tu empresa', NEW.contrato_id;
    END IF;
    IF v_contrato.proveedor_id <> NEW.proveedor_id THEN
      RAISE EXCEPTION 'El contrato % es del proveedor %, no del proveedor de la factura', v_contrato.numero_contrato, v_contrato.proveedor_id;
    END IF;
    NEW.commodity_id := v_contrato.commodity_id;
  ELSIF NEW.commodity_id IS NULL THEN
    RAISE EXCEPTION 'La factura necesita contrato_id o commodity_id';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.commodity c WHERE c.id = NEW.commodity_id AND c.empresa_id = NEW.empresa_id AND c.tipo = 'agricola') THEN
    RAISE EXCEPTION 'commodity_id % no es un commodity agrícola de tu empresa', NEW.commodity_id;
  END IF;
  RETURN NEW;
END $$;

CREATE TRIGGER trg_01_empresa BEFORE INSERT OR UPDATE ON public.factura
  FOR EACH ROW EXECUTE FUNCTION public.fn_set_empresa_id();
CREATE TRIGGER trg_02_validar BEFORE INSERT OR UPDATE ON public.factura
  FOR EACH ROW EXECUTE FUNCTION public.fn_factura_validar();
CREATE TRIGGER trg_09_updated_at BEFORE UPDATE ON public.factura
  FOR EACH ROW EXECUTE FUNCTION public.fn_set_updated_at();

-- ------------------------------------------------------------
-- precio_mercado · un precio aprobado por commodity y fecha (con aprobación)
-- La TRM es el precio_spot de la fila del commodity 'USDCOP'.
-- ------------------------------------------------------------
CREATE TABLE public.precio_mercado (
  id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  commodity_id     uuid NOT NULL REFERENCES public.commodity(id),
  fecha            date NOT NULL,
  precio_spot      numeric(18,6) NOT NULL CONSTRAINT precio_spot_chk CHECK (precio_spot > 0),
  precio_futuro    numeric(18,6) CONSTRAINT precio_futuro_chk CHECK (precio_futuro IS NULL OR precio_futuro > 0),
  contrato_futuro  text,
  fuente           text NOT NULL DEFAULT 'manual',
  notas            text,
  status           text NOT NULL DEFAULT 'pendiente'
                   CONSTRAINT precio_status_chk CHECK (status IN ('pendiente','aprobada','rechazada')),
  approved_by      uuid REFERENCES public.profiles(id),
  approved_at      timestamptz,
  motivo_rechazo   text,
  created_by       uuid REFERENCES public.profiles(id),
  created_at       timestamptz NOT NULL DEFAULT now(),
  updated_at       timestamptz NOT NULL DEFAULT now()
);
-- Índice único PARCIAL: no sirve para ON CONFLICT. La UI usa insert/update explícitos.
CREATE UNIQUE INDEX precio_mercado_aprobado_uq ON public.precio_mercado (commodity_id, fecha)
  WHERE status = 'aprobada';
CREATE INDEX precio_mercado_fecha_idx ON public.precio_mercado (commodity_id, fecha DESC);
COMMENT ON COLUMN public.precio_mercado.fecha IS 'Día de vigencia. Para USDCOP es la TRM certificada por la SFC para ese día.';

CREATE OR REPLACE FUNCTION public.fn_precio_validar()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
BEGIN
  IF auth.uid() IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.commodity c WHERE c.id = NEW.commodity_id AND c.empresa_id = public.my_empresa_id()) THEN
    RAISE EXCEPTION 'commodity_id % no existe en tu empresa', NEW.commodity_id;
  END IF;
  IF TG_OP = 'UPDATE' AND NEW.commodity_id <> OLD.commodity_id THEN
    RAISE EXCEPTION 'No se cambia el commodity de un precio; crea otro registro';
  END IF;
  RETURN NEW;
END $$;

CREATE TRIGGER trg_02_validar BEFORE INSERT OR UPDATE ON public.precio_mercado
  FOR EACH ROW EXECUTE FUNCTION public.fn_precio_validar();
CREATE TRIGGER trg_09_updated_at BEFORE UPDATE ON public.precio_mercado
  FOR EACH ROW EXECUTE FUNCTION public.fn_set_updated_at();

-- ------------------------------------------------------------
-- cobertura · designación + términos de la posición inicial (con aprobación)
-- Al aprobarse (005) el trigger inserta la 'apertura' en el ledger.
-- ------------------------------------------------------------
CREATE TABLE public.cobertura (
  id                    uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  empresa_id            uuid NOT NULL REFERENCES public.empresa(id),
  codigo                text,                                   -- COB-AAAA-NNN, lo asigna el trigger
  commodity_id          uuid NOT NULL REFERENCES public.commodity(id),
  contraparte_id        uuid NOT NULL REFERENCES public.contraparte(id),
  contrato_id           uuid REFERENCES public.contrato_compra(id),
  factura_id            uuid REFERENCES public.factura(id),
  partida_cubierta      text,                                   -- obligatoria si no hay contrato ni factura
  tipo_instrumento      text NOT NULL CONSTRAINT cobertura_instrumento_chk
                        CHECK (tipo_instrumento IN ('futuro','forward','swap','opcion_call','opcion_put','collar','fx_forward')),
  posicion              text NOT NULL CONSTRAINT cobertura_posicion_chk CHECK (posicion IN ('Long','Short')),
  cantidad              numeric(18,4) NOT NULL CONSTRAINT cobertura_cantidad_chk CHECK (cantidad > 0),
  strike                numeric(18,6) NOT NULL CONSTRAINT cobertura_strike_chk CHECK (strike > 0),
  strike_2              numeric(18,6),                          -- solo collar: strike del call
  prima_usd             numeric(18,2) NOT NULL DEFAULT 0,       -- pagada > 0, recibida < 0
  ratio_cobertura_pct   numeric(5,2) NOT NULL CONSTRAINT cobertura_ratio_chk CHECK (ratio_cobertura_pct > 0 AND ratio_cobertura_pct <= 100),
  fecha_contratacion    date NOT NULL,
  fecha_inicio          date NOT NULL,
  fecha_vencimiento     date NOT NULL,
  contrato_futuro       text,
  objetivo_riesgo       text NOT NULL CONSTRAINT cobertura_objetivo_chk CHECK (length(btrim(objetivo_riesgo)) >= 50),
  tipo_cobertura_niif9  text NOT NULL DEFAULT 'flujo_efectivo'
                        CONSTRAINT cobertura_tipo_niif9_chk CHECK (tipo_cobertura_niif9 IN ('flujo_efectivo','valor_razonable','no_designada')),
  riesgo_cubierto       text NOT NULL CONSTRAINT cobertura_riesgo_chk CHECK (riesgo_cubierto IN ('precio_commodity','tipo_cambio')),
  status_niif9          text NOT NULL DEFAULT 'designada'
                        CONSTRAINT cobertura_status_niif9_chk CHECK (status_niif9 IN ('designada','discontinuada')),
  estado                text NOT NULL DEFAULT 'vigente'
                        CONSTRAINT cobertura_estado_chk CHECK (estado IN ('vigente','cerrada')),
  numero_ticket         text,
  soporte_path          text,
  notas                 text,
  -- flujo de aprobación
  status                text NOT NULL DEFAULT 'pendiente'
                        CONSTRAINT cobertura_status_chk CHECK (status IN ('pendiente','aprobada','rechazada')),
  approved_by           uuid REFERENCES public.profiles(id),
  approved_at           timestamptz,
  motivo_rechazo        text,
  created_by            uuid REFERENCES public.profiles(id),
  created_at            timestamptz NOT NULL DEFAULT now(),
  updated_at            timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT cobertura_codigo_uq UNIQUE (empresa_id, codigo),
  CONSTRAINT cobertura_partida_chk CHECK (NOT (contrato_id IS NOT NULL AND factura_id IS NOT NULL)),
  CONSTRAINT cobertura_partida_texto_chk CHECK (
    contrato_id IS NOT NULL OR factura_id IS NOT NULL OR length(btrim(COALESCE(partida_cubierta, ''))) >= 10),
  CONSTRAINT cobertura_strike2_chk CHECK (
    (tipo_instrumento = 'collar' AND strike_2 IS NOT NULL AND strike_2 > strike)
    OR (tipo_instrumento <> 'collar' AND strike_2 IS NULL)),
  CONSTRAINT cobertura_prima_chk CHECK (tipo_instrumento IN ('opcion_call','opcion_put','collar') OR prima_usd = 0),
  CONSTRAINT cobertura_fechas_chk CHECK (fecha_inicio <= fecha_vencimiento AND fecha_contratacion <= fecha_vencimiento)
);
CREATE INDEX cobertura_empresa_estado_idx ON public.cobertura (empresa_id, status, estado);
CREATE INDEX cobertura_contrato_idx ON public.cobertura (contrato_id);
CREATE INDEX cobertura_factura_idx ON public.cobertura (factura_id);
CREATE INDEX cobertura_vencimiento_idx ON public.cobertura (empresa_id, fecha_vencimiento);
COMMENT ON COLUMN public.cobertura.cantidad IS 'Cantidad de la partida cubierta en unidad_fisica del commodity (bu, st) o nocional USD. El instrumento cubre cantidad × ratio_cobertura_pct / 100.';
COMMENT ON COLUMN public.cobertura.posicion IS 'Long = comprado. FX: se refiere al USD (importador que compra USD forward = Long). Collar Long = comprador: call comprada (strike_2) + put vendida (strike).';
COMMENT ON COLUMN public.cobertura.objetivo_riesgo IS 'Designación NIIF 9: objetivo y estrategia. Mínimo 50 caracteres.';

CREATE OR REPLACE FUNCTION public.fn_cobertura_validar()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  v_com      public.commodity%ROWTYPE;
  v_cp_tipo  text;
  v_contrato public.contrato_compra%ROWTYPE;
  v_factura  public.factura%ROWTYPE;
  v_anio     text;
  v_n        int;
BEGIN
  -- Cambios internos de los triggers de aprobación (rollover, cierre): no se revalida
  IF TG_OP = 'UPDATE' AND current_setting('hedgedesk.interno', true) = '1' THEN
    RETURN NEW;
  END IF;
  IF TG_OP = 'UPDATE' THEN
    NEW.codigo := OLD.codigo;
    -- Un registro aprobado solo cambia por novedad; aquí no se revalida contenido (005 lo bloquea)
    IF OLD.status <> 'pendiente' THEN
      RETURN NEW;
    END IF;
  END IF;

  SELECT * INTO v_com FROM public.commodity WHERE id = NEW.commodity_id AND empresa_id = NEW.empresa_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'commodity_id % no existe en tu empresa', NEW.commodity_id;
  END IF;
  IF v_com.tipo = 'divisa' THEN
    IF NEW.riesgo_cubierto <> 'tipo_cambio' THEN
      RAISE EXCEPTION 'El commodity % es una divisa: riesgo_cubierto debe ser tipo_cambio', v_com.nombre;
    END IF;
    IF NEW.tipo_instrumento NOT IN ('fx_forward','opcion_call','opcion_put','collar') THEN
      RAISE EXCEPTION 'Para divisa el instrumento debe ser fx_forward, opcion_call, opcion_put o collar (recibido %)', NEW.tipo_instrumento;
    END IF;
  ELSE
    IF NEW.riesgo_cubierto <> 'precio_commodity' THEN
      RAISE EXCEPTION 'El commodity % es agrícola: riesgo_cubierto debe ser precio_commodity', v_com.nombre;
    END IF;
    IF NEW.tipo_instrumento = 'fx_forward' THEN
      RAISE EXCEPTION 'fx_forward solo aplica al commodity de divisa (USDCOP)';
    END IF;
  END IF;

  SELECT tipo INTO v_cp_tipo FROM public.contraparte WHERE id = NEW.contraparte_id AND empresa_id = NEW.empresa_id;
  IF v_cp_tipo IS NULL THEN
    RAISE EXCEPTION 'contraparte_id % no existe en tu empresa', NEW.contraparte_id;
  ELSIF v_cp_tipo NOT IN ('banco','broker','bolsa') THEN
    RAISE EXCEPTION 'La contraparte de una cobertura debe ser banco, broker o bolsa (es "%")', v_cp_tipo;
  END IF;

  IF NEW.contrato_id IS NOT NULL THEN
    SELECT * INTO v_contrato FROM public.contrato_compra WHERE id = NEW.contrato_id AND empresa_id = NEW.empresa_id;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'contrato_id % no existe en tu empresa', NEW.contrato_id;
    END IF;
    IF NEW.riesgo_cubierto = 'precio_commodity' AND v_contrato.commodity_id <> NEW.commodity_id THEN
      RAISE EXCEPTION 'El contrato % es de otro commodity; la cobertura de precio debe ser del mismo', v_contrato.numero_contrato;
    END IF;
  END IF;
  IF NEW.factura_id IS NOT NULL THEN
    SELECT * INTO v_factura FROM public.factura WHERE id = NEW.factura_id AND empresa_id = NEW.empresa_id;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'factura_id % no existe en tu empresa', NEW.factura_id;
    END IF;
    IF NEW.riesgo_cubierto = 'precio_commodity' AND v_factura.commodity_id <> NEW.commodity_id THEN
      RAISE EXCEPTION 'La factura % es de otro commodity; la cobertura de precio debe ser del mismo', v_factura.numero_factura;
    END IF;
  END IF;

  -- Código COB-AAAA-NNN por empresa (solo si no viene, p. ej. seed)
  IF TG_OP = 'INSERT' AND NEW.codigo IS NULL THEN
    PERFORM pg_advisory_xact_lock(hashtext('cobertura_codigo'), hashtext(NEW.empresa_id::text));
    v_anio := to_char(NEW.fecha_contratacion, 'YYYY');
    SELECT COALESCE(MAX((regexp_match(codigo, '^COB-\d{4}-(\d+)$'))[1]::int), 0) + 1
      INTO v_n
      FROM public.cobertura
     WHERE empresa_id = NEW.empresa_id AND codigo LIKE 'COB-' || v_anio || '-%';
    NEW.codigo := 'COB-' || v_anio || '-' || lpad(v_n::text, 3, '0');
  END IF;
  RETURN NEW;
END $$;

CREATE TRIGGER trg_01_empresa BEFORE INSERT OR UPDATE ON public.cobertura
  FOR EACH ROW EXECUTE FUNCTION public.fn_set_empresa_id();
CREATE TRIGGER trg_02_validar BEFORE INSERT OR UPDATE ON public.cobertura
  FOR EACH ROW EXECUTE FUNCTION public.fn_cobertura_validar();
CREATE TRIGGER trg_09_updated_at BEFORE UPDATE ON public.cobertura
  FOR EACH ROW EXECUTE FUNCTION public.fn_set_updated_at();
