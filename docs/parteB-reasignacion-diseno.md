# Parte B · Reasignar coberturas entre facturas y contratos — diseño (para aprobación)

09/12/2026 · Solo diseño: no hay migraciones ni código. Espera las respuestas de la sección 7.

## 1. Cómo está hoy

| Dónde | Qué hace | Problema para reasignar |
|---|---|---|
| `cobertura.factura_id` / `contrato_id` / `partida_cubierta` | Una cobertura apunta a una factura **o** a un contrato **o** a un texto (CHECK `cobertura_partida_chk`) | Una sola partida, sin fechas ni montos |
| `fn_flujo_aprobacion` (005) | Después de aprobada, la cobertura solo deja cambiar `status_niif9` y `notas` | `factura_id` queda fija |
| `novedad.tipo` | 7 tipos; ninguno cambia la partida | No hay ruta de escritura |
| `facturas.html` · liquidación dólar | Suma **todo** el resultado de las coberturas con `factura_id = f.id` | No reparte un forward entre varias facturas |
| `facturas.html` · liquidación precio | Resultado de las coberturas del contrato, repartido entre sus facturas **por toneladas** (decisión A de la fase 5) | Ya reparte, pero solo dentro de un contrato |
| `v_alerta` · `sobrecobertura` | Solo contratos (t cubiertas > 101 %) | Las facturas no tienen alerta de sobrecobertura |
| `v_alerta` · `sin_partida` | Cobertura sin contrato ni factura | No ve coberturas asignadas a medias |
| Estado de factura | `pendiente / aprobada / rechazada` + `status_pago` | **No existe "anulada"** para una factura ya aprobada (ver pregunta 5) |

## 2. Alternativas

### (a) Novedad `reasignacion` que cambia `factura_id` 1 a 1

La novedad lleva `factura_destino_id`; al aprobarla, el trigger cambia `cobertura.factura_id` y el historial queda en las novedades aplicadas.

| Ventajas | Desventajas |
|---|---|
| Cambio mínimo: un tipo de novedad, un campo, unas líneas en `fn_novedad_aprobada` | Siempre el 100 %: no sirve si la factura se divide o llega por otro monto |
| Reutiliza aprobación, pantalla y soporte de novedades | "¿A qué factura estaba asignada el 15/11?" exige reconstruir desde las novedades, en cada pantalla e informe |
| | Sobrescribe la partida original de la designación NIIF 9: el expediente pierde el dato directo |
| | La liquidación de la factura vieja cambia en retrospectiva si alguien la vuelve a abrir |

### (b) Tabla `hedge.asignacion_cobertura` con monto y vigencia

Cada fila dice "esta cantidad de la cobertura cubre esta partida desde tal fecha hasta tal fecha". Reasignar = cerrar la vigencia de una fila y abrir otra(s).

| Ventajas | Desventajas |
|---|---|
| Parciales y repartos (un forward entre 2–3 facturas) | Una tabla, una vista y un trigger nuevos |
| "Vigente a la fecha F" es un filtro simple: liquidación e informes salen correctos para cualquier fecha | La liquidación debe prorratear el resultado por monto asignado |
| La designación original queda intacta en `cobertura` | Hay que llenar la tabla con las coberturas existentes |
| Sirve igual para facturas y para contratos | |

## 3. Recomendación: (b), con la novedad como única ruta de escritura

Ni el operador ni el admin escriben en `asignacion_cobertura`. Solo la escribe el trigger:
- al aprobar la cobertura, crea la asignación inicial;
- al aprobar una **novedad `reasignacion`**, cierra unas filas y abre otras.

Así se conserva el patrón de la app (uno registra, otro aprueba, nadie aprueba lo suyo), el ledger no se toca y el historial es completo.

### 3.1 Modelo de datos

