-- Reversa de 004_ledger_y_novedad.sql
DROP FUNCTION IF EXISTS public.fn_novedad_validar() CASCADE;
DROP VIEW IF EXISTS public.v_posicion_vigente;
ALTER TABLE IF EXISTS public.transaccion_derivado DISABLE TRIGGER trg_00_inmutable;
ALTER TABLE IF EXISTS public.valoracion_mtm DISABLE TRIGGER trg_00_inmutable;
DROP TABLE IF EXISTS public.valoracion_mtm;
ALTER TABLE IF EXISTS public.transaccion_derivado DROP CONSTRAINT IF EXISTS transaccion_novedad_fk;
DROP TABLE IF EXISTS public.novedad;
DROP TABLE IF EXISTS public.transaccion_derivado;
DROP FUNCTION IF EXISTS public.fn_ledger_inmutable();
DROP FUNCTION IF EXISTS public.fn_resultado_intrinseco(text, text, numeric, numeric, numeric, numeric, numeric, numeric, text, numeric);
