-- ============================================================
-- HedgeDesk Lite · Migración 006 · RLS y GRANTs del esquema hedge
-- Requiere 005. Reversa: 006_hedge_rls_grants.down.sql
--
-- Toda la seguridad vive aquí. RLS decide filas; GRANT decide si se toca la
-- tabla. anon no tiene nada en hedge (ni USAGE del esquema). Alcance de cada
-- fila: hedge.mi_empresa_id(), que es NULL si el usuario no tiene acceso
-- 'hedge' activo en core.acceso_app (el superadmin de la plataforma es admin).
-- No toca core ni ppto.
-- ============================================================

-- ------------------------------------------------------------
-- 1. Esquema y privilegios por defecto
-- ------------------------------------------------------------
REVOKE ALL ON SCHEMA hedge FROM PUBLIC, anon;
GRANT USAGE ON SCHEMA hedge TO authenticated;

REVOKE ALL ON ALL TABLES    IN SCHEMA hedge FROM PUBLIC, anon, authenticated;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA hedge FROM PUBLIC, anon, authenticated;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA hedge FROM PUBLIC, anon, authenticated;

ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA hedge REVOKE ALL ON TABLES    FROM PUBLIC, anon, authenticated;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA hedge REVOKE ALL ON SEQUENCES FROM PUBLIC, anon, authenticated;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA hedge REVOKE ALL ON FUNCTIONS FROM PUBLIC, anon, authenticated;

-- ------------------------------------------------------------
-- 2. RLS en las 10 tablas
-- ------------------------------------------------------------
ALTER TABLE hedge.config               ENABLE ROW LEVEL SECURITY;
ALTER TABLE hedge.commodity            ENABLE ROW LEVEL SECURITY;
ALTER TABLE hedge.contraparte          ENABLE ROW LEVEL SECURITY;
ALTER TABLE hedge.contrato_compra      ENABLE ROW LEVEL SECURITY;
ALTER TABLE hedge.factura              ENABLE ROW LEVEL SECURITY;
ALTER TABLE hedge.precio_mercado       ENABLE ROW LEVEL SECURITY;
ALTER TABLE hedge.cobertura            ENABLE ROW LEVEL SECURITY;
ALTER TABLE hedge.novedad              ENABLE ROW LEVEL SECURITY;
ALTER TABLE hedge.transaccion_derivado ENABLE ROW LEVEL SECURITY;
ALTER TABLE hedge.valoracion_mtm       ENABLE ROW LEVEL SECURITY;

-- ------------------------------------------------------------
-- 3. Políticas
-- ------------------------------------------------------------

-- config: todos los de HedgeDesk la leen; solo admin la edita
CREATE POLICY config_select ON hedge.config FOR SELECT TO authenticated
  USING (empresa_id = hedge.mi_empresa_id());
CREATE POLICY config_update_admin ON hedge.config FOR UPDATE TO authenticated
  USING (empresa_id = hedge.mi_empresa_id() AND hedge.es_admin())
  WITH CHECK (empresa_id = hedge.mi_empresa_id() AND hedge.es_admin());

-- commodity
CREATE POLICY commodity_select ON hedge.commodity FOR SELECT TO authenticated
  USING (empresa_id = hedge.mi_empresa_id());
CREATE POLICY commodity_insert ON hedge.commodity FOR INSERT TO authenticated
  WITH CHECK (empresa_id = hedge.mi_empresa_id() AND hedge.es_operador_o_admin());
CREATE POLICY commodity_update ON hedge.commodity FOR UPDATE TO authenticated
  USING (empresa_id = hedge.mi_empresa_id() AND hedge.es_operador_o_admin())
  WITH CHECK (empresa_id = hedge.mi_empresa_id() AND hedge.es_operador_o_admin());
CREATE POLICY commodity_delete_admin ON hedge.commodity FOR DELETE TO authenticated
  USING (empresa_id = hedge.mi_empresa_id() AND hedge.es_admin());

-- contraparte
CREATE POLICY contraparte_select ON hedge.contraparte FOR SELECT TO authenticated
  USING (empresa_id = hedge.mi_empresa_id());
