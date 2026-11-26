-- ============================================================
-- HedgeDesk Lite · Migración 001 · Esquema hedge, configuración y helpers
-- Plataforma compartida: la empresa, el perfil y el rol por app viven en core.
--   core.empresa      → tenant
--   core.perfil       → usuario (lo crea el trigger core_on_auth_user_created)
--   core.acceso_app   → rol en la app 'hedge' (admin, operador, consultor)
--   core.mi_rol('hedge') → rol vigente; el superadmin de la plataforma es 'admin'
-- Reversa: 001_hedge_base.down.sql
-- ============================================================

-- La app ya está registrada en core.app; si no, se detiene aquí.
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM core.app WHERE codigo = 'hedge' AND roles @> ARRAY['admin','operador','consultor']) THEN
    RAISE EXCEPTION 'La app hedge no está registrada en core.app con roles admin, operador, consultor. Regístrala antes de seguir.';
  END IF;
END $$;

CREATE SCHEMA hedge;
COMMENT ON SCHEMA hedge IS 'HedgeDesk Lite: coberturas de commodities y FX. Identidad y roles en core.';
REVOKE ALL ON SCHEMA hedge FROM PUBLIC;

-- ------------------------------------------------------------
-- Utilidades
-- ------------------------------------------------------------
-- Fecha de negocio. CURRENT_DATE es UTC: a las 7 pm de Bogotá ya sería mañana.
CREATE FUNCTION hedge.hoy_bogota()
RETURNS date
LANGUAGE sql STABLE
SET search_path = ''
AS $$ SELECT (now() AT TIME ZONE 'America/Bogota')::date $$;

CREATE FUNCTION hedge.fn_set_updated_at()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  NEW.updated_at := now();
  RETURN NEW;
END $$;

-- ------------------------------------------------------------
-- Helpers de sesión. Envuelven a core para que las políticas de hedge
-- exijan un acceso 'hedge' activo: estar en la plataforma no basta.
-- ------------------------------------------------------------
CREATE FUNCTION hedge.mi_rol()
RETURNS text
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = ''
AS $$ SELECT core.mi_rol('hedge') $$;

CREATE FUNCTION hedge.mi_empresa_id()
RETURNS uuid
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = ''
AS $$ SELECT CASE WHEN core.mi_rol('hedge') IS NOT NULL THEN core.mi_empresa_id() END $$;

CREATE FUNCTION hedge.es_admin()
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = ''
AS $$ SELECT core.tiene_rol('hedge', ARRAY['admin']) $$;

CREATE FUNCTION hedge.es_operador_o_admin()
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = ''
AS $$ SELECT core.tiene_rol('hedge', ARRAY['admin','operador']) $$;

-- true en el SQL Editor o con service_role (sin JWT de usuario). Los triggers
-- relajan las reglas de rol en ese caso: así corre el seed.
CREATE FUNCTION hedge.es_sql_directo()
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = ''
AS $$ SELECT core.es_sql_directo() $$;

-- ------------------------------------------------------------
-- hedge.config · parámetros de HedgeDesk por empresa
-- ------------------------------------------------------------
CREATE TABLE hedge.config (
  empresa_id                uuid PRIMARY KEY REFERENCES core.empresa(id),
  moneda_funcional          char(3) NOT NULL DEFAULT 'COP',
  moneda_exposicion         char(3) NOT NULL DEFAULT 'USD',
  umbral_niif9_min          numeric(5,2) NOT NULL DEFAULT 80,
  umbral_niif9_max          numeric(5,2) NOT NULL DEFAULT 125,
  dias_alerta_alta          int NOT NULL DEFAULT 15,
  dias_alerta_media         int NOT NULL DEFAULT 30,
  dias_alerta_baja          int NOT NULL DEFAULT 60,
  variacion_precio_max_pct  numeric(5,2) NOT NULL DEFAULT 5,
  zona_horaria              text NOT NULL DEFAULT 'America/Bogota',
  updated_by                uuid REFERENCES core.perfil(id),
  created_at                timestamptz NOT NULL DEFAULT now(),
  updated_at                timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT config_umbrales_chk CHECK (umbral_niif9_min > 0 AND umbral_niif9_min < umbral_niif9_max),
  CONSTRAINT config_dias_alerta_chk CHECK (dias_alerta_alta > 0 AND dias_alerta_alta < dias_alerta_media AND dias_alerta_media < dias_alerta_baja),
  CONSTRAINT config_variacion_chk CHECK (variacion_precio_max_pct > 0)
);
COMMENT ON TABLE hedge.config IS 'Parámetros de HedgeDesk por empresa: banda interna de efectividad, días de alerta, tolerancia de variación de precios.';
COMMENT ON COLUMN hedge.config.umbral_niif9_min IS 'Banda interna de alerta de efectividad (NIC 39 usaba 80-125; NIIF 9 no fija rango). Alimenta en_rango en valoracion_mtm.';

CREATE FUNCTION hedge.fn_config_guard()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.empresa_id <> OLD.empresa_id THEN
    RAISE EXCEPTION 'config.empresa_id no se puede cambiar';
  END IF;
  NEW.created_at := OLD.created_at;
  NEW.updated_by := auth.uid();
  RETURN NEW;
END $$;

CREATE TRIGGER trg_02_guard BEFORE UPDATE ON hedge.config
  FOR EACH ROW EXECUTE FUNCTION hedge.fn_config_guard();
CREATE TRIGGER trg_09_updated_at BEFORE UPDATE ON hedge.config
  FOR EACH ROW EXECUTE FUNCTION hedge.fn_set_updated_at();

-- Una fila de configuración por cada empresa activa de la plataforma
INSERT INTO hedge.config (empresa_id)
SELECT e.id FROM core.empresa e WHERE e.activa
ON CONFLICT (empresa_id) DO NOTHING;
