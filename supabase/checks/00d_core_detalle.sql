-- ============================================================
-- HedgeDesk Lite · Check 00d · Detalle de core para integrar HedgeDesk
-- SOLO LECTURA. Apps registradas, empresa, restricciones de las tablas,
-- triggers de core y ppto, y el código de cada función de core.
-- ============================================================
SELECT tipo, objeto, detalle, definicion
FROM (
  -- 1 · aplicaciones registradas en la plataforma
  SELECT 1 AS orden, 'app'::text AS tipo, a.codigo AS objeto,
         a.nombre || ' · activa ' || a.activa::text || ' · orden ' || COALESCE(a.orden::text, '-') AS detalle,
         'roles ' || COALESCE(array_to_string(a.roles, ', '), '-') || ' · url ' || COALESCE(a.url, '-') AS definicion
  FROM core.app a

  UNION ALL
  -- 2 · empresa registrada
  SELECT 2, 'empresa', e.id::text, e.nombre || ' · NIT ' || COALESCE(e.nit, 'sin NIT') || ' · activa ' || e.activa::text, ''
  FROM core.empresa e

  UNION ALL
  -- 3 · perfiles y accesos (sin datos sensibles más allá del correo)
  SELECT 3, 'perfil', p.email,
         'activo ' || p.activo::text || ' · superadmin ' || p.es_superadmin::text || ' · con empresa ' || (p.empresa_id IS NOT NULL)::text,
         COALESCE((SELECT string_agg(x.app_codigo || ':' || x.rol || CASE WHEN x.activo THEN '' ELSE ' (inactivo)' END, ', ')
                     FROM core.acceso_app x WHERE x.usuario_id = p.id), 'sin accesos')
  FROM core.perfil p

  UNION ALL
  -- 4 · restricciones de las tablas de core (PK, FK, UNIQUE, CHECK)
  SELECT 4, 'restricción', c.conrelid::regclass::text || ' · ' || c.conname::text,
         CASE c.contype WHEN 'p' THEN 'PK' WHEN 'f' THEN 'FK' WHEN 'u' THEN 'UNIQUE' WHEN 'c' THEN 'CHECK' ELSE c.contype::text END,
         pg_get_constraintdef(c.oid)
  FROM pg_constraint c
  JOIN pg_namespace n ON n.oid = c.connamespace
  WHERE n.nspname = 'core'

  UNION ALL
  -- 5 · triggers de las tablas de core y ppto
  SELECT 5, 'trigger', t.tgrelid::regclass::text || ' · ' || t.tgname::text,
         'ejecuta ' || t.tgfoid::regprocedure::text,
         pg_get_triggerdef(t.oid)
  FROM pg_trigger t
  JOIN pg_class c ON c.oid = t.tgrelid
  JOIN pg_namespace n ON n.oid = c.relnamespace
  WHERE n.nspname IN ('core','ppto') AND NOT t.tgisinternal

  UNION ALL
  -- 6 · código de las funciones de core
  SELECT 6, 'función', p.oid::regprocedure::text,
         CASE WHEN p.prosecdef THEN 'security definer' ELSE 'invoker' END,
         pg_get_functiondef(p.oid)
  FROM pg_proc p
  JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname = 'core' AND p.prokind = 'f'
) x
ORDER BY orden, objeto;
