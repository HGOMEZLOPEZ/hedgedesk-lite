-- Check 08 · Quién entra a HedgeDesk (correr después de seed_usuarios.sql)
-- Una sola tabla. Esperado: el administrador general como admin (superadmin),
-- el operador y el consultor con su rol; el resto de la plataforma 'sin acceso'.
SELECT p.email,
       p.activo,
       p.es_superadmin,
       CASE WHEN NOT p.activo OR p.empresa_id IS NULL THEN 'sin acceso (perfil inactivo o sin empresa)'
            WHEN p.es_superadmin THEN 'admin (por ser administrador general)'
            ELSE COALESCE(a.rol || CASE WHEN a.activo THEN '' ELSE ' (inactivo)' END, 'sin acceso') END AS rol_hedge,
       e.nombre AS empresa
FROM core.perfil p
LEFT JOIN core.acceso_app a ON a.usuario_id = p.id AND a.app_codigo = 'hedge'
LEFT JOIN core.empresa e ON e.id = p.empresa_id
ORDER BY p.es_superadmin DESC, rol_hedge, p.email;
