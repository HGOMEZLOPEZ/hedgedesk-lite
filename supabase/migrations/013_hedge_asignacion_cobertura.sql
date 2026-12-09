-- ============================================================
-- HedgeDesk Lite · Migración 013 · Asignación y reasignación de coberturas
-- Diseño aprobado por Hermann el 09/12/2026: docs/parteB-reasignacion-diseno.md
--
-- 1) hedge.asignacion_cobertura: qué cantidad de cada cobertura cubre qué factura
--    o contrato, desde y hasta cuándo, y cuánto se usó en el pago de la factura.
--    Solo la escriben los triggers: al aprobar la cobertura (asignación inicial),
--    al aprobar una novedad 'reasignacion' y al registrar el pago de la factura.
--    cobertura.factura_id / contrato_id no cambian: son la partida de la designación.
-- 2) Novedad 'reasignacion' (parcial o total, desde una asignación o desde la parte
--    sin asignar, hacia una factura, un contrato o a ninguna parte = liberar), con
--    clasificación NIIF 9: 'operativa' o 'redesignacion' (cambia el objetivo).
-- 3) Ventana de designación en la cobertura (designacion_desde / _hasta); el
--    roll-over puede ampliarla (novedad.nueva_designacion_hasta).
-- 4) Factura 'anulada': uno la solicita con motivo, otro la aprueba; exige que la
--    factura no esté pagada y no tenga coberturas asignadas.
-- 5) hedge.registrar_pago_factura: pago + cantidad usada de cada cobertura, atómico.
-- 6) v_alerta: sobrecobertura de contratos desde las asignaciones, sobrecobertura de
--    facturas, cobertura con parte sin asignar y anulaciones por aprobar.
-- 7) Relleno: una asignación por cada cobertura aprobada con factura o contrato.
--
-- Unidad de asignacion_cobertura.cantidad: la del instrumento ya con el ratio
-- (FX: USD; precio: bu o st). El total que puede asignarse es
-- cobertura.cantidad × ratio_cobertura_pct / 100.
-- Requiere 001 a 012. Reversa: 013_hedge_asignacion_cobertura.down.sql
-- ============================================================

-- ------------------------------------------------------------
-- 1 · Columnas nuevas
-- ------------------------------------------------------------
ALTER TABLE hedge.cobertura
  ADD COLUMN designacion_desde date,
  ADD COLUMN designacion_hasta date,
  ADD CONSTRAINT cobertura_designacion_chk CHECK (
    designacion_desde IS NULL OR designacion_hasta IS NULL OR designacion_desde <= designacion_hasta);
COMMENT ON COLUMN hedge.cobertura.designacion_desde IS 'Ventana de la partida designada (p. ej. pagos que vencen en el trimestre). Sirve para sugerir si una reasignación es operativa o una redesignación.';

ALTER TABLE hedge.factura
  ADD COLUMN anulacion_motivo         text,
  ADD COLUMN anulacion_solicitada_por uuid REFERENCES core.perfil(id),
  ADD COLUMN anulacion_solicitada_at  timestamptz,
  ADD COLUMN anulada_por              uuid REFERENCES core.perfil(id),
  ADD COLUMN anulada_at               timestamptz,
  DROP CONSTRAINT factura_status_chk,
  ADD CONSTRAINT factura_status_chk CHECK (status IN ('pendiente','aprobada','rechazada','anulada')),
  ADD CONSTRAINT factura_anulacion_chk CHECK (anulacion_motivo IS NULL OR length(btrim(anulacion_motivo)) >= 10);
DROP INDEX hedge.factura_numero_uq;
CREATE UNIQUE INDEX factura_numero_uq ON hedge.factura (empresa_id, proveedor_id, numero_factura)
  WHERE status NOT IN ('rechazada','anulada');
COMMENT ON COLUMN hedge.factura.anulacion_motivo IS 'Solicitud de anulación (≥ 10 caracteres). Otro operador o administrador la aprueba poniendo status = anulada, o la descarta borrando el motivo.';

ALTER TABLE hedge.novedad
  DROP CONSTRAINT novedad_tipo_chk,
  ADD CONSTRAINT novedad_tipo_chk CHECK (tipo IN
    ('rollover','cierre_anticipado','ejercicio','expiracion','margin_call','correccion','otro','reasignacion')),
  ADD COLUMN asignacion_origen_id    uuid,
  ADD COLUMN factura_destino_id      uuid REFERENCES hedge.factura(id),
  ADD COLUMN contrato_destino_id     uuid REFERENCES hedge.contrato_compra(id),
  ADD COLUMN clasificacion_niif9     text CONSTRAINT novedad_clasificacion_chk CHECK (clasificacion_niif9 IS NULL OR clasificacion_niif9 IN ('operativa','redesignacion')),
  ADD COLUMN objetivo_riesgo_nuevo   text CONSTRAINT novedad_objetivo_nuevo_chk CHECK (objetivo_riesgo_nuevo IS NULL OR length(btrim(objetivo_riesgo_nuevo)) >= 50),
  ADD COLUMN nueva_designacion_desde date,
  ADD COLUMN nueva_designacion_hasta date,
  ADD CONSTRAINT novedad_destino_chk CHECK (NOT (factura_destino_id IS NOT NULL AND contrato_destino_id IS NOT NULL));
COMMENT ON COLUMN hedge.novedad.cantidad IS 'Cierres y roll-over: cantidad del instrumento. Reasignación: cantidad a mover en la unidad del instrumento con el ratio (USD, bu o st); vacía = todo lo disponible de la asignación origen.';

