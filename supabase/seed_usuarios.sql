-- ============================================================
-- HedgeDesk Lite · Accesos de prueba a la app 'hedge'
-- 1. Crea cada usuario en Authentication → Users → Add user (o Invite user).
--    El trigger core_on_auth_user_created le crea su core.perfil con la empresa.
-- 2. Reemplaza los correos de abajo y corre este archivo en el SQL Editor.
--    core.asignar_acceso solo funciona como administrador general o en SQL directo.
-- El administrador general (es_superadmin) ya es 'admin' en hedge: no necesita fila.
-- Es idempotente: volver a correrlo solo reasigna el mismo rol.
-- ============================================================
SELECT x.email, x.rol, core.asignar_acceso(x.email, 'hedge', x.rol) AS resultado
FROM (VALUES
  ('operador@tuempresa.com',  'operador'),
  ('consultor@tuempresa.com', 'consultor')
) AS x(email, rol);
