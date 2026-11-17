-- ============================================================
-- HedgeDesk Lite · Migración 001 · Base: empresa, profiles, helpers
-- Correr en el SQL Editor de Supabase. Reversa: 001_base.down.sql
-- ============================================================

-- Fecha de negocio. CURRENT_DATE es UTC: a las 7 pm de Bogotá ya sería mañana.
CREATE OR REPLACE FUNCTION public.hoy_bogota()
RETURNS date
LANGUAGE sql STABLE
AS $$ SELECT (now() AT TIME ZONE 'America/Bogota')::date $$;

CREATE OR REPLACE FUNCTION public.fn_set_updated_at()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  NEW.updated_at := now();
  RETURN NEW;
END $$;

-- ------------------------------------------------------------
-- empresa · una fila por empresa (tenant)
-- ------------------------------------------------------------
CREATE TABLE public.empresa (
  id                        uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  nombre                    text NOT NULL,
  nit                       text NOT NULL UNIQUE,
  moneda_funcional          char(3) NOT NULL DEFAULT 'COP',
  moneda_exposicion         char(3) NOT NULL DEFAULT 'USD',
  umbral_niif9_min          numeric(5,2) NOT NULL DEFAULT 80,
  umbral_niif9_max          numeric(5,2) NOT NULL DEFAULT 125,
  dias_alerta_alta          int NOT NULL DEFAULT 15,
  dias_alerta_media         int NOT NULL DEFAULT 30,
  dias_alerta_baja          int NOT NULL DEFAULT 60,
  variacion_precio_max_pct  numeric(5,2) NOT NULL DEFAULT 5,
  zona_horaria              text NOT NULL DEFAULT 'America/Bogota',
  created_at                timestamptz NOT NULL DEFAULT now(),
  updated_at                timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT empresa_umbrales_chk CHECK (umbral_niif9_min > 0 AND umbral_niif9_min < umbral_niif9_max),
  CONSTRAINT empresa_dias_alerta_chk CHECK (dias_alerta_alta > 0 AND dias_alerta_alta < dias_alerta_media AND dias_alerta_media < dias_alerta_baja),
  CONSTRAINT empresa_variacion_chk CHECK (variacion_precio_max_pct > 0)
);
COMMENT ON TABLE public.empresa IS 'Tenant. Umbrales NIIF 9 (banda interna de alerta), días de alerta y tolerancia de variación de precios.';
COMMENT ON COLUMN public.empresa.umbral_niif9_min IS 'Banda interna de alerta de efectividad (NIC 39 usaba 80-125; NIIF 9 no fija rango). Alimenta en_rango en valoracion_mtm.';

CREATE OR REPLACE FUNCTION public.fn_empresa_guard()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  IF NEW.id <> OLD.id THEN
    RAISE EXCEPTION 'empresa.id no se puede cambiar';
  END IF;
  NEW.created_at := OLD.created_at;
  RETURN NEW;
END $$;

CREATE TRIGGER trg_02_guard BEFORE UPDATE ON public.empresa
  FOR EACH ROW EXECUTE FUNCTION public.fn_empresa_guard();
CREATE TRIGGER trg_09_updated_at BEFORE UPDATE ON public.empresa
  FOR EACH ROW EXECUTE FUNCTION public.fn_set_updated_at();

