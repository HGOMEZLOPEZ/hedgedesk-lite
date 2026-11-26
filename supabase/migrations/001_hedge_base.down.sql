-- Reversa de 001_hedge_base.sql
-- Borra el esquema hedge completo. Solo funciona si 002-008 ya se revirtieron
-- (sin CASCADE, para no borrar datos por accidente). No toca core.
DROP TABLE IF EXISTS hedge.config;
DROP FUNCTION IF EXISTS hedge.fn_config_guard();
DROP FUNCTION IF EXISTS hedge.es_sql_directo();
DROP FUNCTION IF EXISTS hedge.es_operador_o_admin();
DROP FUNCTION IF EXISTS hedge.es_admin();
DROP FUNCTION IF EXISTS hedge.mi_empresa_id();
DROP FUNCTION IF EXISTS hedge.mi_rol();
DROP FUNCTION IF EXISTS hedge.fn_set_updated_at();
DROP FUNCTION IF EXISTS hedge.hoy_bogota();
DROP SCHEMA IF EXISTS hedge;