CREATE POLICY contraparte_insert ON hedge.contraparte FOR INSERT TO authenticated
  WITH CHECK (empresa_id = hedge.mi_empresa_id() AND hedge.es_operador_o_admin());
CREATE POLICY contraparte_update ON hedge.contraparte FOR UPDATE TO authenticated
  USING (empresa_id = hedge.mi_empresa_id() AND hedge.es_operador_o_admin())
  WITH CHECK (empresa_id = hedge.mi_empresa_id() AND hedge.es_operador_o_admin());
CREATE POLICY contraparte_delete_admin ON hedge.contraparte FOR DELETE TO authenticated
  USING (empresa_id = hedge.mi_empresa_id() AND hedge.es_admin());

-- contrato_compra
CREATE POLICY contrato_select ON hedge.contrato_compra FOR SELECT TO authenticated
  USING (empresa_id = hedge.mi_empresa_id());
CREATE POLICY contrato_insert ON hedge.contrato_compra FOR INSERT TO authenticated
  WITH CHECK (empresa_id = hedge.mi_empresa_id() AND hedge.es_operador_o_admin());
CREATE POLICY contrato_update ON hedge.contrato_compra FOR UPDATE TO authenticated
  USING (empresa_id = hedge.mi_empresa_id() AND hedge.es_operador_o_admin())
  WITH CHECK (empresa_id = hedge.mi_empresa_id() AND hedge.es_operador_o_admin());
CREATE POLICY contrato_delete_admin ON hedge.contrato_compra FOR DELETE TO authenticated
  USING (empresa_id = hedge.mi_empresa_id() AND hedge.es_admin());

-- factura (aprobación: el trigger decide qué columnas; aquí solo alcance y rol)
CREATE POLICY factura_select ON hedge.factura FOR SELECT TO authenticated
  USING (empresa_id = hedge.mi_empresa_id());
CREATE POLICY factura_insert ON hedge.factura FOR INSERT TO authenticated
  WITH CHECK (empresa_id = hedge.mi_empresa_id() AND hedge.es_operador_o_admin());
CREATE POLICY factura_update ON hedge.factura FOR UPDATE TO authenticated
  USING (empresa_id = hedge.mi_empresa_id() AND hedge.es_operador_o_admin())
  WITH CHECK (empresa_id = hedge.mi_empresa_id() AND hedge.es_operador_o_admin());
CREATE POLICY factura_delete_pendiente ON hedge.factura FOR DELETE TO authenticated
  USING (empresa_id = hedge.mi_empresa_id() AND status = 'pendiente' AND created_by = auth.uid());

-- precio_mercado (alcance vía commodity)
CREATE POLICY precio_select ON hedge.precio_mercado FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM hedge.commodity c WHERE c.id = commodity_id AND c.empresa_id = hedge.mi_empresa_id()));
CREATE POLICY precio_insert ON hedge.precio_mercado FOR INSERT TO authenticated
  WITH CHECK (hedge.es_operador_o_admin()
              AND EXISTS (SELECT 1 FROM hedge.commodity c WHERE c.id = commodity_id AND c.empresa_id = hedge.mi_empresa_id()));
CREATE POLICY precio_update ON hedge.precio_mercado FOR UPDATE TO authenticated
  USING (hedge.es_operador_o_admin()
         AND EXISTS (SELECT 1 FROM hedge.commodity c WHERE c.id = commodity_id AND c.empresa_id = hedge.mi_empresa_id()))
  WITH CHECK (hedge.es_operador_o_admin()
              AND EXISTS (SELECT 1 FROM hedge.commodity c WHERE c.id = commodity_id AND c.empresa_id = hedge.mi_empresa_id()));
CREATE POLICY precio_delete_pendiente ON hedge.precio_mercado FOR DELETE TO authenticated
  USING (status = 'pendiente' AND created_by = auth.uid()
         AND EXISTS (SELECT 1 FROM hedge.commodity c WHERE c.id = commodity_id AND c.empresa_id = hedge.mi_empresa_id()));

