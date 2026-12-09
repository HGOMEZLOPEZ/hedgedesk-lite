-- ============================================================
-- HedgeDesk Lite · Migración 011 · Limpieza de la operación de prueba (fase 8)
-- Se corre UNA vez, justo antes de empezar a operar en real.
--
-- 1) Respalda toda la operación en el esquema hedge_respaldo (copia exacta,
--    sin acceso desde la API: ni anon ni authenticated lo ven).
-- 2) Borra la operación de la empresa: valoraciones, ledger, novedades,
--    coberturas, facturas, contratos y precios.
-- 3) Conserva commodities, contrapartes (salvo "Prueba Fase 2 S.A.S."),
--    configuración, usuarios y todo core.
--
-- El ledger y las valoraciones son inmutables: sus triggers (y los de
-- aprobación y auditoría) se apagan solo dentro de esta transacción y se
-- vuelven a prender al final. Si algo falla, no se borra nada.
-- La auditoría de core no registra esta limpieza: el respaldo es el registro.
-- Las coberturas nuevas vuelven a numerarse desde COB-AAAA-001.
-- Los PDF de Storage NO se borran aquí (Supabase no lo permite por SQL):
-- vaciar a mano Storage → hedge-soportes.
-- Reversa: 011_hedge_limpieza_operacion.down.sql (restaura desde el respaldo).
-- ============================================================

DO $$
DECLARE
  v_tablas text[] := ARRAY['valoracion_mtm','transaccion_derivado','novedad','cobertura','factura','contrato_compra','precio_mercado','contraparte'];
  v_t text;
BEGIN
  IF EXISTS (SELECT 1 FROM pg_namespace WHERE nspname = 'hedge_respaldo') THEN
    RAISE EXCEPTION 'Ya existe el esquema hedge_respaldo: la limpieza ya se corrió. Revísalo o elimínalo antes de repetir.';
  END IF;

  -- 1 · Respaldo
  CREATE SCHEMA hedge_respaldo;
  REVOKE ALL ON SCHEMA hedge_respaldo FROM PUBLIC, anon, authenticated;
  COMMENT ON SCHEMA hedge_respaldo IS 'Respaldo de la operación de prueba antes de la limpieza 011. Sin acceso por API.';
  CREATE TABLE hedge_respaldo.valoracion_mtm       AS SELECT * FROM hedge.valoracion_mtm;
  CREATE TABLE hedge_respaldo.transaccion_derivado AS SELECT * FROM hedge.transaccion_derivado;
  CREATE TABLE hedge_respaldo.novedad              AS SELECT * FROM hedge.novedad;
  CREATE TABLE hedge_respaldo.cobertura            AS SELECT * FROM hedge.cobertura;
  CREATE TABLE hedge_respaldo.factura              AS SELECT * FROM hedge.factura;
  CREATE TABLE hedge_respaldo.contrato_compra      AS SELECT * FROM hedge.contrato_compra;
  CREATE TABLE hedge_respaldo.precio_mercado       AS SELECT * FROM hedge.precio_mercado;
  CREATE TABLE hedge_respaldo.contraparte          AS SELECT * FROM hedge.contraparte WHERE nombre = 'Prueba Fase 2 S.A.S.';
  FOREACH v_t IN ARRAY v_tablas LOOP
    EXECUTE format('REVOKE ALL ON hedge_respaldo.%I FROM PUBLIC, anon, authenticated', v_t);
  END LOOP;

  -- 2 · Borrado (triggers de usuario apagados solo aquí; las FK siguen activas)
  FOREACH v_t IN ARRAY v_tablas LOOP
    EXECUTE format('ALTER TABLE hedge.%I DISABLE TRIGGER USER', v_t);
  END LOOP;

  DELETE FROM hedge.valoracion_mtm;
  -- novedad ↔ ledger se apuntan entre sí: se suelta el lado de novedad (columna opcional).
  -- Las referencias del ledger a sí mismo (cierra_a, compensa_a) no se tocan: el CHECK
  -- transaccion_cierre_chk exige cierra_a en los cierres; como el DELETE borra todas las
  -- filas en una sola instrucción, la FK se valida al final y no queda nada colgando.
  UPDATE hedge.novedad SET transaccion_id = NULL;
  DELETE FROM hedge.transaccion_derivado;
  DELETE FROM hedge.novedad;
  DELETE FROM hedge.cobertura;
  DELETE FROM hedge.factura;
  DELETE FROM hedge.contrato_compra;
  DELETE FROM hedge.precio_mercado;
  DELETE FROM hedge.contraparte WHERE nombre = 'Prueba Fase 2 S.A.S.';

  FOREACH v_t IN ARRAY v_tablas LOOP
    EXECUTE format('ALTER TABLE hedge.%I ENABLE TRIGGER USER', v_t);
  END LOOP;
END $$;

-- Resumen: filas respaldadas y lo que queda en hedge (debe ser 0 en operación)
SELECT t.tabla, t.respaldadas, t.quedan FROM (
  SELECT 1 o, 'valoracion_mtm' tabla,       (SELECT count(*) FROM hedge_respaldo.valoracion_mtm) respaldadas,       (SELECT count(*) FROM hedge.valoracion_mtm) quedan
  UNION ALL SELECT 2, 'transaccion_derivado', (SELECT count(*) FROM hedge_respaldo.transaccion_derivado), (SELECT count(*) FROM hedge.transaccion_derivado)
  UNION ALL SELECT 3, 'novedad',              (SELECT count(*) FROM hedge_respaldo.novedad),              (SELECT count(*) FROM hedge.novedad)
  UNION ALL SELECT 4, 'cobertura',            (SELECT count(*) FROM hedge_respaldo.cobertura),            (SELECT count(*) FROM hedge.cobertura)
  UNION ALL SELECT 5, 'factura',              (SELECT count(*) FROM hedge_respaldo.factura),              (SELECT count(*) FROM hedge.factura)
  UNION ALL SELECT 6, 'contrato_compra',      (SELECT count(*) FROM hedge_respaldo.contrato_compra),      (SELECT count(*) FROM hedge.contrato_compra)
  UNION ALL SELECT 7, 'precio_mercado',       (SELECT count(*) FROM hedge_respaldo.precio_mercado),       (SELECT count(*) FROM hedge.precio_mercado)
  UNION ALL SELECT 8, 'contraparte de prueba', (SELECT count(*) FROM hedge_respaldo.contraparte),         (SELECT count(*) FROM hedge.contraparte WHERE nombre = 'Prueba Fase 2 S.A.S.')
  UNION ALL SELECT 9, 'commodity (se conserva)', NULL, (SELECT count(*) FROM hedge.commodity)
  UNION ALL SELECT 10, 'contraparte (se conserva)', NULL, (SELECT count(*) FROM hedge.contraparte)
  UNION ALL SELECT 11, 'config (se conserva)', NULL, (SELECT count(*) FROM hedge.config)
) t ORDER BY t.o;
