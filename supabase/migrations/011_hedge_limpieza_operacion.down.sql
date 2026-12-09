-- ============================================================
-- HedgeDesk Lite · Reversa de la migración 011
-- Restaura la operación de prueba desde hedge_respaldo, tal cual estaba.
-- Solo funciona si la operación real todavía está vacía: si ya se registró
-- algo nuevo, se detiene sin tocar nada (los datos se mezclarían).
-- No borra el respaldo; elimínalo a mano cuando ya no lo necesites:
--   DROP SCHEMA hedge_respaldo CASCADE;
-- ============================================================

DO $$
DECLARE
  v_tablas text[] := ARRAY['valoracion_mtm','transaccion_derivado','novedad','cobertura','factura','contrato_compra','precio_mercado','contraparte'];
  v_t text;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_namespace WHERE nspname = 'hedge_respaldo') THEN
    RAISE EXCEPTION 'No existe el esquema hedge_respaldo: no hay nada que restaurar.';
  END IF;
  IF EXISTS (SELECT 1 FROM hedge.cobertura) OR EXISTS (SELECT 1 FROM hedge.factura)
     OR EXISTS (SELECT 1 FROM hedge.contrato_compra) OR EXISTS (SELECT 1 FROM hedge.precio_mercado) THEN
    RAISE EXCEPTION 'Ya hay operación registrada después de la limpieza: no se restaura para no mezclar datos.';
  END IF;

  FOREACH v_t IN ARRAY v_tablas LOOP
    EXECUTE format('ALTER TABLE hedge.%I DISABLE TRIGGER USER', v_t);
  END LOOP;

  INSERT INTO hedge.contraparte     SELECT * FROM hedge_respaldo.contraparte;
  INSERT INTO hedge.precio_mercado  SELECT * FROM hedge_respaldo.precio_mercado;
  INSERT INTO hedge.contrato_compra SELECT * FROM hedge_respaldo.contrato_compra;
  INSERT INTO hedge.factura         SELECT * FROM hedge_respaldo.factura;
  INSERT INTO hedge.cobertura       SELECT * FROM hedge_respaldo.cobertura;

  -- novedad y ledger se apuntan entre sí: primero sin la referencia, luego se completa
  CREATE TEMP TABLE _nov ON COMMIT DROP AS SELECT * FROM hedge_respaldo.novedad;
  UPDATE _nov SET transaccion_id = NULL;
  INSERT INTO hedge.novedad SELECT * FROM _nov;
  INSERT INTO hedge.transaccion_derivado SELECT * FROM hedge_respaldo.transaccion_derivado;
  UPDATE hedge.novedad n SET transaccion_id = b.transaccion_id
    FROM hedge_respaldo.novedad b WHERE b.id = n.id AND b.transaccion_id IS NOT NULL;
  INSERT INTO hedge.valoracion_mtm  SELECT * FROM hedge_respaldo.valoracion_mtm;

  FOREACH v_t IN ARRAY v_tablas LOOP
    EXECUTE format('ALTER TABLE hedge.%I ENABLE TRIGGER USER', v_t);
  END LOOP;
END $$;

SELECT 'cobertura' AS tabla, count(*) AS restauradas FROM hedge.cobertura
UNION ALL SELECT 'transaccion_derivado', count(*) FROM hedge.transaccion_derivado
UNION ALL SELECT 'valoracion_mtm', count(*) FROM hedge.valoracion_mtm
UNION ALL SELECT 'factura', count(*) FROM hedge.factura;
