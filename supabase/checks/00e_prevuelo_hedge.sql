-- ============================================================
-- HedgeDesk Lite · Check 00e · Prevuelo antes de la migración 001
-- SOLO LECTURA. No crea, no modifica, no llama funciones de core.
-- Confirma que el proyecto compartido sigue como lo inspeccionamos el
-- 26/11/2026 y que nada de lo que las migraciones van a crear ya existe
-- (otra herramienta podría haber usado el mismo nombre).
-- Devuelve una sola tabla: verificacion | ok | detalle.
-- Esperado: ok = true en todas las filas.
-- ============================================================
WITH f AS (   -- funciones de core de las que depende hedge
  SELECT p.proname,
         string_agg(p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ')'
                    || ' → ' || pg_get_function_result(p.oid)
                    || CASE WHEN p.prosecdef THEN ' · definer' ELSE ' · invoker' END
                    || CASE WHEN p.proconfig::text LIKE '%search_path%' THEN ' · search_path fijo' ELSE ' · SIN search_path' END,
                    ' | ') AS firma,
         bool_and(p.prosecdef) AS definer
  FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname = 'core'
    AND p.proname IN ('mi_rol','mi_empresa_id','tiene_rol','es_sql_directo','es_superadmin',
                      'fn_auditar','asignar_acceso','quitar_acceso','activar_usuario')
  GROUP BY p.proname
),
col AS (      -- columnas de core que usan las migraciones
  SELECT c.table_name || '.' || c.column_name AS col, c.data_type
  FROM information_schema.columns c
  WHERE c.table_schema = 'core'
)
SELECT * FROM (
  SELECT 1 AS n, 'Postgres ≥ 13 (gen_random_uuid nativo)' AS verificacion,
         current_setting('server_version_num')::int >= 130000 AS ok,
         current_setting('server_version') AS detalle

  UNION ALL SELECT 2, 'Esquema hedge todavía no existe',
         NOT EXISTS (SELECT 1 FROM pg_namespace WHERE nspname = 'hedge'),
         COALESCE((SELECT 'YA EXISTE con ' || count(c.oid) || ' objetos: no corras la 001, pégame esta salida'
                   FROM pg_namespace n LEFT JOIN pg_class c ON c.relnamespace = n.oid
                   WHERE n.nspname = 'hedge' GROUP BY n.oid), 'libre')

  UNION ALL SELECT 3, 'App hedge registrada en core.app con sus 3 roles',
         EXISTS (SELECT 1 FROM core.app WHERE codigo = 'hedge' AND roles @> ARRAY['admin','operador','consultor']),
         COALESCE((SELECT 'roles: ' || array_to_string(roles, ', ') FROM core.app WHERE codigo = 'hedge'), 'NO REGISTRADA')

  UNION ALL SELECT 4, 'Al menos una empresa activa en core.empresa',
         (SELECT count(*) FROM core.empresa WHERE activa) >= 1,
         (SELECT count(*) FILTER (WHERE activa) || ' activa(s) de ' || count(*) FROM core.empresa)

  UNION ALL SELECT 5, 'Columnas de core que usan las migraciones',
         (SELECT count(*) FROM col WHERE col IN
            ('empresa.id','empresa.activa','empresa.created_at','perfil.id',
             'acceso_app.usuario_id','acceso_app.app_codigo','acceso_app.rol','acceso_app.activo',
             'app.codigo','app.roles')) = 10,
         COALESCE('faltan: ' || (SELECT string_agg(x, ', ') FROM unnest(ARRAY[
            'empresa.id','empresa.activa','empresa.created_at','perfil.id',
            'acceso_app.usuario_id','acceso_app.app_codigo','acceso_app.rol','acceso_app.activo',
            'app.codigo','app.roles']) x WHERE x NOT IN (SELECT col FROM col)), 'las 10 están')

  UNION ALL SELECT 6, 'empresa.id y perfil.id son uuid (destino de las FK)',
         (SELECT count(*) FROM col WHERE col IN ('empresa.id','perfil.id') AND data_type = 'uuid') = 2,
         (SELECT string_agg(col || ' ' || data_type, ', ') FROM col WHERE col IN ('empresa.id','perfil.id'))

  UNION ALL SELECT 7, 'Tabla core.auditoria existe',
         to_regclass('core.auditoria') IS NOT NULL,
         COALESCE(to_regclass('core.auditoria')::text, 'NO EXISTE')

  UNION ALL SELECT 8, 'Funciones de core presentes (9)',
         (SELECT count(*) FROM f) = 9,
         COALESCE('faltan: ' || (SELECT string_agg(x, ', ') FROM unnest(ARRAY[
            'mi_rol','mi_empresa_id','tiene_rol','es_sql_directo','es_superadmin',
            'fn_auditar','asignar_acceso','quitar_acceso','activar_usuario']) x
            WHERE x NOT IN (SELECT proname FROM f)), 'las 9 están')

  UNION ALL SELECT 9, 'core.fn_auditar es trigger y SECURITY DEFINER (escribe auditoría por el usuario)',
         COALESCE((SELECT definer AND firma LIKE '%→ trigger%' FROM f WHERE proname = 'fn_auditar'), false),
         COALESCE((SELECT firma FROM f WHERE proname = 'fn_auditar'), 'NO EXISTE')

  UNION ALL SELECT 10, 'Firma core.mi_rol',       true, COALESCE((SELECT firma FROM f WHERE proname = 'mi_rol'), 'NO EXISTE')
  UNION ALL SELECT 11, 'Firma core.tiene_rol',    true, COALESCE((SELECT firma FROM f WHERE proname = 'tiene_rol'), 'NO EXISTE')
  UNION ALL SELECT 12, 'Firma core.mi_empresa_id',true, COALESCE((SELECT firma FROM f WHERE proname = 'mi_empresa_id'), 'NO EXISTE')
  UNION ALL SELECT 13, 'Firma core.es_sql_directo',true, COALESCE((SELECT firma FROM f WHERE proname = 'es_sql_directo'), 'NO EXISTE')

  UNION ALL SELECT 14, 'Bucket hedge-soportes todavía no existe',
         NOT EXISTS (SELECT 1 FROM storage.buckets WHERE id = 'hedge-soportes'),
         (SELECT count(*) || ' bucket(s) en el proyecto: ' || COALESCE(string_agg(id, ', '), 'ninguno') FROM storage.buckets)

  UNION ALL SELECT 15, 'Políticas hedge_soportes_* todavía no existen en storage.objects',
         NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'storage' AND policyname LIKE 'hedge\_%'),
         (SELECT count(*) || ' política(s) en storage.objects de otras herramientas' FROM pg_policies
          WHERE schemaname = 'storage' AND tablename = 'objects')

  UNION ALL SELECT 16, 'Roles anon y authenticated existen',
         (SELECT count(*) FROM pg_roles WHERE rolname IN ('anon','authenticated')) = 2,
         (SELECT string_agg(rolname, ', ') FROM pg_roles WHERE rolname IN ('anon','authenticated'))

  UNION ALL SELECT 17, 'Event triggers del proyecto (informativo)',
         true,
         (SELECT string_agg(evtname || ' → ' || evtfoid::regproc, ', ' ORDER BY evtname) FROM pg_event_trigger)

  UNION ALL SELECT 18, 'Usuario que corre el SQL Editor (informativo)',
         true,
         current_user || ' · auth.uid() = ' || COALESCE(auth.uid()::text, 'NULL (SQL directo)')
) t
ORDER BY n;