-- ------------------------------------------------------------
-- 2 · Tabla de asignaciones
-- ------------------------------------------------------------
CREATE TABLE hedge.asignacion_cobertura (
  id                 uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  empresa_id         uuid NOT NULL REFERENCES core.empresa(id),
  cobertura_id       uuid NOT NULL REFERENCES hedge.cobertura(id),
  factura_id         uuid REFERENCES hedge.factura(id),
  contrato_id        uuid REFERENCES hedge.contrato_compra(id),
  cantidad           numeric(18,4) NOT NULL CONSTRAINT asignacion_cantidad_chk CHECK (cantidad > 0),
  cantidad_usada     numeric(18,4),
  vigente_desde      date NOT NULL,
  vigente_hasta      date,
  origen             text NOT NULL CONSTRAINT asignacion_origen_chk CHECK (origen IN ('designacion','reasignacion','migracion')),
  novedad_id         uuid REFERENCES hedge.novedad(id),
  novedad_cierre_id  uuid REFERENCES hedge.novedad(id),
  created_by         uuid REFERENCES core.perfil(id),
  created_at         timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT asignacion_partida_chk CHECK ((factura_id IS NULL) <> (contrato_id IS NULL)),
  CONSTRAINT asignacion_usada_chk CHECK (
    cantidad_usada IS NULL OR (factura_id IS NOT NULL AND cantidad_usada >= 0 AND cantidad_usada <= cantidad)),
  CONSTRAINT asignacion_vigencia_chk CHECK (vigente_hasta IS NULL OR vigente_hasta >= vigente_desde)
);
CREATE INDEX asignacion_cobertura_idx ON hedge.asignacion_cobertura (cobertura_id, vigente_desde);
CREATE INDEX asignacion_factura_idx ON hedge.asignacion_cobertura (factura_id) WHERE factura_id IS NOT NULL;
CREATE INDEX asignacion_contrato_idx ON hedge.asignacion_cobertura (contrato_id) WHERE contrato_id IS NOT NULL;
ALTER TABLE hedge.novedad
  ADD CONSTRAINT novedad_asignacion_origen_fk FOREIGN KEY (asignacion_origen_id) REFERENCES hedge.asignacion_cobertura(id);
COMMENT ON TABLE hedge.asignacion_cobertura IS 'Qué parte de cada cobertura cubre qué factura o contrato y desde cuándo. Vigente en la fecha d: vigente_desde <= d < vigente_hasta (o sin hasta). Solo la escriben los triggers.';
COMMENT ON COLUMN hedge.asignacion_cobertura.cantidad IS 'Unidad del instrumento ya con el ratio: USD (dólar), bu o st (precio).';
COMMENT ON COLUMN hedge.asignacion_cobertura.cantidad_usada IS 'Solo facturas: cuánto de esta asignación se usó en el pago (lo fija registrar_pago_factura; por defecto todo). La liquidación de una factura pagada usa esta cantidad.';

-- Guardia: nadie escribe directo (además no hay GRANT de escritura); los triggers
-- marcan hedge.interno = '1'. Tras crearse solo cambian vigente_hasta, cantidad_usada
-- y novedad_cierre_id.
CREATE FUNCTION hedge.fn_asignacion_guardia()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF current_setting('hedge.interno', true) IS DISTINCT FROM '1' AND NOT hedge.es_sql_directo() THEN
    RAISE EXCEPTION 'hedge.asignacion_cobertura solo cambia por una novedad de reasignación aprobada o por el pago de la factura (% no permitido).', TG_OP;
  END IF;
  IF TG_OP = 'DELETE' THEN
    IF NOT hedge.es_sql_directo() THEN
      RAISE EXCEPTION 'Las asignaciones no se borran: se cierran con una reasignación (id %).', OLD.id;
    END IF;
    RETURN OLD;
  END IF;
  IF TG_OP = 'UPDATE' AND NOT hedge.es_sql_directo() THEN
    IF (to_jsonb(NEW) - ARRAY['vigente_hasta','cantidad_usada','novedad_cierre_id'])
       <> (to_jsonb(OLD) - ARRAY['vigente_hasta','cantidad_usada','novedad_cierre_id']) THEN
      RAISE EXCEPTION 'De una asignación solo cambian la fecha de cierre y la cantidad usada (id %).', OLD.id;
    END IF;
  END IF;
  RETURN NEW;
END $$;

CREATE TRIGGER trg_00_guardia BEFORE INSERT OR UPDATE OR DELETE ON hedge.asignacion_cobertura
  FOR EACH ROW EXECUTE FUNCTION hedge.fn_asignacion_guardia();
CREATE TRIGGER trg_90_auditoria AFTER INSERT OR UPDATE OR DELETE ON hedge.asignacion_cobertura
  FOR EACH ROW EXECUTE FUNCTION core.fn_auditar('id');

ALTER TABLE hedge.asignacion_cobertura ENABLE ROW LEVEL SECURITY;
CREATE POLICY asignacion_select ON hedge.asignacion_cobertura FOR SELECT TO authenticated
  USING (empresa_id = hedge.mi_empresa_id());
GRANT SELECT ON hedge.asignacion_cobertura TO authenticated;

-- Cuánto de la cobertura ya está comprometido: lo vigente asignado, más lo que se
-- usó en pagos de asignaciones ya cerradas.
CREATE FUNCTION hedge.fn_asignacion_comprometida(p_cobertura_id uuid)
RETURNS numeric
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE(sum(CASE WHEN a.vigente_hasta IS NULL THEN a.cantidad ELSE COALESCE(a.cantidad_usada, 0) END), 0)
  FROM hedge.asignacion_cobertura a
  WHERE a.cobertura_id = p_cobertura_id
