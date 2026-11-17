-- Check 04 · Funciones y triggers

-- 4a · SECURITY DEFINER sin search_path fijado. Esperado: 0 filas
SELECT p.proname
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname = 'public'
  AND p.prosecdef
  AND NOT EXISTS (
    SELECT 1 FROM unnest(COALESCE(p.proconfig, ARRAY[]::text[])) AS c
    WHERE c LIKE 'search_path=%');

-- 4b · Triggers instalados por tabla (referencia)
SELECT event_object_table AS tabla, trigger_name, action_timing, string_agg(event_manipulation, ',' ORDER BY event_manipulation) AS eventos
FROM information_schema.triggers
WHERE trigger_schema = 'public'
GROUP BY 1, 2, 3
ORDER BY 1, 3, 2;

-- 4c · Triggers sobre auth.users. Esperado: on_auth_user_created, on_auth_user_email_updated
SELECT trigger_name, event_manipulation
FROM information_schema.triggers
WHERE event_object_schema = 'auth' AND event_object_table = 'users' AND trigger_name LIKE 'on_auth_user_%';