-- ------------------------------------------------------------
-- profiles · espejo de auth.users
-- ------------------------------------------------------------
CREATE TABLE public.profiles (
  id          uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  empresa_id  uuid REFERENCES public.empresa(id),
  nombre      text,
  email       text NOT NULL,
  rol         text NOT NULL DEFAULT 'consultor'
              CONSTRAINT profiles_rol_chk CHECK (rol IN ('administrador','operador','consultor')),
  activo      boolean NOT NULL DEFAULT true,
  created_at  timestamptz NOT NULL DEFAULT now(),
  updated_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX profiles_empresa_idx ON public.profiles (empresa_id);
COMMENT ON TABLE public.profiles IS 'Perfil por usuario. Sin empresa_id o con activo=false el usuario no ve nada.';

-- Perfil automático al crear el usuario en Auth (invitación desde el dashboard).
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
BEGIN
  INSERT INTO public.profiles (id, email, nombre)
  VALUES (
    NEW.id,
    NEW.email,
    COALESCE(NEW.raw_user_meta_data->>'nombre', NEW.raw_user_meta_data->>'full_name', split_part(NEW.email, '@', 1))
  )
  ON CONFLICT (id) DO NOTHING;
  RETURN NEW;
END $$;

CREATE TRIGGER on_auth_user_created AFTER INSERT ON auth.users
  FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();

-- Si el correo cambia en Auth, se refleja en el perfil.
CREATE OR REPLACE FUNCTION public.handle_user_email_change()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
BEGIN
  UPDATE public.profiles SET email = NEW.email WHERE id = NEW.id AND email IS DISTINCT FROM NEW.email;
  RETURN NEW;
END $$;

CREATE TRIGGER on_auth_user_email_updated AFTER UPDATE OF email ON auth.users
  FOR EACH ROW EXECUTE FUNCTION public.handle_user_email_change();

-- Usuarios que ya existían en Auth antes de esta migración.
INSERT INTO public.profiles (id, email, nombre)
SELECT u.id, u.email, COALESCE(u.raw_user_meta_data->>'nombre', split_part(u.email, '@', 1))
FROM auth.users u
ON CONFLICT (id) DO NOTHING;

-- ------------------------------------------------------------
-- Helpers de sesión (SECURITY DEFINER evita recursión de RLS sobre profiles)
-- Devuelven NULL / false si el perfil está inactivo o sin empresa.
-- ------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.my_empresa_id()
RETURNS uuid
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public
AS $$
  SELECT empresa_id FROM public.profiles WHERE id = auth.uid() AND activo
$$;

CREATE OR REPLACE FUNCTION public.my_rol()
RETURNS text
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public
AS $$
  SELECT rol FROM public.profiles WHERE id = auth.uid() AND activo AND empresa_id IS NOT NULL
$$;

CREATE OR REPLACE FUNCTION public.is_admin()
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public
AS $$
  SELECT COALESCE(public.my_rol() = 'administrador', false)
$$;

CREATE OR REPLACE FUNCTION public.is_operador_or_admin()
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public
AS $$
  SELECT COALESCE(public.my_rol() IN ('administrador','operador'), false)
$$;

-- Guardia de profiles: id y email inmutables; nadie se edita a sí mismo; solo se asigna la propia empresa.
-- Cuando auth.uid() es NULL (SQL Editor / service role) no aplica: así Hermann asigna el primer administrador.
CREATE OR REPLACE FUNCTION public.fn_profiles_guard()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
BEGIN
  IF NEW.id <> OLD.id THEN
    RAISE EXCEPTION 'profiles.id no se puede cambiar';
  END IF;
  NEW.email := OLD.email;
  NEW.created_at := OLD.created_at;
  IF auth.uid() IS NOT NULL THEN
    IF NEW.id = auth.uid() THEN
      RAISE EXCEPTION 'No puedes modificar tu propio perfil (rol, empresa o estado). Pide a otro administrador.';
    END IF;
    IF NEW.empresa_id IS DISTINCT FROM public.my_empresa_id() THEN
      RAISE EXCEPTION 'Solo puedes asignar usuarios a tu propia empresa.';
    END IF;
  END IF;
  RETURN NEW;
END $$;

CREATE TRIGGER trg_02_guard BEFORE UPDATE ON public.profiles
  FOR EACH ROW EXECUTE FUNCTION public.fn_profiles_guard();
CREATE TRIGGER trg_09_updated_at BEFORE UPDATE ON public.profiles
  FOR EACH ROW EXECUTE FUNCTION public.fn_set_updated_at();