$$;
REVOKE ALL ON FUNCTION hedge.fn_asignacion_comprometida(uuid) FROM PUBLIC;

-- ------------------------------------------------------------
-- 3 · Reglas de la reasignación (las usan la captura y la aprobación)
-- Devuelve la cantidad a mover; si algo no cumple, error con qué y por qué.
-- ------------------------------------------------------------
CREATE FUNCTION hedge.fn_reasignacion_verificar(p_nov hedge.novedad, p_cob hedge.cobertura)
RETURNS numeric
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_base   numeric := p_cob.cantidad * p_cob.ratio_cobertura_pct / 100;
  v_a      hedge.asignacion_cobertura%ROWTYPE;
  v_fo     hedge.factura%ROWTYPE;
  v_f      hedge.factura%ROWTYPE;
  v_k      hedge.contrato_compra%ROWTYPE;
  v_disp   numeric;
  v_mov    numeric;
  v_donde  text;
BEGIN
  IF p_nov.asignacion_origen_id IS NULL AND p_nov.factura_destino_id IS NULL AND p_nov.contrato_destino_id IS NULL THEN
    RAISE EXCEPTION 'Reasignación de %: indica de qué asignación sale, a qué factura o contrato va, o ambas.', p_cob.codigo;
  END IF;
  IF p_nov.clasificacion_niif9 IS NULL THEN
    RAISE EXCEPTION 'Reasignación de %: indica si es operativa (misma partida designada) o redesignación.', p_cob.codigo;
  END IF;
  IF p_nov.clasificacion_niif9 = 'redesignacion' AND length(btrim(COALESCE(p_nov.objetivo_riesgo_nuevo, ''))) < 50 THEN
    RAISE EXCEPTION 'Una redesignación de % exige el nuevo objetivo de gestión de riesgo (mínimo 50 caracteres).', p_cob.codigo;
  END IF;
  IF p_nov.clasificacion_niif9 = 'operativa' AND (p_nov.objetivo_riesgo_nuevo IS NOT NULL OR p_nov.nueva_designacion_desde IS NOT NULL OR p_nov.nueva_designacion_hasta IS NOT NULL) THEN
    RAISE EXCEPTION 'Una reasignación operativa de % no cambia el objetivo ni la ventana de designación; si cambian, es una redesignación.', p_cob.codigo;
  END IF;

  -- ---------- de dónde sale ----------
  IF p_nov.asignacion_origen_id IS NOT NULL THEN
    SELECT * INTO v_a FROM hedge.asignacion_cobertura WHERE id = p_nov.asignacion_origen_id AND cobertura_id = p_cob.id;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'La asignación origen % no es de la cobertura %.', p_nov.asignacion_origen_id, p_cob.codigo;
    END IF;
    IF v_a.vigente_hasta IS NOT NULL THEN
      RAISE EXCEPTION 'La asignación origen de % ya se cerró el % (otra reasignación). Actualiza la página.', p_cob.codigo, to_char(v_a.vigente_hasta, 'DD/MM/YYYY');
    END IF;
    IF p_nov.fecha_valor < v_a.vigente_desde THEN
      RAISE EXCEPTION 'La fecha de la reasignación (%) es anterior al inicio de la asignación origen (%).', to_char(p_nov.fecha_valor, 'DD/MM/YYYY'), to_char(v_a.vigente_desde, 'DD/MM/YYYY');
    END IF;
    v_disp := v_a.cantidad;
    IF v_a.factura_id IS NOT NULL THEN
      SELECT * INTO v_fo FROM hedge.factura WHERE id = v_a.factura_id;
      v_donde := 'la factura ' || v_fo.numero_factura;
      IF v_fo.status_pago = 'pagada' THEN
        v_disp := v_a.cantidad - COALESCE(v_a.cantidad_usada, v_a.cantidad);
        IF p_nov.fecha_valor < v_fo.fecha_pago THEN
          RAISE EXCEPTION 'La factura % se pagó el %: la reasignación de lo que quedó libre debe tener esa fecha o una posterior.', v_fo.numero_factura, to_char(v_fo.fecha_pago, 'DD/MM/YYYY');
        END IF;
        IF v_disp <= 0 THEN
          RAISE EXCEPTION 'Todo lo que % tenía asignado a la factura % se usó en su pago; no queda nada para reasignar.', p_cob.codigo, v_fo.numero_factura;
        END IF;
      END IF;
    ELSE
      SELECT * INTO v_k FROM hedge.contrato_compra WHERE id = v_a.contrato_id;
      v_donde := 'el contrato ' || v_k.numero_contrato;
    END IF;
  ELSE
    v_donde := 'la parte sin asignar';
    v_disp := v_base - hedge.fn_asignacion_comprometida(p_cob.id);
    IF v_disp <= 0 THEN
      RAISE EXCEPTION 'La cobertura % ya está asignada por completo (% de %). Elige de qué asignación sale lo que quieres mover.', p_cob.codigo, v_base - v_disp, v_base;
    END IF;
  END IF;

  v_mov := COALESCE(p_nov.cantidad, v_disp);
  IF v_mov > v_disp THEN
    RAISE EXCEPTION 'Se quieren mover % de %, pero en % solo hay % disponibles.', v_mov, p_cob.codigo, v_donde, v_disp;
  END IF;

  -- ---------- a dónde va ----------
  IF p_nov.factura_destino_id IS NOT NULL THEN
    SELECT * INTO v_f FROM hedge.factura WHERE id = p_nov.factura_destino_id AND empresa_id = p_cob.empresa_id;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'La factura destino % no existe en tu empresa.', p_nov.factura_destino_id;
    END IF;
    IF v_f.status <> 'aprobada' THEN
      RAISE EXCEPTION 'La factura destino % está "%": solo se asignan coberturas a facturas aprobadas.', v_f.numero_factura, v_f.status;
    END IF;
    IF v_f.status_pago = 'pagada' THEN
      RAISE EXCEPTION 'La factura destino % ya está pagada (el %); no se le asignan coberturas.', v_f.numero_factura, to_char(v_f.fecha_pago, 'DD/MM/YYYY');
    END IF;
    IF v_f.anulacion_motivo IS NOT NULL THEN
      RAISE EXCEPTION 'La factura destino % tiene una solicitud de anulación pendiente.', v_f.numero_factura;
    END IF;
    IF p_cob.riesgo_cubierto = 'precio_commodity' AND v_f.commodity_id <> p_cob.commodity_id THEN
      RAISE EXCEPTION 'La factura destino % es de otro commodity: la cobertura de precio % solo cubre su mismo commodity (mismo riesgo).', v_f.numero_factura, p_cob.codigo;
    END IF;
    IF v_a.factura_id = v_f.id THEN
      RAISE EXCEPTION 'La factura destino % es la misma de origen.', v_f.numero_factura;
    END IF;
  ELSIF p_nov.contrato_destino_id IS NOT NULL THEN
    SELECT * INTO v_k FROM hedge.contrato_compra WHERE id = p_nov.contrato_destino_id AND empresa_id = p_cob.empresa_id;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'El contrato destino % no existe en tu empresa.', p_nov.contrato_destino_id;
    END IF;
    IF p_cob.riesgo_cubierto = 'tipo_cambio' THEN
      RAISE EXCEPTION 'La cobertura de dólar % se asigna a facturas, no a contratos.', p_cob.codigo;
    END IF;
    IF v_k.status <> 'activo' THEN
      RAISE EXCEPTION 'El contrato destino % está "%": solo se asignan coberturas a contratos activos.', v_k.numero_contrato, v_k.status;
    END IF;
    IF v_k.commodity_id <> p_cob.commodity_id THEN
      RAISE EXCEPTION 'El contrato destino % es de otro commodity: la cobertura % solo cubre su mismo commodity (mismo riesgo).', v_k.numero_contrato, p_cob.codigo;
    END IF;
    IF v_a.contrato_id = v_k.id THEN
      RAISE EXCEPTION 'El contrato destino % es el mismo de origen.', v_k.numero_contrato;
    END IF;
  END IF;
  RETURN v_mov;
