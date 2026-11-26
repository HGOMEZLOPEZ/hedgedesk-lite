-- ============================================================
-- HedgeDesk Lite · Check 00 · Inventario de lo que existe en Supabase
-- SOLO LECTURA. No crea, no modifica, no borra nada.
-- Pegar completo en el SQL Editor y correr. Devuelve una sola tabla.
-- Compara lo que hay contra lo que crean las migraciones 001-008.
-- ============================================================
WITH
tablas_esperadas(nombre, migracion) AS (VALUES
  ('empresa','001'), ('profiles','001'),
  ('commodity','002'), ('contraparte','002'),
  ('contrato_compra','003'), ('factura','003'), ('precio_mercado','003'), ('cobertura','003'),
  ('transaccion_derivado','004'), ('novedad','004'), ('valoracion_mtm','004')),
tablas AS (
  SELECT c.relname::text AS nombre, c.relrowsecurity AS rls,
         has_table_privilege(c.oid, 'SELECT') AS legible
  FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
  WHERE n.nspname = 'public' AND c.relkind IN ('r','p')),
conteo AS (
  SELECT t.nombre,
         CASE WHEN t.legible
              THEN (xpath('/row/c/text()', query_to_xml(format('SELECT count(*) AS c FROM public.%I', t.nombre), false, true, '')))[1]::text
              ELSE 'sin permiso' END AS filas
  FROM tablas t),
politicas AS (
  SELECT tablename::text AS nombre, count(*) AS n,
         string_agg(DISTINCT cmd, ',') AS cmds,
         bool_or(qual = 'true' OR with_check = 'true' OR roles::text ~ '(public|anon)') AS abierta
  FROM pg_policies WHERE schemaname = 'public' GROUP BY tablename),
triggers AS (
  SELECT c.relname::text AS nombre, count(*) AS n
  FROM pg_trigger t JOIN pg_class c ON c.oid = t.tgrelid JOIN pg_namespace n ON n.oid = c.relnamespace
  WHERE n.nspname = 'public' AND NOT t.tgisinternal GROUP BY c.relname),
columnas_clave(tabla, columna, esquema) AS (VALUES
  ('commodity','factor_a_usd','nuevo'), ('commodity','unidad_comercial','nuevo'),
  ('cobertura','status','nuevo'), ('cobertura','strike_2','nuevo'),
  ('precio_mercado','status','nuevo'), ('transaccion_derivado','abre_posicion','nuevo'),
  ('valoracion_mtm','mtm_cop','nuevo'),
  ('commodity','unidad_medida','viejo'), ('precio_mercado','tasa_usd_cop','viejo'),
  ('transaccion_derivado','precio_strike','viejo')),
funciones_esperadas(nombre, migracion) AS (VALUES
  ('hoy_bogota','001'), ('my_empresa_id','001'), ('my_rol','001'), ('is_admin','001'),
  ('is_operador_or_admin','001'), ('handle_new_user','001'), ('fn_profiles_guard','001'),
  ('fn_set_empresa_id','002'),
  ('fn_contrato_validar','003'), ('fn_factura_validar','003'), ('fn_precio_validar','003'), ('fn_cobertura_validar','003'),
  ('fn_resultado_intrinseco','004'), ('fn_ledger_inmutable','004'), ('fn_novedad_validar','004'),
  ('fn_captura_insert','005'), ('fn_flujo_aprobacion','005'), ('fn_cobertura_aprobada','005'),
  ('fn_novedad_aprobada','005'), ('fn_valoracion_validar','005')),
funciones AS (
  SELECT p.proname::text AS nombre, bool_or(p.prosecdef) AS definer,
         bool_or(COALESCE(array_to_string(p.proconfig, ','), '') LIKE '%search_path=%') AS con_search_path
  FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname = 'public' GROUP BY p.proname),
