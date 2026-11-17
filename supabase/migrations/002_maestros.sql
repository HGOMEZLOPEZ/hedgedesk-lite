-- ============================================================
-- HedgeDesk Lite · Migración 002 · Maestros: commodity, contraparte
-- Requiere 001. Reversa: 002_maestros.down.sql
-- ============================================================

-- empresa_id lo fija el servidor desde el perfil del usuario; es inmutable.
-- Con auth.uid() NULL (SQL Editor / seed) se respeta el valor enviado.
CREATE OR REPLACE FUNCTION public.fn_set_empresa_id()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
BEGIN
  IF TG_OP = 'UPDATE' THEN
    NEW.empresa_id := OLD.empresa_id;
    RETURN NEW;
  END IF;
  IF auth.uid() IS NOT NULL THEN
    NEW.empresa_id := public.my_empresa_id();
    IF NEW.empresa_id IS NULL THEN
      RAISE EXCEPTION 'Tu perfil no tiene empresa asignada o está inactivo. Pide a un administrador que te asigne.';
    END IF;
  ELSIF NEW.empresa_id IS NULL THEN
    RAISE EXCEPTION 'empresa_id es obligatorio en % cuando no hay sesión de usuario', TG_TABLE_NAME;
  END IF;
  RETURN NEW;
END $$;

-- ------------------------------------------------------------
-- commodity · incluye la divisa USD/COP como fila tipo 'divisa'
-- ------------------------------------------------------------
CREATE TABLE public.commodity (
  id                         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  empresa_id                 uuid NOT NULL REFERENCES public.empresa(id),
  codigo                     text NOT NULL,
  nombre                     text NOT NULL,
  tipo                       text NOT NULL CONSTRAINT commodity_tipo_chk CHECK (tipo IN ('agricola','divisa')),
  unidad_fisica              text NOT NULL,   -- unidad de la cantidad cubierta = la del instrumento: bu, st, USD
  unidad_cotizacion          text NOT NULL,   -- cUSD/bu, USD/st, COP/USD
  factor_a_usd               numeric(18,8),   -- USD por unidad física por 1 unidad de cotización (ZC/ZS 0.01, ZM 1). NULL en divisa
  unidad_comercial           text NOT NULL,   -- unidad de contratos y facturas: t (métrica), USD
  factor_comercial_a_fisica  numeric(18,8) NOT NULL DEFAULT 1,  -- unidades físicas por unidad comercial (bu/t, st/t)
  tamano_contrato            numeric(18,4),   -- 5000 bu, 100 st (informativo)
  decimales_cotizacion       int NOT NULL DEFAULT 2,
  bolsa                      text,
  ticker                     text,
  activo                     boolean NOT NULL DEFAULT true,
  created_at                 timestamptz NOT NULL DEFAULT now(),
  updated_at                 timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT commodity_codigo_uq UNIQUE (empresa_id, codigo),
  CONSTRAINT commodity_factor_chk CHECK (
    (tipo = 'divisa' AND factor_a_usd IS NULL) OR (tipo = 'agricola' AND factor_a_usd > 0)),
  CONSTRAINT commodity_factor_comercial_chk CHECK (factor_comercial_a_fisica > 0),
  CONSTRAINT commodity_tamano_chk CHECK (tamano_contrato IS NULL OR tamano_contrato > 0),
  CONSTRAINT commodity_decimales_chk CHECK (decimales_cotizacion BETWEEN 0 AND 6)
);
CREATE UNIQUE INDEX commodity_nombre_uq ON public.commodity (empresa_id, lower(nombre));
COMMENT ON TABLE public.commodity IS 'Catálogo de subyacentes. El motor nunca asume unidades: todo sale de aquí.';
COMMENT ON COLUMN public.commodity.factor_a_usd IS 'Convierte delta en unidad de cotización a USD por unidad física. Centavos/bu → 0.01; USD/st → 1; divisa → NULL (se usa la TRM).';
COMMENT ON COLUMN public.commodity.factor_comercial_a_fisica IS 'Unidades físicas por unidad comercial: maíz 39.3680 bu/t, soya 36.7437 bu/t, torta 1.10231 st/t.';

CREATE TRIGGER trg_01_empresa BEFORE INSERT OR UPDATE ON public.commodity
  FOR EACH ROW EXECUTE FUNCTION public.fn_set_empresa_id();
CREATE TRIGGER trg_09_updated_at BEFORE UPDATE ON public.commodity
  FOR EACH ROW EXECUTE FUNCTION public.fn_set_updated_at();

-- ------------------------------------------------------------
-- contraparte · bancos, brokers, proveedores, bolsas
-- ------------------------------------------------------------
CREATE TABLE public.contraparte (
  id                uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  empresa_id        uuid NOT NULL REFERENCES public.empresa(id),
  nombre            text NOT NULL,
  tipo              text NOT NULL CONSTRAINT contraparte_tipo_chk CHECK (tipo IN ('banco','broker','proveedor','bolsa')),
  pais              text,
  rating_credito    text,
  cupo_credito_usd  numeric(18,2) CONSTRAINT contraparte_cupo_chk CHECK (cupo_credito_usd IS NULL OR cupo_credito_usd >= 0),
  activo            boolean NOT NULL DEFAULT true,
  created_at        timestamptz NOT NULL DEFAULT now(),
  updated_at        timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX contraparte_nombre_uq ON public.contraparte (empresa_id, lower(nombre));

CREATE TRIGGER trg_01_empresa BEFORE INSERT OR UPDATE ON public.contraparte
  FOR EACH ROW EXECUTE FUNCTION public.fn_set_empresa_id();
CREATE TRIGGER trg_09_updated_at BEFORE UPDATE ON public.contraparte
  FOR EACH ROW EXECUTE FUNCTION public.fn_set_updated_at();
