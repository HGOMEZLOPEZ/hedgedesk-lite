-- ============================================================
-- HedgeDesk Lite · Asignación de roles y empresa a los usuarios
-- 1. Invita a cada usuario desde el dashboard: Authentication → Users → Invite user.
--    (La invitación necesita la service role; no se hace desde la app.)
--    El trigger handle_new_user crea su fila en profiles como consultor sin empresa.
-- 2. Edita los correos, roles y nombres de abajo y el NIT si lo cambiaste en 008_seed.sql.
-- 3. Corre este archivo en el SQL Editor. Es idempotente.
-- ============================================================
DO $$
DECLARE v_emp uuid;
BEGIN
  SELECT id INTO v_emp FROM public.empresa WHERE nit = '000.000.000-0';
  IF v_emp IS NULL THEN
    RAISE EXCEPTION 'No existe la empresa del seed; corre 008_seed.sql primero';
  END IF;

  UPDATE public.profiles p
     SET rol = x.rol, empresa_id = v_emp, nombre = x.nombre, activo = true
    FROM (VALUES
      ('admin@tuempresa.com',     'administrador', 'Nombre Administrador'),
      ('operador@tuempresa.com',  'operador',      'Nombre Operador'),
      ('consultor@tuempresa.com', 'consultor',     'Nombre Consultor')
    ) AS x(email, rol, nombre)
   WHERE lower(p.email) = lower(x.email);
END $$;

-- Verificación: todos los usuarios invitados deben aparecer con rol y empresa
SELECT email, nombre, rol, empresa_id IS NOT NULL AS con_empresa, activo
FROM public.profiles
ORDER BY rol, email;
