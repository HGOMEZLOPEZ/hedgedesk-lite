-- Reversa de 008_hedge_seed.sql · borra SOLO lo marcado como seed.
-- Conserva commodities, contrapartes y hedge.config (datos maestros).
-- El ledger es inmutable: su trigger se desactiva solo durante esta limpieza.
DO $$
BEGIN
  CREATE TEMP TABLE _seed_cob ON COMMIT DROP AS
    SELECT id FROM hedge.cobertura WHERE numero_ticket LIKE 'SEED-%';

  ALTER TABLE hedge.valoracion_mtm DISABLE TRIGGER trg_00_inmutable;
  ALTER TABLE hedge.transaccion_derivado DISABLE TRIGGER trg_00_inmutable;

  DELETE FROM hedge.valoracion_mtm WHERE cobertura_id IN (SELECT id FROM _seed_cob);
  -- primero las transacciones que apuntan a otras (cierres, ajustes), luego las aperturas
  DELETE FROM hedge.transaccion_derivado WHERE cobertura_id IN (SELECT id FROM _seed_cob) AND (cierra_a IS NOT NULL OR compensa_a IS NOT NULL);
  DELETE FROM hedge.transaccion_derivado WHERE cobertura_id IN (SELECT id FROM _seed_cob);
  DELETE FROM hedge.novedad WHERE cobertura_id IN (SELECT id FROM _seed_cob);
  DELETE FROM hedge.cobertura WHERE id IN (SELECT id FROM _seed_cob);
  DELETE FROM hedge.factura WHERE numero_factura LIKE 'FA-SEED-%';
  DELETE FROM hedge.contrato_compra WHERE numero_contrato LIKE 'CT-SEED-%';
  DELETE FROM hedge.precio_mercado WHERE fuente = 'seed';

  ALTER TABLE hedge.transaccion_derivado ENABLE TRIGGER trg_00_inmutable;
  ALTER TABLE hedge.valoracion_mtm ENABLE TRIGGER trg_00_inmutable;
END $$;
