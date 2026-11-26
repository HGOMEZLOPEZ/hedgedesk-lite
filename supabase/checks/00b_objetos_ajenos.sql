-- ============================================================
-- HedgeDesk Lite · Check 00b · Objetos que no crea HedgeDesk
-- SOLO LECTURA. Muestra qué hacen los triggers sobre auth.users,
-- los event triggers, las funciones de public y los esquemas no estándar,
-- con el código fuente de cada función. Correr antes de la migración 001.
-- ============================================================
SELECT tipo, nombre, detalle, definicion
FROM (
  -- 1 · triggers sobre auth.users y la función que ejecutan
  SELECT 1 AS orden, 'trigger auth.users'::text AS tipo, t.tgname::text AS nombre,
         'ejecuta ' || p.oid::regprocedure::text
         || ' · dueño ' || pg_get_userbyid(p.proowner)
         || ' · habilitado ' || t.tgenabled::text AS detalle,
         pg_get_functiondef(p.oid) AS definicion
  FROM pg_trigger t
  JOIN pg_proc p ON p.oid = t.tgfoid
  WHERE t.tgrelid = 'auth.users'::regclass AND NOT t.tgisinternal

  UNION ALL
  -- 2 · event triggers (se disparan con CREATE TABLE, ALTER, etc.)
  SELECT 2, 'event trigger', e.evtname::text,
         'evento ' || e.evtevent
         || ' · ejecuta ' || p.oid::regprocedure::text
         || ' · dueño ' || pg_get_userbyid(e.evtowner)
         || ' · habilitado ' || e.evtenabled::text,
         pg_get_functiondef(p.oid)
  FROM pg_event_trigger e
  JOIN pg_proc p ON p.oid = e.evtfoid

  UNION ALL
  -- 3 · funciones que hoy existen en public
  SELECT 3, 'función public', p.oid::regprocedure::text,
         'dueño ' || pg_get_userbyid(p.proowner)
         || CASE WHEN p.prosecdef THEN ' · security definer' ELSE ' · invoker' END,
         pg_get_functiondef(p.oid)
  FROM pg_proc p
  JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname = 'public' AND p.prokind = 'f'

  UNION ALL
  -- 4 · esquemas que no son los estándar de Supabase
  SELECT 4, 'esquema no estándar', n.nspname::text,
         (SELECT count(*) FROM pg_class c WHERE c.relnamespace = n.oid AND c.relkind IN ('r','p'))::text || ' tablas · '
         || (SELECT count(*) FROM pg_proc f WHERE f.pronamespace = n.oid)::text || ' funciones',
         'dueño ' || pg_get_userbyid(n.nspowner)
  FROM pg_namespace n
  WHERE n.nspname NOT LIKE 'pg\_%'
    AND n.nspname NOT IN ('public','information_schema','auth','storage','extensions','graphql','graphql_public',
                          'realtime','_realtime','supabase_functions','supabase_migrations','vault','pgbouncer',
                          'pgsodium','pgsodium_masks','net','cron','_analytics','topology')
) x
ORDER BY orden, nombre;
