-- Registra el NIT de la empresa en la plataforma compartida (core).
-- No toca ningún dato de la operación. Debe devolver 1 fila.
-- Reversa: la misma sentencia con los dos valores intercambiados.
UPDATE core.empresa
   SET nit = '900.211.167-1'
 WHERE id = 'd7882ae2-2b50-41b9-8413-edf6ff0415e4'
   AND nit = 'POR-DEFINIR'
RETURNING nombre, nit, activa;