```
hedge.asignacion_cobertura            (solo INSERT por trigger; UPDATE solo de vigente_hasta, por trigger)
  id                 uuid PK
  cobertura_id       uuid NOT NULL → cobertura
  partida_tipo       text NOT NULL  CHECK IN ('factura','contrato')
  factura_id         uuid → factura          ┐ exactamente uno según partida_tipo
  contrato_id        uuid → contrato_compra  ┘
  cantidad           numeric(18,4) NOT NULL > 0   -- en unidad física del instrumento ya con ratio:
                                                  --   FX: USD;  precio: bu o st (lo que cubre el instrumento)
  vigente_desde      date NOT NULL
  vigente_hasta      date                         -- NULL = vigente; exclusiva
  origen             text NOT NULL  CHECK IN ('designacion','reasignacion','migracion')
  novedad_id         uuid → novedad               -- la reasignación que la creó o la cerró
  created_at         timestamptz
  CHECK (vigente_hasta IS NULL OR vigente_hasta > vigente_desde)

hedge.v_asignacion_vigente(fecha)  → función: filas con vigente_desde ≤ fecha < COALESCE(vigente_hasta, ∞)

hedge.novedad (columnas nuevas, solo para tipo 'reasignacion')
  asignacion_origen_id   uuid → asignacion_cobertura  -- la fila que se mueve (total o parcial)
  factura_destino_id     uuid → factura
  contrato_destino_id    uuid → contrato_compra
  cantidad               (ya existe)                   -- cuánto se mueve; NULL = todo lo de la fila origen
  clasificacion_niif9    text CHECK IN ('operativa','redesignacion')
  objetivo_riesgo_nuevo  text (≥ 50, obligatorio si redesignacion)
```

`cobertura.factura_id` y `contrato_id` **no cambian nunca**: son la partida de la designación original. La partida vigente sale de `asignacion_cobertura`.

### 3.2 Validaciones en la base (trigger de la novedad, al crear y al aprobar)

Cada una con su mensaje específico:

1. La partida destino es de la misma empresa.
2. El destino tiene el mismo riesgo:
   - en FX, factura en USD (todas lo son) y cobertura de `USDCOP`;
   - en precio, factura o contrato del mismo `commodity_id`.
3. La cobertura está `aprobada` y `vigente`, y la cantidad a mover no supera lo asignado en la fila origen.
4. La factura destino está `aprobada` y no pagada; el contrato destino está `activo`.
5. No se mueve una asignación cuya factura origen ya está pagada **y** la cobertura ya tiene liquidación (cierre o expiración) en el ledger con fecha ≤ pago. Ese resultado ya se usó en esa factura (depende de la pregunta 3).
6. La suma vigente asignada no supera lo que el instrumento cubre hoy (`cantidad_vigente × ratio / 100`).

**Advertencia, sin bloqueo:** si la factura destino queda cubierta por encima de su `monto_usd`, la pantalla lo avisa y pide confirmación, y `v_alerta` incluye una nueva `sobrecobertura` de factura. La de contratos ya existe y pasa a leer la tabla nueva.

### 3.3 Liquidación e informes

- **Fecha de corte.** Factura pagada → asignación vigente a la `fecha_pago`; por pagar → hoy.
- **Dólar** (`facturas.html`). Resultado atribuido a la factura = resultado de la cobertura × cantidad asignada a esa factura ÷ cantidad que cubre el instrumento. Hoy se atribuye el 100 %; con un forward 1 a 1, el resultado sale igual que ahora.
- **Precio.**
  - Contrato → facturas: se mantiene el reparto por toneladas.
  - Cobertura → contrato: ahora se usa la cantidad asignada en lugar de "todas las coberturas con `contrato_id`".
- **Informe A.** Columna "partida vigente" a la fecha de corte.
- **Informe B (expediente).** Sección nueva "Historial de asignaciones" con estos datos:
  - de qué partida a cuál, cuánto y desde cuándo;
  - quién registró y quién aprobó;
  - motivo y clasificación NIIF 9 (operativa o redesignación).
- **Informe C.** Cada pago muestra la cobertura asignada en su fecha.
- **Coberturas (detalle).** Botón **Reasignar**, que abre el formulario de la novedad, y la lista de asignaciones vigentes.
- **Dashboard.** No cambia: el % cubierto se mide por commodity, no por factura.
- **Alertas.** `sin_partida` pasa a considerar también lo que queda sin asignar (por ejemplo, el 30 % de un forward). Se agrega `sobrecobertura` de factura.

### 3.4 NIIF 9: operativa o redesignación

| | Reasignación operativa | Cambio de partida designada |
|---|---|---|
| Qué es | El destino está dentro de la misma partida designada (p. ej. "primeros USD 2,000,000 de pagos a proveedores de materias primas con vencimiento en marzo de 2027") | El destino está fuera de esa partida |
| Efecto contable | Ninguno: la relación de cobertura sigue | Discontinuación + nueva designación |
| En la app | Solo se mueve la asignación | Además: `status_niif9 = 'discontinuada'` a la fecha, la nueva designación con su `objetivo_riesgo_nuevo` queda en la novedad y la efectividad acumulada se mide desde esa fecha |
| ORI acumulado | Sigue | Queda en ORI hasta que la partida original afecte resultados (o pasa a resultados si ya no se espera); en Lite se registra el monto y la fecha; el asiento lo resuelve contabilidad (Pro lo automatiza) |

