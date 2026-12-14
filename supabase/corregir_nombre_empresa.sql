-- Corrige la razón social de la empresa en la plataforma compartida (core).
-- La ven todas las herramientas de la plataforma, no solo HedgeDesk.
-- No toca ningún dato de la operación. Debe devolver 1 fila.
-- Reversa: la misma sentencia con los dos nombres intercambiados.
UPDATE core.empresa
   SET nombre = 'Santa Anita Nápoles S.A.S.'
 WHERE id = 'd7882ae2-2b50-41b9-8413-edf6ff0415e4'
   AND nombre = 'Santa Anita Nápoles S.A.'
RETURNING nombre, nit, activa;
