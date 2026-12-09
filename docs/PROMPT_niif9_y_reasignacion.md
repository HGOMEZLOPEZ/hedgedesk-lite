Vamos con dos cambios, en este orden y uno a la vez. Lee CLAUDE.md y docs/fase0-diseno.md §4.1 antes de empezar.

---

## Parte A · Corregir la partición ORI / inefectiva (NIIF 9)

### El problema

`particionNiif9` en `assets/_mtm.js` y la verificación en `hedge.fn_valoracion_validar` (migración 005) usan la regla de la NIC 39: dentro de la banda, todo va a ORI; fuera de la banda, ORI = MTM × efectividad / 100. Con un MTM de 10,000 da:

- 78.3 % → ORI 7,830 · inefectiva 2,170 (incorrecto: cuando la cobertura es menor que la partida, todo es efectivo)
- 110 % → ORI 10,000 · inefectiva 0 (incorrecto: hay sobrecobertura)
- 130 % → ORI 13,000 · inefectiva −3,000 (absurdo: el ORI no puede superar el MTM)

Además, `tipo_cobertura_niif9` se guarda, pero no se usa en el cálculo.

### La regla correcta

`efectividad_pct` = |cambio acumulado del instrumento| / |cambio acumulado de la partida cubierta| × 100, ambos medidos **desde la designación**. Debe ser mayor que 0.

- `flujo_efectivo` ("lower of"):
  - efectividad ≤ 100 → `ori = mtm`, `inefectivo = 0`
  - efectividad > 100 → `ori = round2(mtm × 100 / efectividad)`, `inefectivo = mtm − ori`
- `valor_razonable` y `no_designada`: `ori = 0` y todo el MTM va a resultados. En la pantalla y los informes rotúlalo como "a resultados", no como "inefectiva".
- La banda de `hedge.config` (80–125) queda **solo como alerta interna**. `en_rango` se sigue guardando para las alertas, pero ya no interviene en el cálculo.
- El redondeo debe ser idéntico en JS y en SQL: mitad lejos de cero, igual que ahora.

### Casos de prueba obligatorios

Agrégalos a `tests/mtm.test.html` y a `supabase/checks/05_motor_casos.sql`. Deben cuadrar exacto.

| mtm_usd | efectividad | tipo | ori | inefectivo / a resultados |
|---|---|---|---|---|
| 10,000 | 78.3 | flujo_efectivo | 10,000.00 | 0.00 |
| 10,000 | 100 | flujo_efectivo | 10,000.00 | 0.00 |
| 10,000 | 110 | flujo_efectivo | 9,090.91 | 909.09 |
| 10,000 | 130 | flujo_efectivo | 7,692.31 | 2,307.69 |
| −10,000 | 125 | flujo_efectivo | −8,000.00 | −2,000.00 |
| 10,000 | 95 | valor_razonable | 0.00 | 10,000.00 |
| 10,000 | 0 | cualquiera | rechazado con mensaje claro | — |

El viejo caso 3 de CLAUDE.md (78.3 % → ORI 78,300) queda **reemplazado**. Actualízalo allí también.

### Entregables

1. `_mtm.js`: `particionNiif9` recibe `tipo_cobertura_niif9` y aplica la regla. Sube `VERSION_MOTOR` a `lite-intrinseco-2`.
2. Migración `012_hedge_particion_niif9.sql` con su `.down.sql`: reemplaza solo la función de validación, sin tocar tablas ni datos. Si `valoracion_mtm` no guarda la versión de la regla, agrega la columna `regla_particion` (texto, con valor por defecto para las filas viejas), así se distinguen las valoraciones calculadas con la regla anterior. Las filas existentes no se modifican: la tabla es inmutable.
3. `mtm.html`: la etiqueta de la efectividad dice "acumulada desde la designación". Las columnas y totales cambian según el tipo de cobertura. Se puede seguir guardando aunque la efectividad esté fuera de la banda, pero debe mostrar la advertencia.
4. `informes.html`: el informe A y el expediente B (informe B) usan la nueva regla y muestran el tipo de cobertura. Si una valoración se calculó con la regla anterior, el informe lo indica.
5. Propón (sin construirlo todavía) cómo dejar soporte del cálculo de la efectividad: una nota obligatoria o un adjunto cuando sea distinta de 100. Va en el plan.

