-- ============================================================
-- HedgeDesk Lite · Reversa de la migración 009 (alertas en SQL)
-- Solo elimina la vista; no toca datos. Después de esto, alertas.html y
-- la campana dejan de funcionar hasta volver a correr 009.
-- ============================================================
DROP VIEW IF EXISTS hedge.v_alerta;
