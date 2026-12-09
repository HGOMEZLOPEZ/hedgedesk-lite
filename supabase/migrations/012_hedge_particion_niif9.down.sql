-- ============================================================
-- HedgeDesk Lite · Reversa de la migración 012 · Partición NIIF 9
-- Vuelve a la regla de banda NIC 39 (005) y al texto de alertas de la 010.
-- OJO: quita las columnas regla_particion y tipo_cobertura_niif9. Las valoraciones
-- guardadas con la regla nueva conservan sus cifras, pero dejan de estar marcadas.
-- ============================================================

-- Alertas (versión 010), antes de quitar las columnas que usa la vista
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
         format('Valoración del %s: efectividad %s %% (banda %s–%s %%). Inefectiva USD %s.',
                to_char(v.fecha_valoracion, 'DD/MM/YYYY'), v.efectividad_pct, v.umbral_min, v.umbral_max,
                to_char(v.inefectivo_usd, 'FM999,999,999,990.00')),
         v.fecha_valoracion, (h.d - v.fecha_valoracion)::int,
         'mtm.html?fecha=' || v.fecha_valoracion
  FROM vig c
  CROSS JOIN hoy h
  JOIN LATERAL (
    SELECT x.fecha_valoracion, x.efectividad_pct, x.umbral_min, x.umbral_max, x.inefectivo_usd, x.en_rango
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

-- Validación del guardado (versión 005)
CREATE OR REPLACE FUNCTION hedge.fn_valoracion_validar()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_leg  record;
  v_cob  hedge.cobertura%ROWTYPE;
  v_com  hedge.commodity%ROWTYPE;
  v_cfg  hedge.config%ROWTYPE;
  v_pm   hedge.precio_mercado%ROWTYPE;
  v_trm  hedge.precio_mercado%ROWTYPE;
  v_res  record;
  v_ori  numeric;
BEGIN
  SELECT * INTO v_leg FROM hedge.v_posicion_vigente WHERE id = NEW.transaccion_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'La transacción % no es una pata vigente de una cobertura aprobada', NEW.transaccion_id;
  END IF;
  SELECT * INTO v_cob FROM hedge.cobertura WHERE id = v_leg.cobertura_id;
  IF NOT hedge.es_sql_directo() AND v_cob.empresa_id IS DISTINCT FROM hedge.mi_empresa_id() THEN
    RAISE EXCEPTION 'La cobertura % no es de tu empresa', v_cob.codigo;
  END IF;
  SELECT * INTO v_com FROM hedge.commodity WHERE id = v_cob.commodity_id;
  SELECT * INTO v_cfg FROM hedge.config WHERE empresa_id = v_cob.empresa_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Falta la configuración de HedgeDesk (hedge.config) para la empresa %', v_cob.empresa_id;
  END IF;

  SELECT * INTO v_pm FROM hedge.precio_mercado WHERE id = NEW.precio_mercado_id;
  IF NOT FOUND OR v_pm.commodity_id <> v_cob.commodity_id OR v_pm.status <> 'aprobada' OR v_pm.fecha <> NEW.fecha_valoracion THEN
    RAISE EXCEPTION 'precio_mercado_id debe ser el precio APROBADO de % para el % (cobertura %)', v_com.nombre, NEW.fecha_valoracion, v_cob.codigo;
  END IF;
  SELECT p.* INTO v_trm
    FROM hedge.precio_mercado p
    JOIN hedge.commodity c ON c.id = p.commodity_id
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
  NEW.umbral_min          := v_cfg.umbral_niif9_min;
  NEW.umbral_max          := v_cfg.umbral_niif9_max;
  NEW.en_rango            := NEW.efectividad_pct BETWEEN v_cfg.umbral_niif9_min AND v_cfg.umbral_niif9_max;
  NEW.metodo_calculo      := COALESCE(NEW.metodo_calculo, 'intrinseco');
  IF NOT hedge.es_sql_directo() THEN
    NEW.created_by := auth.uid();
  END IF;
  NEW.created_at := now();

  -- verificación contra el motor SQL (solo método intrínseco)
  IF NEW.metodo_calculo = 'intrinseco' THEN
    v_res := hedge.fn_resultado_intrinseco(v_cob.tipo_instrumento, v_leg.posicion, v_leg.strike, v_leg.strike_2,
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

DROP FUNCTION IF EXISTS hedge.fn_particion_niif9(numeric, numeric, text);

ALTER TABLE hedge.valoracion_mtm
  DROP COLUMN IF EXISTS regla_particion,
  DROP COLUMN IF EXISTS tipo_cobertura_niif9;
COMMENT ON COLUMN hedge.valoracion_mtm.efectividad_pct IS 'Lite: dollar-offset digitado por el operador. Pro: calculado.';
COMMENT ON COLUMN hedge.valoracion_mtm.inefectivo_usd IS NULL;
