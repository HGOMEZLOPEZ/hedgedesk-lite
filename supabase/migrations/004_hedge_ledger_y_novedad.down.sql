-- Reversa de 004_hedge_ledger_y_novedad.sql
DROP TRIGGER IF EXISTS trg_02_validar ON hedge.novedad;
DROP FUNCTION IF EXISTS hedge.fn_novedad_validar();
DROP VIEW IF EXISTS hedge.v_posicion_vigente;
DROP TABLE IF EXISTS hedge.valoracion_mtm;
ALTER TABLE IF EXISTS hedge.transaccion_derivado DROP CONSTRAINT IF EXISTS transaccion_novedad_fk;
DROP TABLE IF EXISTS hedge.novedad;
DROP TABLE IF EXISTS hedge.transaccion_derivado;
DROP FUNCTION IF EXISTS hedge.fn_ledger_inmutable();
DROP FUNCTION IF EXISTS hedge.fn_resultado_intrinseco(text, text, numeric, numeric, numeric, numeric, numeric, numeric, text, numeric);