END $$;
REVOKE ALL ON FUNCTION hedge.fn_reasignacion_verificar(hedge.novedad, hedge.cobertura) FROM PUBLIC;

-- ------------------------------------------------------------
-- 4 · Flujo de aprobación: aprobada → anulada (factura)
-- Copia de 005 con una rama nueva; las reglas de la anulación viven en
-- fn_factura_anulacion (trg_02b), que corre antes.
-- ------------------------------------------------------------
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

    -- factura aprobada → anulada: las reglas están en fn_factura_anulacion (trg_02b, 013)
    IF TG_TABLE_NAME = 'factura' AND OLD.status = 'aprobada' AND NEW.status = 'anulada' THEN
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

CREATE FUNCTION hedge.fn_factura_anulacion()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid   uuid := auth.uid();
  v_cobs  text;
BEGIN
  IF current_setting('hedge.interno', true) = '1' OR hedge.es_sql_directo() THEN
    RETURN NEW;
  END IF;

  -- los campos de control los fija la base, no el cliente
  IF NEW.anulacion_motivo IS DISTINCT FROM OLD.anulacion_motivo THEN
    IF NEW.status IS DISTINCT FROM OLD.status THEN
      RAISE EXCEPTION 'Primero se solicita la anulación de la factura % y luego otro usuario la aprueba.', OLD.numero_factura;
    END IF;
    IF NEW.anulacion_motivo IS NOT NULL THEN
      IF OLD.status <> 'aprobada' THEN
        RAISE EXCEPTION 'Solo se anula una factura aprobada; la % está "%" (si está pendiente, recházala o bórrala).', OLD.numero_factura, OLD.status;
      END IF;
      IF OLD.status_pago = 'pagada' THEN
        RAISE EXCEPTION 'La factura % ya está pagada; no se anula.', OLD.numero_factura;
      END IF;
      NEW.anulacion_solicitada_por := v_uid;
      NEW.anulacion_solicitada_at := now();
    ELSE
      NEW.anulacion_solicitada_por := NULL;
      NEW.anulacion_solicitada_at := NULL;
    END IF;
  ELSE
    NEW.anulacion_solicitada_por := OLD.anulacion_solicitada_por;
    NEW.anulacion_solicitada_at := OLD.anulacion_solicitada_at;
  END IF;
  NEW.anulada_por := OLD.anulada_por;
  NEW.anulada_at := OLD.anulada_at;

  IF NEW.status_pago = 'pagada' AND OLD.status_pago = 'pendiente' AND OLD.anulacion_motivo IS NOT NULL THEN
    RAISE EXCEPTION 'La factura % tiene una solicitud de anulación pendiente; apruébala o descártala antes de registrar el pago.', OLD.numero_factura;
  END IF;

  IF NEW.status = 'anulada' AND OLD.status IS DISTINCT FROM 'anulada' THEN
    IF OLD.status <> 'aprobada' OR OLD.anulacion_motivo IS NULL THEN
      RAISE EXCEPTION 'La factura % no tiene una solicitud de anulación; primero regístrala con su motivo.', OLD.numero_factura;
    END IF;
    IF NOT hedge.es_operador_o_admin() THEN
      RAISE EXCEPTION 'Solo un operador o administrador aprueba la anulación de una factura.';
    END IF;
    IF OLD.anulacion_solicitada_por = v_uid THEN
      RAISE EXCEPTION 'No puedes aprobar la anulación que tú mismo solicitaste (factura %). Pide a otro operador o administrador.', OLD.numero_factura;
    END IF;
    IF OLD.status_pago = 'pagada' THEN
      RAISE EXCEPTION 'La factura % ya está pagada; no se anula.', OLD.numero_factura;
    END IF;
    IF (to_jsonb(NEW) - ARRAY['status','updated_at','anulada_por','anulada_at'])
       <> (to_jsonb(OLD) - ARRAY['status','updated_at','anulada_por','anulada_at']) THEN
      RAISE EXCEPTION 'Al anular la factura % no se cambia nada más.', OLD.numero_factura;
    END IF;
    SELECT string_agg(DISTINCT c.codigo, ', ') INTO v_cobs
      FROM hedge.asignacion_cobertura a JOIN hedge.cobertura c ON c.id = a.cobertura_id
     WHERE a.factura_id = OLD.id AND a.vigente_hasta IS NULL;
    IF v_cobs IS NOT NULL THEN
      RAISE EXCEPTION 'La factura % todavía tiene coberturas asignadas (%). Reasígnalas o libéralas con una novedad antes de anularla.', OLD.numero_factura, v_cobs;
    END IF;
    NEW.anulada_por := v_uid;
    NEW.anulada_at := now();
  END IF;
  RETURN NEW;