**Cómo lo sugiere la app.** La pantalla propone la clasificación y el usuario la confirma.
- Para decidir, guardamos en la cobertura una **ventana de designación** (`designacion_desde`, `designacion_hasta`), que se pide al crearla.
- Si el vencimiento de la factura destino cae dentro de la ventana y es del mismo riesgo, la app propone "operativa".
- Si no, propone "redesignación".
- La clasificación final queda en la novedad y en el expediente.

**Sugerencia de redacción del `objetivo_riesgo`.** Designar contra un **grupo de pagos**, no contra una factura. Por ejemplo:

> "Cubrir el riesgo de tipo de cambio de los primeros USD 2,000,000 de pagos a proveedores de materias primas con vencimiento entre el 01/03/2027 y el 31/03/2027."

Así, mover el forward entre facturas de marzo es operativo y no rompe la relación de cobertura.

El asistente de `coberturas.html` traería una plantilla con monto, tipo de pago y ventana, y la factura inicial sería solo la primera asignación.

### 3.5 Coberturas de precio contra contratos

Sí conviene el mismo mecanismo: la misma tabla con `partida_tipo = 'contrato'`. Casos típicos:
- un contrato que se cancela o se reduce;
- un embarque que pasa de un contrato a otro del mismo commodity.

Las validaciones cambian "factura no pagada" por "contrato activo".

## 4. Migración de las coberturas existentes

1. **Una migración nueva** (número por asignar), con su `.down.sql`, que:
   - crea la tabla, las columnas de la novedad, el tipo `reasignacion` y los triggers;
   - agrega `designacion_desde` y `designacion_hasta` en la cobertura, de momento opcionales.
2. **Relleno.** Por cada cobertura aprobada con `factura_id` o `contrato_id`, una fila con:
   - `cantidad = cantidad × ratio / 100`;
   - `vigente_desde = fecha_inicio`;
   - `origen = 'migracion'`.

   Las que solo tienen `partida_cubierta` (texto) quedan sin asignación, como hoy.
3. **Pantallas:** `facturas.html`, `informes.html`, `coberturas.html`, `novedades.html`, `_novedades.js` y `v_alerta` pasan a leer la tabla.
4. **Prueba** con los datos de prueba restaurados, y después la limpieza 013, que también vacía la tabla nueva.

Como la operación real todavía no empieza, el relleno solo toca datos de prueba. Igual queda escrito para que la migración sea correcta en cualquier base.

## 5. Riesgos

- **Prorrateo.** Hay que fijar un redondeo canónico, igual en JS y en SQL, con la regla "el último se lleva el residuo" para que las partes sumen exacto.
- **Roll-over o cierre parcial.** Si la cantidad vigente baja por debajo de lo asignado, la aprobación de esa novedad debe reducir las asignaciones. Propuesta: de forma proporcional, avisando en pantalla.
- **Rendimiento.** Para leer "vigente a la fecha" se crea un índice `(cobertura_id, vigente_desde)`. El volumen es bajo.

## 6. Lo que no cambia

- El ledger, `valoracion_mtm` y su partición NIIF 9.
- La regla de que nadie aprueba lo propio.
- Los permisos: el consultor solo lee.

## 7. Preguntas para Hermann (antes de construir)

1. ¿Un forward se reparte entre varias facturas a la vez?
2. ¿Se reasigna una parte o siempre el total?
3. ¿Se puede reasignar después de pagada la factura original? Por ejemplo, si la factura se pagó con otros dólares y el forward queda libre.
4. ¿Aplica también a coberturas de precio contra contratos?
5. Hoy una factura aprobada no se puede "anular". ¿Hace falta un estado `anulada` (con aprobación) para los casos de factura anulada o reemplazada, o basta con reasignar la cobertura y dejar la factura como está?
6. ¿Te sirve la ventana de designación (desde/hasta) para que la app sugiera "operativa" o "redesignación", y redactar el `objetivo_riesgo` contra un grupo de pagos?