-- cobertura
CREATE POLICY cobertura_select ON hedge.cobertura FOR SELECT TO authenticated
  USING (empresa_id = hedge.mi_empresa_id());
CREATE POLICY cobertura_insert ON hedge.cobertura FOR INSERT TO authenticated
  WITH CHECK (empresa_id = hedge.mi_empresa_id() AND hedge.es_operador_o_admin());
CREATE POLICY cobertura_update ON hedge.cobertura FOR UPDATE TO authenticated
  USING (empresa_id = hedge.mi_empresa_id() AND hedge.es_operador_o_admin())
  WITH CHECK (empresa_id = hedge.mi_empresa_id() AND hedge.es_operador_o_admin());
CREATE POLICY cobertura_delete_pendiente ON hedge.cobertura FOR DELETE TO authenticated
  USING (empresa_id = hedge.mi_empresa_id() AND status = 'pendiente' AND created_by = auth.uid());

-- novedad
CREATE POLICY novedad_select ON hedge.novedad FOR SELECT TO authenticated
  USING (empresa_id = hedge.mi_empresa_id());
CREATE POLICY novedad_insert ON hedge.novedad FOR INSERT TO authenticated
  WITH CHECK (empresa_id = hedge.mi_empresa_id() AND hedge.es_operador_o_admin());
CREATE POLICY novedad_update ON hedge.novedad FOR UPDATE TO authenticated
  USING (empresa_id = hedge.mi_empresa_id() AND hedge.es_operador_o_admin())
  WITH CHECK (empresa_id = hedge.mi_empresa_id() AND hedge.es_operador_o_admin());
CREATE POLICY novedad_delete_pendiente ON hedge.novedad FOR DELETE TO authenticated
  USING (empresa_id = hedge.mi_empresa_id() AND status = 'pendiente' AND created_by = auth.uid());

-- transaccion_derivado: solo lectura (alcance vía cobertura). Escriben los triggers SECURITY DEFINER.
CREATE POLICY transaccion_select ON hedge.transaccion_derivado FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM hedge.cobertura c WHERE c.id = cobertura_id AND c.empresa_id = hedge.mi_empresa_id()));

-- valoracion_mtm: lectura + inserción (el trigger valida). Sin UPDATE/DELETE.
CREATE POLICY valoracion_select ON hedge.valoracion_mtm FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM hedge.cobertura c WHERE c.id = cobertura_id AND c.empresa_id = hedge.mi_empresa_id()));
CREATE POLICY valoracion_insert ON hedge.valoracion_mtm FOR INSERT TO authenticated
  WITH CHECK (hedge.es_operador_o_admin()
              AND EXISTS (SELECT 1 FROM hedge.cobertura c WHERE c.id = cobertura_id AND c.empresa_id = hedge.mi_empresa_id()));

-- ------------------------------------------------------------
-- 4. GRANTs a authenticated (exactamente la matriz; nada a anon)
-- ------------------------------------------------------------
GRANT SELECT ON hedge.config, hedge.commodity, hedge.contraparte, hedge.contrato_compra,
                hedge.factura, hedge.precio_mercado, hedge.cobertura, hedge.novedad,
                hedge.transaccion_derivado, hedge.valoracion_mtm, hedge.v_posicion_vigente
  TO authenticated;
GRANT UPDATE ON hedge.config TO authenticated;
GRANT INSERT, UPDATE, DELETE ON hedge.commodity, hedge.contraparte, hedge.contrato_compra,
                                hedge.factura, hedge.precio_mercado, hedge.cobertura, hedge.novedad
  TO authenticated;
GRANT INSERT ON hedge.valoracion_mtm TO authenticated;

GRANT EXECUTE ON FUNCTION hedge.mi_rol(), hedge.mi_empresa_id(), hedge.es_admin(),
                          hedge.es_operador_o_admin(), hedge.hoy_bogota(),
                          hedge.fn_resultado_intrinseco(text, text, numeric, numeric, numeric, numeric, numeric, numeric, text, numeric)
  TO authenticated;
