-- ============================================================
-- HedgeDesk Lite · Check 00c · Qué hay en los esquemas core y ppto
-- SOLO LECTURA. Tablas con columnas, filas, RLS, políticas y privilegios
-- de anon/authenticated; funciones; uso del esquema por anon/authenticated.
-- Sirve para decidir si HedgeDesk convive con esa app o se integra a core.
-- ============================================================
WITH t AS (
  SELECT n.nspname::text AS esquema, c.relname::text AS tabla, c.oid, c.relacl,
         c.relrowsecurity AS rls, has_table_privilege(c.oid, 'SELECT') AS legible
  FROM pg_class c
  JOIN pg_namespace n ON n.oid = c.relnamespace
  WHERE n.nspname IN ('core','ppto') AND c.relkind IN ('r','p')
)
SELECT tipo, objeto, estado, detalle
FROM (
  -- 1 · uso de los esquemas por los roles de la API
  SELECT 1 AS orden, 'esquema'::text AS tipo, s.esquema AS objeto,
         'anon USAGE ' || CASE WHEN has_schema_privilege('anon', s.esquema, 'USAGE') THEN 'sí' ELSE 'no' END
         || ' · authenticated USAGE ' || CASE WHEN has_schema_privilege('authenticated', s.esquema, 'USAGE') THEN 'sí' ELSE 'no' END AS estado,
         'esquemas expuestos por la API (si aparece): '
         || COALESCE((SELECT array_to_string(rolconfig, ' ; ') FROM pg_roles WHERE rolname = 'authenticator'),
                     'no visible por SQL; ver Settings → API → Exposed schemas') AS detalle
  FROM (VALUES ('core'), ('ppto')) AS s(esquema)

  UNION ALL
  -- 2 · tablas
  SELECT 2, 'tabla', t.esquema || '.' || t.tabla,
         'filas ' || CASE WHEN t.legible
                          THEN (xpath('/row/c/text()', query_to_xml(format('SELECT count(*) AS c FROM %I.%I', t.esquema, t.tabla), false, true, '')))[1]::text
                          ELSE '?' END
         || ' · RLS ' || CASE WHEN t.rls THEN 'activo' ELSE 'APAGADO' END
         || ' · políticas ' || (SELECT count(*) FROM pg_policies p WHERE p.schemaname = t.esquema AND p.tablename = t.tabla)
         || ' · anon: ' || COALESCE((SELECT string_agg(DISTINCT a.privilege_type, ',') FROM aclexplode(t.relacl) a WHERE a.grantee = 'anon'::regrole), 'nada')
         || ' · authenticated: ' || COALESCE((SELECT string_agg(DISTINCT a.privilege_type, ',') FROM aclexplode(t.relacl) a WHERE a.grantee = 'authenticated'::regrole), 'nada'),
         (SELECT string_agg(a.attname || ' ' || format_type(a.atttypid, a.atttypmod), ', ' ORDER BY a.attnum)
            FROM pg_attribute a WHERE a.attrelid = t.oid AND a.attnum > 0 AND NOT a.attisdropped)
  FROM t

  UNION ALL
  -- 3 · políticas RLS
  SELECT 3, 'política', p.schemaname || '.' || p.tablename || ' · ' || p.policyname,
         p.cmd || ' · roles ' || p.roles::text,
         'USING ' || COALESCE(p.qual, '-') || ' · CHECK ' || COALESCE(p.with_check, '-')
  FROM pg_policies p
  WHERE p.schemaname IN ('core','ppto')

  UNION ALL
  -- 4 · funciones
  SELECT 4, 'función', p.oid::regprocedure::text,
         CASE WHEN p.prosecdef THEN 'security definer' ELSE 'invoker' END
         || ' · authenticated EXECUTE ' || CASE WHEN has_function_privilege('authenticated', p.oid, 'EXECUTE') THEN 'sí' ELSE 'no' END
         || ' · anon EXECUTE ' || CASE WHEN has_function_privilege('anon', p.oid, 'EXECUTE') THEN 'sí' ELSE 'no' END,
         'devuelve ' || pg_get_function_result(p.oid)
  FROM pg_proc p
  JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname IN ('core','ppto') AND p.prokind = 'f'
) x
ORDER BY orden, objeto;
