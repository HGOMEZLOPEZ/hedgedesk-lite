-- Reversa de 001_base.sql
DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
DROP TRIGGER IF EXISTS on_auth_user_email_updated ON auth.users;
DROP FUNCTION IF EXISTS public.handle_new_user();
DROP FUNCTION IF EXISTS public.handle_user_email_change();
DROP FUNCTION IF EXISTS public.fn_profiles_guard();
DROP FUNCTION IF EXISTS public.is_operador_or_admin();
DROP FUNCTION IF EXISTS public.is_admin();
DROP FUNCTION IF EXISTS public.my_rol();
DROP FUNCTION IF EXISTS public.my_empresa_id();
DROP TABLE IF EXISTS public.profiles;
DROP FUNCTION IF EXISTS public.fn_empresa_guard();
DROP TABLE IF EXISTS public.empresa;
DROP FUNCTION IF EXISTS public.fn_set_updated_at();
DROP FUNCTION IF EXISTS public.hoy_bogota();