filas AS (
  -- 0 · veredicto general
  SELECT 0 AS orden, 'VEREDICTO'::text AS seccion, 'estado del proyecto'::text AS objeto,
         CASE
           WHEN r.n_esp = 0 AND r.n_otras = 0 THEN 'vacío: no hay tablas en public'
           WHEN r.n_esp = 11 AND r.nuevo THEN 'Fase 0 aplicada (11 tablas)'
           WHEN r.viejo THEN 'esquema viejo de mayo (9 tablas)'
           WHEN r.nuevo THEN 'Fase 0 aplicada a medias'
           ELSE 'mixto o desconocido' END AS estado,
         r.n_esp || ' de 11 tablas esperadas · ' || r.n_otras || ' tablas no esperadas' AS detalle
  FROM (SELECT
          (SELECT count(*) FROM tablas WHERE nombre IN (SELECT nombre FROM tablas_esperadas)) AS n_esp,
          (SELECT count(*) FROM tablas WHERE nombre NOT IN (SELECT nombre FROM tablas_esperadas)) AS n_otras,
          EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'commodity' AND column_name = 'factor_a_usd') AS nuevo,
          EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'commodity' AND column_name = 'unidad_medida') AS viejo) r

  UNION ALL
  -- 1 · entorno
  SELECT 1, 'entorno', 'versión de Postgres', current_setting('server_version'),
         CASE WHEN current_setting('server_version_num')::int >= 150000
              THEN 'ok para security_invoker'
              ELSE 'menor a 15: la vista v_posicion_vigente fallará' END

  UNION ALL
  -- 2 · tablas esperadas
  SELECT 2, 'tabla esperada', e.migracion || ' · ' || e.nombre,
         CASE WHEN t.nombre IS NULL THEN 'NO EXISTE' ELSE 'existe' END,
         CASE WHEN t.nombre IS NULL THEN 'se crea en ' || e.migracion ELSE
           'filas ' || c.filas
           || ' · RLS ' || CASE WHEN t.rls THEN 'activo' ELSE 'APAGADO' END
           || ' · políticas ' || COALESCE(p.n, 0) || COALESCE(' (' || p.cmds || ')', '')
           || CASE WHEN p.abierta THEN ' · POLÍTICA ABIERTA' ELSE '' END
           || ' · triggers ' || COALESCE(g.n, 0) END
  FROM tablas_esperadas e
  LEFT JOIN tablas t ON t.nombre = e.nombre
  LEFT JOIN conteo c ON c.nombre = e.nombre
  LEFT JOIN politicas p ON p.nombre = e.nombre
  LEFT JOIN triggers g ON g.nombre = e.nombre

  UNION ALL
  -- 3 · tablas que no son de la Fase 0 (restos de esquemas anteriores u otras)
  SELECT 3, 'tabla NO esperada', t.nombre, 'existe',
         'filas ' || c.filas
         || ' · RLS ' || CASE WHEN t.rls THEN 'activo' ELSE 'APAGADO' END
         || ' · políticas ' || COALESCE(p.n, 0)
         || CASE WHEN p.abierta THEN ' · POLÍTICA ABIERTA' ELSE '' END
  FROM tablas t
  JOIN conteo c ON c.nombre = t.nombre
  LEFT JOIN politicas p ON p.nombre = t.nombre
  WHERE t.nombre NOT IN (SELECT nombre FROM tablas_esperadas)

  UNION ALL
  -- 4 · columnas que distinguen el esquema nuevo del viejo
  SELECT 4, 'columna ' || k.esquema, k.tabla || '.' || k.columna,
         CASE WHEN ic.column_name IS NULL THEN 'no' ELSE 'sí' END,
         CASE k.esquema WHEN 'nuevo' THEN 'marca del esquema Fase 0' ELSE 'marca del esquema viejo de mayo' END
  FROM columnas_clave k
  LEFT JOIN information_schema.columns ic
         ON ic.table_schema = 'public' AND ic.table_name = k.tabla AND ic.column_name = k.columna

  UNION ALL
  -- 5 · funciones esperadas
  SELECT 5, 'función esperada', fe.migracion || ' · ' || fe.nombre,
         CASE WHEN f.nombre IS NULL THEN 'NO EXISTE' ELSE 'existe' END,
         CASE WHEN f.nombre IS NULL THEN 'se crea en ' || fe.migracion
              WHEN f.definer AND NOT f.con_search_path THEN 'SECURITY DEFINER sin search_path'
              WHEN f.definer THEN 'security definer con search_path'
              ELSE 'invoker' END
  FROM funciones_esperadas fe
  LEFT JOIN funciones f ON f.nombre = fe.nombre

  UNION ALL
  -- 6 · funciones en public que no son de la Fase 0
  SELECT 6, 'función NO esperada', f.nombre, 'existe',
         CASE WHEN f.definer THEN 'security definer' ELSE 'invoker' END
  FROM funciones f
  WHERE f.nombre NOT IN (SELECT nombre FROM funciones_esperadas)

  UNION ALL
  -- 7 · vistas
  SELECT 7, 'vista', c.relname::text, 'existe',
         COALESCE(array_to_string(c.reloptions, ','), 'sin security_invoker')
  FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
  WHERE n.nspname = 'public' AND c.relkind IN ('v','m')
  UNION ALL
  SELECT 7, 'vista', 'v_posicion_vigente', 'NO EXISTE', 'se crea en 004'
  WHERE to_regclass('public.v_posicion_vigente') IS NULL

  UNION ALL
  -- 8 · autenticación y perfiles
  SELECT 8, 'auth', 'usuarios en auth.users', count(*)::text,
         'confirmados ' || count(*) FILTER (WHERE email_confirmed_at IS NOT NULL)
         || ' · último acceso ' || COALESCE(to_char(max(last_sign_in_at) AT TIME ZONE 'America/Bogota', 'DD/MM/YYYY HH24:MI'), 'nunca')
  FROM auth.users
  UNION ALL
  SELECT 8, 'auth', 'trigger ' || tg.tgname::text, 'existe', 'sobre auth.users'
  FROM pg_trigger tg
  WHERE tg.tgrelid = 'auth.users'::regclass AND NOT tg.tgisinternal
  UNION ALL
  SELECT 8, 'auth', 'trigger on_auth_user_created', 'NO EXISTE', 'sin él los invitados no obtienen perfil (se crea en 001)'
  WHERE NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid = 'auth.users'::regclass AND tgname = 'on_auth_user_created')
  UNION ALL
  SELECT 8, 'auth', 'perfiles por rol',
         CASE WHEN to_regclass('public.profiles') IS NULL THEN 'tabla profiles no existe'
              ELSE COALESCE((xpath('/row/c/text()', query_to_xml(
                     'SELECT string_agg(rol || '': '' || n, '' · '' ORDER BY rol) AS c
                        FROM (SELECT rol, count(*) AS n FROM public.profiles GROUP BY rol) x',
                     false, true, '')))[1]::text, 'sin perfiles') END,
         CASE WHEN to_regclass('public.profiles') IS NULL THEN ''
              ELSE 'sin empresa asignada: ' || (xpath('/row/c/text()', query_to_xml(
                     'SELECT count(*) AS c FROM public.profiles WHERE empresa_id IS NULL',
                     false, true, '')))[1]::text END

  UNION ALL
  -- 9 · privilegios de anon (debe ser 0) y de authenticated
  SELECT 9, 'grants', 'anon sobre tablas y vistas de public', count(*)::text || ' privilegios',
         CASE WHEN count(*) = 0 THEN 'ok: anon no toca nada'
              ELSE 'RIESGO · ' || string_agg(DISTINCT c.relname::text || ':' || a.privilege_type, ', ') END
  FROM pg_class c
  JOIN pg_namespace n ON n.oid = c.relnamespace
  CROSS JOIN LATERAL aclexplode(c.relacl) a
  WHERE n.nspname = 'public' AND c.relkind IN ('r','p','v','m') AND a.grantee = 'anon'::regrole
  UNION ALL
  SELECT 9, 'grants', 'authenticated sobre tablas y vistas de public',
         count(DISTINCT c.relname)::text || ' objetos',
         COALESCE(string_agg(DISTINCT a.privilege_type, ', '), 'ninguno')
  FROM pg_class c
  JOIN pg_namespace n ON n.oid = c.relnamespace
  CROSS JOIN LATERAL aclexplode(c.relacl) a
  WHERE n.nspname = 'public' AND c.relkind IN ('r','p','v','m') AND a.grantee = 'authenticated'::regrole

  UNION ALL
  -- 10 · storage
  SELECT 10, 'storage', 'bucket soportes',
         CASE WHEN EXISTS (SELECT 1 FROM storage.buckets WHERE id = 'soportes') THEN 'existe' ELSE 'NO EXISTE' END,
         COALESCE((SELECT 'público: ' || b.public::text FROM storage.buckets b WHERE b.id = 'soportes'), 'se crea en 007')
  UNION ALL
  SELECT 10, 'storage', 'otros buckets', count(*)::text, COALESCE(string_agg(b.id, ', '), 'ninguno')
  FROM storage.buckets b WHERE b.id <> 'soportes'

  UNION ALL
  -- 11 · datos cargados
  SELECT 11, 'datos', 'empresas',
         CASE WHEN to_regclass('public.empresa') IS NULL THEN 'tabla empresa no existe'
              ELSE COALESCE((xpath('/row/c/text()', query_to_xml(
                     'SELECT string_agg(nombre || '' · NIT '' || COALESCE(nit, ''sin NIT''), '' | '') AS c FROM public.empresa',
                     false, true, '')))[1]::text, 'ninguna') END,
         ''
)
SELECT seccion, objeto, estado, detalle
FROM filas
ORDER BY orden, seccion, objeto;