END $$;

CREATE TRIGGER trg_02b_anulacion BEFORE UPDATE ON hedge.factura
  FOR EACH ROW EXECUTE FUNCTION hedge.fn_factura_anulacion();
DROP TRIGGER trg_03_flujo ON hedge.factura;
CREATE TRIGGER trg_03_flujo BEFORE UPDATE ON hedge.factura
  FOR EACH ROW EXECUTE FUNCTION hedge.fn_flujo_aprobacion('status_pago,fecha_pago,trm_pago,monto_cop_pagado,notas,anulacion_motivo,anulacion_solicitada_por,anulacion_solicitada_at');

-- ------------------------------------------------------------
-- 5 · Pago de la factura: cantidad usada de cada cobertura
-- ------------------------------------------------------------
CREATE FUNCTION hedge.fn_factura_pago_asignacion()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_prev text := current_setting('hedge.interno', true);
  v_nov  text;
BEGIN
  IF OLD.status_pago = 'pendiente' AND NEW.status_pago = 'pagada' THEN
    PERFORM set_config('hedge.interno', '1', true);
    -- por defecto, todo lo asignado se usó en el pago (registrar_pago_factura lo ajusta)
    UPDATE hedge.asignacion_cobertura SET cantidad_usada = cantidad
     WHERE factura_id = NEW.id AND vigente_hasta IS NULL AND cantidad_usada IS NULL;
    PERFORM set_config('hedge.interno', COALESCE(v_prev, '0'), true);
  ELSIF OLD.status_pago = 'pagada' AND NEW.status_pago = 'pendiente' THEN
    SELECT string_agg(DISTINCT n.id::text, ', ') INTO v_nov
      FROM hedge.asignacion_cobertura a JOIN hedge.novedad n ON n.id = a.novedad_cierre_id
     WHERE a.factura_id = NEW.id AND a.cantidad_usada IS NOT NULL;
    IF v_nov IS NOT NULL THEN
      RAISE EXCEPTION 'No se puede deshacer el pago de la factura %: lo que quedó libre de sus coberturas ya se reasignó (novedad %).', NEW.numero_factura, v_nov;
    END IF;
    PERFORM set_config('hedge.interno', '1', true);
    UPDATE hedge.asignacion_cobertura SET cantidad_usada = NULL WHERE factura_id = NEW.id;
    PERFORM set_config('hedge.interno', COALESCE(v_prev, '0'), true);
  END IF;
  RETURN NULL;
END $$;

CREATE TRIGGER trg_60_pago_asignacion AFTER UPDATE OF status_pago ON hedge.factura
  FOR EACH ROW EXECUTE FUNCTION hedge.fn_factura_pago_asignacion();

-- Una sola ruta para registrar el pago con lo usado de cada cobertura.
-- p_usos: [{"asignacion_id": "...", "cantidad_usada": 123.45}, ...]; las que no
-- vengan quedan con todo lo asignado como usado.
CREATE FUNCTION hedge.registrar_pago_factura(
  p_factura_id uuid, p_fecha_pago date, p_trm_pago numeric, p_monto_cop_pagado numeric, p_usos jsonb DEFAULT '[]'::jsonb)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_f   hedge.factura%ROWTYPE;
  v_u   jsonb;
  v_a   hedge.asignacion_cobertura%ROWTYPE;
  v_q   numeric;
