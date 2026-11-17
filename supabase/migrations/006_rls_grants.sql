-- ============================================================
-- HedgeDesk Lite · Migración 006 · RLS y GRANTs
-- Requiere 005. Reversa: 006_rls_grants.down.sql
--
-- Toda la seguridad vive aquí. RLS decide filas; GRANT decide si se toca la
-- tabla. anon no tiene GRANT sobre nada. Supabase concede privilegios por
-- defecto a anon/authenticated sobre tablas nuevas: se revocan y se vuelven
-- a dar exactamente según la matriz de docs/fase0-diseno.md §3.
-- ============================================================

-- ------------------------------------------------------------
-- 1. Revocar todo lo heredado por defecto
-- ------------------------------------------------------------
REVOKE ALL ON ALL TABLES    IN SCHEMA public FROM anon, authenticated;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM anon, authenticated;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA public FROM anon, authenticated, public;

-- Tablas que se creen en el futuro tampoco quedan abiertas a anon
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public REVOKE ALL ON TABLES    FROM anon;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public REVOKE ALL ON SEQUENCES FROM anon;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public REVOKE ALL ON FUNCTIONS FROM anon;

-- ------------------------------------------------------------
-- 2. Activar RLS en las 11 tablas
-- ------------------------------------------------------------
ALTER TABLE public.empresa              ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.profiles             ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.commodity            ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.contraparte          ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.contrato_compra      ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.factura              ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.precio_mercado       ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.cobertura            ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.novedad              ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.transaccion_derivado ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.valoracion_mtm       ENABLE ROW LEVEL SECURITY;

-- ------------------------------------------------------------
-- 3. Políticas
-- ------------------------------------------------------------

-- empresa: todos leen la suya; solo admin la edita
CREATE POLICY empresa_select ON public.empresa FOR SELECT TO authenticated
  USING (id = public.my_empresa_id());
CREATE POLICY empresa_update_admin ON public.empresa FOR UPDATE TO authenticated
  USING (id = public.my_empresa_id() AND public.is_admin())
  WITH CHECK (id = public.my_empresa_id() AND public.is_admin());

-- profiles: el propio + los de mi empresa; admin además ve y reclama perfiles sin empresa (recién invitados)
CREATE POLICY profiles_select ON public.profiles FOR SELECT TO authenticated
  USING (id = auth.uid()
         OR empresa_id = public.my_empresa_id()
         OR (public.is_admin() AND empresa_id IS NULL));
CREATE POLICY profiles_update_admin ON public.profiles FOR UPDATE TO authenticated
  USING (public.is_admin() AND id <> auth.uid()
         AND (empresa_id = public.my_empresa_id() OR empresa_id IS NULL))
  WITH CHECK (public.is_admin() AND id <> auth.uid() AND empresa_id = public.my_empresa_id());

-- commodity
CREATE POLICY commodity_select ON public.commodity FOR SELECT TO authenticated
  USING (empresa_id = public.my_empresa_id());
CREATE POLICY commodity_insert ON public.commodity FOR INSERT TO authenticated
  WITH CHECK (empresa_id = public.my_empresa_id() AND public.is_operador_or_admin());
CREATE POLICY commodity_update ON public.commodity FOR UPDATE TO authenticated
  USING (empresa_id = public.my_empresa_id() AND public.is_operador_or_admin())
  WITH CHECK (empresa_id = public.my_empresa_id() AND public.is_operador_or_admin());
CREATE POLICY commodity_delete_admin ON public.commodity FOR DELETE TO authenticated
  USING (empresa_id = public.my_empresa_id() AND public.is_admin());

-- contraparte
CREATE POLICY contraparte_select ON public.contraparte FOR SELECT TO authenticated
  USING (empresa_id = public.my_empresa_id());
CREATE POLICY contraparte_insert ON public.contraparte FOR INSERT TO authenticated
  WITH CHECK (empresa_id = public.my_empresa_id() AND public.is_operador_or_admin());
CREATE POLICY contraparte_update ON public.contraparte FOR UPDATE TO authenticated
  USING (empresa_id = public.my_empresa_id() AND public.is_operador_or_admin())
  WITH CHECK (empresa_id = public.my_empresa_id() AND public.is_operador_or_admin());
CREATE POLICY contraparte_delete_admin ON public.contraparte FOR DELETE TO authenticated
  USING (empresa_id = public.my_empresa_id() AND public.is_admin());

-- contrato_compra
CREATE POLICY contrato_select ON public.contrato_compra FOR SELECT TO authenticated
  USING (empresa_id = public.my_empresa_id());
CREATE POLICY contrato_insert ON public.contrato_compra FOR INSERT TO authenticated
  WITH CHECK (empresa_id = public.my_empresa_id() AND public.is_operador_or_admin());
CREATE POLICY contrato_update ON public.contrato_compra FOR UPDATE TO authenticated
  USING (empresa_id = public.my_empresa_id() AND public.is_operador_or_admin())
  WITH CHECK (empresa_id = public.my_empresa_id() AND public.is_operador_or_admin());
CREATE POLICY contrato_delete_admin ON public.contrato_compra FOR DELETE TO authenticated
  USING (empresa_id = public.my_empresa_id() AND public.is_admin());

-- factura (aprobación: el trigger decide qué columnas; aquí solo alcance y rol)
CREATE POLICY factura_select ON public.factura FOR SELECT TO authenticated
  USING (empresa_id = public.my_empresa_id());
CREATE POLICY factura_insert ON public.factura FOR INSERT TO authenticated
  WITH CHECK (empresa_id = public.my_empresa_id() AND public.is_operador_or_admin());
