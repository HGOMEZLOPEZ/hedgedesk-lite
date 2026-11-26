-- Reversa de 003_hedge_operacion.sql
DROP TABLE IF EXISTS hedge.cobertura;
DROP FUNCTION IF EXISTS hedge.fn_cobertura_validar();
DROP TABLE IF EXISTS hedge.precio_mercado;
DROP FUNCTION IF EXISTS hedge.fn_precio_validar();
DROP TABLE IF EXISTS hedge.factura;
DROP FUNCTION IF EXISTS hedge.fn_factura_validar();
DROP TABLE IF EXISTS hedge.contrato_compra;
DROP FUNCTION IF EXISTS hedge.fn_contrato_validar();
