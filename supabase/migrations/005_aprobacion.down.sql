-- Reversa de 005_aprobacion.sql
DROP TRIGGER IF EXISTS trg_02_validar ON public.valoracion_mtm;
DROP TRIGGER IF EXISTS trg_50_aprobada ON public.novedad;
DROP TRIGGER IF EXISTS trg_03_flujo ON public.novedad;
DROP TRIGGER IF EXISTS trg_00_captura ON public.novedad;
DROP TRIGGER IF EXISTS trg_50_aprobada ON public.cobertura;
DROP TRIGGER IF EXISTS trg_03_flujo ON public.cobertura;
DROP TRIGGER IF EXISTS trg_00_captura ON public.cobertura;
DROP TRIGGER IF EXISTS trg_03_flujo ON public.precio_mercado;
DROP TRIGGER IF EXISTS trg_00_captura ON public.precio_mercado;
DROP TRIGGER IF EXISTS trg_03_flujo ON public.factura;
DROP TRIGGER IF EXISTS trg_00_captura ON public.factura;
DROP FUNCTION IF EXISTS public.fn_valoracion_validar();
DROP FUNCTION IF EXISTS public.fn_novedad_aprobada();
DROP FUNCTION IF EXISTS public.fn_cobertura_aprobada();
DROP FUNCTION IF EXISTS public.fn_flujo_aprobacion();
DROP FUNCTION IF EXISTS public.fn_captura_insert();