### Hecho cuando

- Pasan las pruebas del motor, el check 05 y el check 11.
- Una valoración manipulada desde la API con la regla vieja es rechazada por el trigger.
- Probaste con operador y admin en el navegador, y la consola queda limpia.
- Hiciste commit y actualizaste "Estado actual".

Escribe el plan corto, espera mi visto bueno, construye y entrégame el SQL para correrlo. Detente al terminar la Parte A.

---

## Parte B · Reasignar coberturas entre facturas (solo diseño; no escribas código todavía)

### Contexto de negocio

En Santa Anita es frecuente que un forward de dólar comprado para la factura X termine usándose para pagar otra factura. Pasa cuando cambia la fecha de pago, cuando una factura se divide, se anula o llega con otro monto, o cuando Tesorería decide aplicar el forward a otro pago que vence antes. Hoy esto no se puede registrar:

- Al aprobarse la cobertura, `factura_id` queda bloqueada (trigger de la migración 005).
- Ninguno de los 7 tipos de novedad permite reasignar.
- Una cobertura apunta a una sola factura.

### Requisitos

1. La reasignación sigue el patrón de la app: alguien la registra, **otra persona la aprueba** y nadie aprueba lo suyo.
2. Se conserva el historial completo: de qué factura a cuál, cuánto, cuándo, quién la registró, quién la aprobó y por qué. Nada se borra y el ledger no se toca.
3. La liquidación (`facturas.html`) y los informes A, B y C toman la asignación vigente en cada fecha. El expediente de la cobertura muestra el historial.
4. Validaciones en la base de datos, con mensajes específicos:
   - la factura destino es de la misma empresa y del mismo riesgo (USD para FX; mismo commodity para precio);
   - la cobertura está vigente y aprobada;
   - la factura destino no está pagada ni anulada;
   - no se reasigna una cobertura ya liquidada contra una factura pagada.
5. Advertencia (no bloqueo) si la factura destino queda cubierta por encima de su monto en USD, y la alerta de sobrecobertura lo refleja.
6. Revisa si lo mismo debe valer para coberturas de precio contra contratos de compra.

### NIIF 9

Propón cómo distinguir dos situaciones:

- **Reasignación operativa** dentro de la misma partida designada, por ejemplo cuando la designación se hizo contra los "pagos en USD a proveedores de materias primas del mes M". No cambia la relación de cobertura.
- **Cambio de partida designada**, que contablemente es discontinuación y nueva designación.

La pantalla debe advertir cuál de las dos es y registrarlo en el expediente. Si conviene ajustar cómo se redacta `objetivo_riesgo` para que las reasignaciones normales sean operativas, dilo.

### Lo que necesito de ti

1. Dos alternativas con sus ventajas y desventajas, como mínimo:
   - (a) una novedad tipo `reasignacion` que cambia `factura_id` 1 a 1 y guarda el historial;
   - (b) una tabla `hedge.asignacion_cobertura` con monto o cantidad asignada y periodo de vigencia, que permite repartir un forward entre varias facturas y hacer reasignaciones parciales.
2. Tu recomendación, el modelo de datos, el impacto en las pantallas y en la liquidación, y el plan de migración de las coberturas existentes.
3. Estas preguntas para mí antes de construir:
   - ¿Un forward se reparte entre varias facturas?
   - ¿Se reasigna una parte o siempre el total?
   - ¿Se puede reasignar después de pagada la factura original?
   - ¿Aplica también a coberturas de precio contra contratos?

Espera mis respuestas antes de escribir migraciones.