CREATE POLICY factura_update ON public.factura FOR UPDATE TO authenticated
  USING (empresa_id = public.my_empresa_id() AND public.is_operador_or_admin())
  WITH CHECK (empresa_id = public.my_empresa_id() AND public.is_operador_or_admin());
CREATE POLICY factura_delete_pendiente ON public.factura FOR DELETE TO authenticated
  USING (empresa_id = public.my_empresa_id() AND status = 'pendiente' AND created_by = auth.uid());

-- precio_mercado (alcance vía commodity)
CREATE POLICY precio_select ON public.precio_mercado FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.commodity c WHERE c.id = commodity_id AND c.empresa_id = public.my_empresa_id()));
CREATE POLICY precio_insert ON public.precio_mercado FOR INSERT TO authenticated
  WITH CHECK (public.is_operador_or_admin()
              AND EXISTS (SELECT 1 FROM public.commodity c WHERE c.id = commodity_id AND c.empresa_id = public.my_empresa_id()));
CREATE POLICY precio_update ON public.precio_mercado FOR UPDATE TO authenticated
  USING (public.is_operador_or_admin()
         AND EXISTS (SELECT 1 FROM public.commodity c WHERE c.id = commodity_id AND c.empresa_id = public.my_empresa_id()))
  WITH CHECK (public.is_operador_or_admin()
              AND EXISTS (SELECT 1 FROM public.commodity c WHERE c.id = commodity_id AND c.empresa_id = public.my_empresa_id()));
CREATE POLICY precio_delete_pendiente ON public.precio_mercado FOR DELETE TO authenticated
  USING (status = 'pendiente' AND created_by = auth.uid()
         AND EXISTS (SELECT 1 FROM public.commodity c WHERE c.id = commodity_id AND c.empresa_id = public.my_empresa_id()));

-- cobertura
CREATE POLICY cobertura_select ON public.cobertura FOR SELECT TO authenticated
  USING (empresa_id = public.my_empresa_id());
CREATE POLICY cobertura_insert ON public.cobertura FOR INSERT TO authenticated
  WITH CHECK (empresa_id = public.my_empresa_id() AND public.is_operador_or_admin());
CREATE POLICY cobertura_update ON public.cobertura FOR UPDATE TO authenticated
  USING (empresa_id = public.my_empresa_id() AND public.is_operador_or_admin())
  WITH CHECK (empresa_id = public.my_empresa_id() AND public.is_operador_or_admin());
CREATE POLICY cobertura_delete_pendiente ON public.cobertura FOR DELETE TO authenticated
  USING (empresa_id = public.my_empresa_id() AND status = 'pendiente' AND created_by = auth.uid());

-- novedad
CREATE POLICY novedad_select ON public.novedad FOR SELECT TO authenticated
  USING (empresa_id = public.my_empresa_id());
CREATE POLICY novedad_insert ON public.novedad FOR INSERT TO authenticated
  WITH CHECK (empresa_id = public.my_empresa_id() AND public.is_operador_or_admin());
CREATE POLICY novedad_update ON public.novedad FOR UPDATE TO authenticated
  USING (empresa_id = public.my_empresa_id() AND public.is_operador_or_admin())
  WITH CHECK (empresa_id = public.my_empresa_id() AND public.is_operador_or_admin());
CREATE POLICY novedad_delete_pendiente ON public.novedad FOR DELETE TO authenticated
  USING (empresa_id = public.my_empresa_id() AND status = 'pendiente' AND created_by = auth.uid());

-- transaccion_derivado: solo lectura (alcance vía cobertura). Escriben los triggers SECURITY DEFINER.
CREATE POLICY transaccion_select ON public.transaccion_derivado FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.cobertura c WHERE c.id = cobertura_id AND c.empresa_id = public.my_empresa_id()));

-- valoracion_mtm: lectura + inserción (el trigger valida). Sin UPDATE/DELETE.
CREATE POLICY valoracion_select ON public.valoracion_mtm FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.cobertura c WHERE c.id = cobertura_id AND c.empresa_id = public.my_empresa_id()));
CREATE POLICY valoracion_insert ON public.valoracion_mtm FOR INSERT TO authenticated
  WITH CHECK (public.is_operador_or_admin()
              AND EXISTS (SELECT 1 FROM public.cobertura c WHERE c.id = cobertura_id AND c.empresa_id = public.my_empresa_id()));

-- ------------------------------------------------------------
-- 4. GRANTs a authenticated (exactamente la matriz; nada a anon)
-- ------------------------------------------------------------
GRANT SELECT ON public.empresa, public.profiles, public.commodity, public.contraparte,
                public.contrato_compra, public.factura, public.precio_mercado, public.cobertura,
                public.novedad, public.transaccion_derivado, public.valoracion_mtm,
                public.v_posicion_vigente
  TO authenticated;
GRANT UPDATE ON public.empresa, public.profiles TO authenticated;
GRANT INSERT, UPDATE, DELETE ON public.commodity, public.contraparte, public.contrato_compra,
                                public.factura, public.precio_mercado, public.cobertura, public.novedad
  TO authenticated;
GRANT INSERT ON public.valoracion_mtm TO authenticated;

GRANT EXECUTE ON FUNCTION public.my_empresa_id(), public.my_rol(), public.is_admin(),
                          public.is_operador_or_admin(), public.hoy_bogota(),
                          public.fn_resultado_intrinseco(text, text, numeric, numeric, numeric, numeric, numeric, numeric, text, numeric)
  TO authenticated;