BEGIN
  IF NOT hedge.es_operador_o_admin() THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Solo un operador o administrador de HedgeDesk registra pagos.';
  END IF;
  SELECT * INTO v_f FROM hedge.factura WHERE id = p_factura_id AND empresa_id = hedge.mi_empresa_id() FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'La factura % no existe o no es de tu empresa.', p_factura_id;
  END IF;
  IF v_f.status <> 'aprobada' THEN
    RAISE EXCEPTION 'La factura % está "%": solo se paga una factura aprobada.', v_f.numero_factura, v_f.status;
  END IF;
  IF v_f.status_pago = 'pagada' THEN
    RAISE EXCEPTION 'La factura % ya está pagada (el %).', v_f.numero_factura, to_char(v_f.fecha_pago, 'DD/MM/YYYY');
  END IF;

  UPDATE hedge.factura
     SET status_pago = 'pagada', fecha_pago = p_fecha_pago, trm_pago = p_trm_pago, monto_cop_pagado = p_monto_cop_pagado
   WHERE id = p_factura_id;

  FOR v_u IN SELECT * FROM jsonb_array_elements(COALESCE(p_usos, '[]'::jsonb)) LOOP
    SELECT * INTO v_a FROM hedge.asignacion_cobertura
     WHERE id = (v_u->>'asignacion_id')::uuid AND factura_id = p_factura_id AND vigente_hasta IS NULL;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'La asignación % no es una asignación vigente de la factura %.', v_u->>'asignacion_id', v_f.numero_factura;
    END IF;
    v_q := (v_u->>'cantidad_usada')::numeric;
    IF v_q IS NULL OR v_q < 0 OR v_q > v_a.cantidad THEN
      RAISE EXCEPTION 'Cantidad usada % no válida: debe estar entre 0 y lo asignado (%).', v_u->>'cantidad_usada', v_a.cantidad;
    END IF;
    PERFORM set_config('hedge.interno', '1', true);
    UPDATE hedge.asignacion_cobertura SET cantidad_usada = v_q WHERE id = v_a.id;
    PERFORM set_config('hedge.interno', '0', true);
  END LOOP;
END $$;
REVOKE ALL ON FUNCTION hedge.registrar_pago_factura(uuid, date, numeric, numeric, jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION hedge.registrar_pago_factura(uuid, date, numeric, numeric, jsonb) TO authenticated;

-- ------------------------------------------------------------
-- 6 · Cobertura aprobada ⇒ apertura en el ledger + asignación inicial
-- ------------------------------------------------------------
CREATE OR REPLACE FUNCTION hedge.fn_cobertura_aprobada()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_prev text := current_setting('hedge.interno', true);
BEGIN
  IF NEW.status = 'aprobada' AND (TG_OP = 'INSERT' OR OLD.status IS DISTINCT FROM 'aprobada') THEN
    INSERT INTO hedge.transaccion_derivado
      (cobertura_id, tipo, fecha_valor, posicion, cantidad, strike, strike_2, prima_usd,
       abre_posicion, numero_ticket, soporte_path, notas, created_by)
    VALUES
      (NEW.id, 'apertura', NEW.fecha_contratacion, NEW.posicion, NEW.cantidad, NEW.strike, NEW.strike_2, NEW.prima_usd,
       true, NEW.numero_ticket, NEW.soporte_path, 'Apertura por aprobación de ' || NEW.codigo, COALESCE(NEW.approved_by, auth.uid()));
    IF NEW.factura_id IS NOT NULL OR NEW.contrato_id IS NOT NULL THEN
      PERFORM set_config('hedge.interno', '1', true);
      INSERT INTO hedge.asignacion_cobertura
        (empresa_id, cobertura_id, factura_id, contrato_id, cantidad, vigente_desde, origen, created_by)
      VALUES
        (NEW.empresa_id, NEW.id, NEW.factura_id, NEW.contrato_id, NEW.cantidad * NEW.ratio_cobertura_pct / 100,
         NEW.fecha_inicio, 'designacion', COALESCE(NEW.approved_by, auth.uid()));
      PERFORM set_config('hedge.interno', COALESCE(v_prev, '0'), true);
    END IF;
  END IF;
  RETURN NULL;
END $$;

-- ------------------------------------------------------------
-- 7 · Novedades: validación y efecto de 'reasignacion'; el roll-over puede
--     ampliar la ventana de designación. Copias de 004 y 005 con las ramas nuevas.
-- ------------------------------------------------------------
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

  -- campos propios de la reasignación (y la ventana, también del roll-over)
  IF NEW.tipo <> 'reasignacion' AND (NEW.asignacion_origen_id IS NOT NULL OR NEW.factura_destino_id IS NOT NULL
      OR NEW.contrato_destino_id IS NOT NULL OR NEW.clasificacion_niif9 IS NOT NULL
      OR NEW.objetivo_riesgo_nuevo IS NOT NULL OR NEW.nueva_designacion_desde IS NOT NULL) THEN
    RAISE EXCEPTION 'Los campos de asignación y redesignación solo aplican a una novedad de reasignación (esta es "%").', NEW.tipo;
  END IF;
  IF NEW.nueva_designacion_hasta IS NOT NULL AND NEW.tipo NOT IN ('rollover','reasignacion') THEN
    RAISE EXCEPTION 'La nueva ventana de designación solo se registra en un roll-over o una reasignación.';
  END IF;

  CASE NEW.tipo
    WHEN 'rollover' THEN
      IF NEW.nueva_designacion_hasta IS NOT NULL
         AND NEW.nueva_designacion_hasta < COALESCE(v_cob.designacion_desde, v_cob.fecha_inicio) THEN
        RAISE EXCEPTION 'rollover: la nueva ventana de designación (hasta %) termina antes de empezar (%).',
          to_char(NEW.nueva_designacion_hasta, 'DD/MM/YYYY'), to_char(COALESCE(v_cob.designacion_desde, v_cob.fecha_inicio), 'DD/MM/YYYY');
      END IF;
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
    WHEN 'reasignacion' THEN
      IF NEW.nueva_designacion_desde IS NOT NULL AND NEW.nueva_designacion_hasta IS NOT NULL
         AND NEW.nueva_designacion_desde > NEW.nueva_designacion_hasta THEN
        RAISE EXCEPTION 'La nueva ventana de designación empieza (%) después de terminar (%).',
          to_char(NEW.nueva_designacion_desde, 'DD/MM/YYYY'), to_char(NEW.nueva_designacion_hasta, 'DD/MM/YYYY');
      END IF;
      PERFORM hedge.fn_reasignacion_verificar(NEW, v_cob);
      -- el objetivo vigente queda guardado en la novedad (historia de la designación)
      NEW.valor_anterior := CASE WHEN NEW.clasificacion_niif9 = 'redesignacion' THEN v_cob.objetivo_riesgo END;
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
  v_mov       numeric;
  v_asig      hedge.asignacion_cobertura%ROWTYPE;
  v_pagada    boolean;
  v_resto     numeric;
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
             contrato_futuro = COALESCE(NEW.nuevo_contrato_futuro, contrato_futuro),
             designacion_hasta = COALESCE(NEW.nueva_designacion_hasta, designacion_hasta)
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

    -- ---------------- reasignación: cierra la asignación origen, abre destino y resto ----------------
    WHEN 'reasignacion' THEN
      v_mov := hedge.fn_reasignacion_verificar(NEW, v_cob);
      IF NEW.asignacion_origen_id IS NOT NULL THEN
        SELECT * INTO v_asig FROM hedge.asignacion_cobertura WHERE id = NEW.asignacion_origen_id FOR UPDATE;
        v_pagada := v_asig.factura_id IS NOT NULL
                    AND EXISTS (SELECT 1 FROM hedge.factura f WHERE f.id = v_asig.factura_id AND f.status_pago = 'pagada');
        UPDATE hedge.asignacion_cobertura
           SET vigente_hasta = NEW.fecha_valor, novedad_cierre_id = NEW.id
         WHERE id = v_asig.id;
        -- lo que no se mueve sigue en la misma partida (si la factura está pagada, lo usado
        -- queda en la fila cerrada y el resto libre en una fila nueva con usada 0)
        v_resto := v_asig.cantidad
                   - CASE WHEN v_pagada THEN COALESCE(v_asig.cantidad_usada, v_asig.cantidad) ELSE 0 END
                   - v_mov;
        IF v_resto > 0 THEN
          INSERT INTO hedge.asignacion_cobertura
            (empresa_id, cobertura_id, factura_id, contrato_id, cantidad, cantidad_usada, vigente_desde, origen, novedad_id, created_by)
          VALUES
            (v_cob.empresa_id, v_cob.id, v_asig.factura_id, v_asig.contrato_id, v_resto,
             CASE WHEN v_pagada THEN 0 END, NEW.fecha_valor, 'reasignacion', NEW.id, v_uid);
        END IF;
      END IF;
      IF NEW.factura_destino_id IS NOT NULL OR NEW.contrato_destino_id IS NOT NULL THEN
        INSERT INTO hedge.asignacion_cobertura
          (empresa_id, cobertura_id, factura_id, contrato_id, cantidad, vigente_desde, origen, novedad_id, created_by)
        VALUES
          (v_cob.empresa_id, v_cob.id, NEW.factura_destino_id, NEW.contrato_destino_id, v_mov,
           NEW.fecha_valor, 'reasignacion', NEW.id, v_uid);
      END IF;
      IF NEW.clasificacion_niif9 = 'redesignacion' THEN
        UPDATE hedge.cobertura
           SET objetivo_riesgo   = NEW.objetivo_riesgo_nuevo,
               designacion_desde = COALESCE(NEW.nueva_designacion_desde, NEW.fecha_valor),
               designacion_hasta = COALESCE(NEW.nueva_designacion_hasta, designacion_hasta)
         WHERE id = v_cob.id;
      END IF;

    WHEN 'otro' THEN
      NULL;
  END CASE;

  UPDATE hedge.novedad SET status = 'cerrada' WHERE id = NEW.id;
  PERFORM set_config('hedge.interno', '0', true);
  RETURN NULL;
END $$;

-- ------------------------------------------------------------
-- 8 · Alertas
-- ------------------------------------------------------------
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
  -- 6 · Contrato sobrecubierto: toneladas asignadas (vigentes) > 101 % del contrato
  --     (1 % de tolerancia por el redondeo de la conversión t ↔ bu/st)
  SELECT k.empresa_id, 'sobrecobertura', 'media', 'contrato', k.id, k.numero_contrato,
         'Contrato sobrecubierto',
         format('Asignadas %s t de %s t (%s %%). Reasigna el exceso o confírmalo.',
                to_char(x.cub, 'FM999,999,990.00'), to_char(k.cantidad_total, 'FM999,999,990.00'),
                to_char(x.cub * 100 / k.cantidad_total, 'FM990.0')),
         h.d, NULL::int, 'coberturas.html'
  FROM hedge.contrato_compra k
  JOIN hedge.commodity m ON m.id = k.commodity_id
  CROSS JOIN hoy h
  CROSS JOIN LATERAL (
    SELECT sum(a.cantidad / m.factor_comercial_a_fisica) AS cub
    FROM hedge.asignacion_cobertura a
    JOIN vig c ON c.id = a.cobertura_id
    WHERE a.contrato_id = k.id AND a.vigente_hasta IS NULL AND c.commodity_id = k.commodity_id
  ) x
  WHERE k.status = 'activo'
    AND m.factor_comercial_a_fisica IS NOT NULL
    AND x.cub > k.cantidad_total * 1.01

  UNION ALL
  -- 6b · Factura sobrecubierta en dólares: USD asignados vigentes > monto de la factura
  SELECT f.empresa_id, 'sobrecobertura', 'media', 'factura', f.id, f.numero_factura,
         'Factura sobrecubierta',
         format('Coberturas de dólar asignadas por USD %s sobre una factura de USD %s (%s %%). Reasigna el exceso o confírmalo.',
                to_char(x.usd, 'FM999,999,999,990.00'), to_char(f.monto_usd, 'FM999,999,999,990.00'),
                to_char(x.usd * 100 / f.monto_usd, 'FM990.0')),
         h.d, NULL::int, 'facturas.html?factura=' || f.id
  FROM hedge.factura f
  CROSS JOIN hoy h
  CROSS JOIN LATERAL (
    SELECT sum(a.cantidad) AS usd
    FROM hedge.asignacion_cobertura a
    JOIN hedge.cobertura c ON c.id = a.cobertura_id
    WHERE a.factura_id = f.id AND a.vigente_hasta IS NULL AND c.riesgo_cubierto = 'tipo_cambio'
  ) x
  WHERE f.status = 'aprobada' AND f.status_pago = 'pendiente'
    AND x.usd > f.monto_usd

  UNION ALL
  -- 7 · Cobertura vigente sin partida, o con una parte sin asignar (también lo que
  --     quedó libre tras el pago de su factura)
  SELECT c.empresa_id, 'sin_partida', 'info', 'cobertura', c.id, c.codigo,
         CASE WHEN s.n = 0 THEN 'Cobertura sin partida asignada' ELSE 'Cobertura con parte sin asignar' END,
         CASE WHEN s.n = 0 THEN 'Cubre: ' || left(COALESCE(c.partida_cubierta, '—'), 140)
              ELSE format('Sin asignar: %s de %s %s. Asígnala a una factura o contrato con una novedad de reasignación.',
                          to_char(s.libre, 'FM999,999,999,990.00'), to_char(s.base, 'FM999,999,999,990.00'), m.unidad_fisica) END,
         c.fecha_inicio, NULL::int, 'coberturas.html'
  FROM vig c
  JOIN hedge.commodity m ON m.id = c.commodity_id
  CROSS JOIN LATERAL (
    SELECT count(a.id) AS n,
           c.cantidad * c.ratio_cobertura_pct / 100 AS base,
           c.cantidad * c.ratio_cobertura_pct / 100 - COALESCE(sum(CASE
             WHEN a.vigente_hasta IS NULL AND f.status_pago = 'pagada' THEN COALESCE(a.cantidad_usada, a.cantidad)
             WHEN a.vigente_hasta IS NULL THEN a.cantidad
             ELSE COALESCE(a.cantidad_usada, 0) END), 0) AS libre
    FROM hedge.asignacion_cobertura a
    LEFT JOIN hedge.factura f ON f.id = a.factura_id
    WHERE a.cobertura_id = c.id
  ) s
  WHERE s.libre > s.base * 0.005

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
    SELECT f.empresa_id, 'factura', 'Anulaciones de factura por aprobar', count(*), 'facturas.html'
      FROM hedge.factura f WHERE f.status = 'aprobada' AND f.anulacion_motivo IS NOT NULL
       AND COALESCE(f.anulacion_solicitada_por <> auth.uid(), true) GROUP BY f.empresa_id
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

-- ------------------------------------------------------------
-- 9 · Relleno: una asignación por cada cobertura aprobada con factura o contrato
--     (incluidas las cerradas, para la historia). Si la factura ya está pagada,
--     todo lo asignado queda como usado.
-- ------------------------------------------------------------
DO $$
BEGIN
  PERFORM set_config('hedge.interno', '1', true);
  INSERT INTO hedge.asignacion_cobertura
    (empresa_id, cobertura_id, factura_id, contrato_id, cantidad, cantidad_usada, vigente_desde, origen, created_by, created_at)
  SELECT c.empresa_id, c.id, c.factura_id, c.contrato_id,
         c.cantidad * c.ratio_cobertura_pct / 100,
         CASE WHEN f.status_pago = 'pagada' THEN c.cantidad * c.ratio_cobertura_pct / 100 END,
         c.fecha_inicio, 'migracion', COALESCE(c.approved_by, c.created_by), COALESCE(c.approved_at, now())
  FROM hedge.cobertura c
  LEFT JOIN hedge.factura f ON f.id = c.factura_id
  WHERE c.status = 'aprobada'
    AND (c.factura_id IS NOT NULL OR c.contrato_id IS NOT NULL)
    AND NOT EXISTS (SELECT 1 FROM hedge.asignacion_cobertura a WHERE a.cobertura_id = c.id);
  PERFORM set_config('hedge.interno', '0', true);
END $$;

-- Resultado esperado: una fila por cobertura aprobada con factura o contrato
SELECT c.codigo, COALESCE('Factura ' || f.numero_factura, 'Contrato ' || k.numero_contrato) AS partida,
       a.cantidad, a.cantidad_usada, a.vigente_desde, a.origen
FROM hedge.asignacion_cobertura a
JOIN hedge.cobertura c ON c.id = a.cobertura_id
LEFT JOIN hedge.factura f ON f.id = a.factura_id
LEFT JOIN hedge.contrato_compra k ON k.id = a.contrato_id
ORDER BY c.codigo;
