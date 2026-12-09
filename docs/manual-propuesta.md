# Manual de usuario en la app: propuesta para aprobación

Fecha: 09/12/2026 · Estado: **por aprobar** (índice + sección de ejemplo "Coberturas")

---

## A · Cómo lo construiría (archivos y decisiones)

| Pieza | Decisión |
|---|---|
| `ayuda.html` (raíz) | El manual completo, escrito como HTML estático: un `<section id="…">` por tema. **Es la única fuente.** No uso un `_manual.js` con el texto adentro: el HTML es más fácil de leer, de corregir y de imprimir. |
| Anclas | Las mismas claves que ya usa el menú: `#dashboard`, `#precios`, `#coberturas`, `#mtm`, `#facturas`, `#novedades`, `#alertas`, `#informes`, `#maestros`, `#usuarios`. También `#primeros-pasos`, `#aprobacion`, `#rutina`, `#tareas-…`, `#conceptos-…`, `#mensajes`, `#glosario` y `#contacto`. |
| Barra superior (`_layout.js`) | Botón **Ayuda** (ícono `ti-help`) junto a la campana. Abre `ayuda.html#<pantalla actual>`. También va en el menú del avatar. |
| "¿Cómo se usa esta pantalla?" | Lo pone `_layout.js` debajo del título de cada pantalla, en un solo lugar. Así ninguna pantalla repite código y ninguna se queda sin enlace. Solo es un enlace. |
| Buscador | Caja "Buscar en el manual" arriba del índice. Mientras escribes, filtra secciones y subsecciones por título y texto, sin distinguir tildes ni mayúsculas ("trm" encuentra "TRM"). Resalta lo encontrado y, si no hay coincidencias, dice "Nada coincide con …". |
| Índice lateral | Fijo a la izquierda en pantallas anchas. Bajo 1180 px pasa a un desplegable "Contenido", igual que el menú. Marca la sección en la que estás. |
| Rol | Arriba, una franja: "Tu rol: Operador — esto puedes hacer: …". Cada paso o tarea limitada lleva una etiqueta: `Operador o administrador`, `Solo administrador` o `Solo administrador general`. El manual muestra todo a todos; las etiquetas solo avisan. |
| Contacto (punto 9) | Sin SQL nuevo. La lista de administradores de HedgeDesk sale en vivo de `usuarios_empresa()`. Se puede agregar un texto fijo de contacto (correo o extensión) en `assets/_config.js` (`CONTACTO_SOPORTE`); si está vacío, no se muestra. |
| Imprimir / PDF | Botón **Imprimir manual**. Imprime en hoja blanca, sin barra, buscador ni índice lateral. Antes del contenido va un índice impreso. Lleva números de página con `@page`, como en los informes, y cada sección grande empieza en página nueva. |
| Pie | "Última actualización: dd/mm/aaaa · Motor `lite-intrinseco-2`". La versión se lee de `VERSION_MOTOR` en `_mtm.js`; la fecha es una constante en `ayuda.html`. |
| Accesibilidad | Un `h1`; `h2` por sección y `h3` por tarea, en orden. Foco visible, saltar al contenido, sin tablas para maquetar. Usable a 768 px. |
| CLAUDE.md | Nueva regla en "Forma de trabajar": cada cambio de pantalla o de regla de negocio actualiza su sección del manual en el mismo commit. |
| SQL | Ninguno. |

**Riesgos.**
- Que el manual se desactualice. Lo mitiga la regla nueva de CLAUDE.md.
- Que un nombre de botón cambie. Por eso los tomo del código y no de memoria.
- La CSP. No agrego nada externo: el manual usa lo mismo que las demás pantallas.

---

## B · Índice del manual

1. **Primeros pasos** `#primeros-pasos`
   1. Entrar a HedgeDesk
   2. Si olvidaste la contraseña
   3. Qué puede hacer cada rol (consultor, operador, administrador, administrador general)
   4. Moverte por el menú (píldoras, "Más" y el menú en pantallas pequeñas)
   5. La campana de alertas
   6. Tema claro u oscuro
   7. Salir
2. **Cómo funciona la aprobación** `#aprobacion`
   1. Quien captura no aprueba: por qué
   2. Los estados: pendiente, aprobada, rechazada, cerrada, anulada
   3. Qué pasa mientras algo está pendiente
   4. Qué se aprueba y qué no (maestros y contratos no pasan por aprobación)
3. **La rutina diaria** (lista de verificación) `#rutina`
4. **Pantalla por pantalla**
   1. Dashboard `#dashboard`
   2. Precios `#precios`
   3. Coberturas `#coberturas` ← *sección de ejemplo, abajo*
   4. MTM `#mtm`
   5. Facturas `#facturas`
   6. Novedades `#novedades`
   7. Alertas `#alertas`
   8. Informes `#informes`
   9. Maestros `#maestros`
   10. Usuarios `#usuarios`
5. **Tareas frecuentes, paso a paso**
   1. Registrar una cobertura (con el objetivo NIIF 9 y la ventana de designación) `#tarea-cobertura`
   2. Hacer un roll-over `#tarea-rollover`
   3. Cerrar una cobertura antes del vencimiento `#tarea-cierre`
   4. Registrar un margin call `#tarea-margin`
   5. Reasignar una cobertura a otra factura: total o parcial, operativa o redesignación `#tarea-reasignar`
   6. Pagar una factura indicando lo usado de cada cobertura `#tarea-pago`
   7. Anular una factura `#tarea-anular`
   8. Corregir un error ya aprobado `#tarea-corregir`
   9. Sacar los 3 informes `#tarea-informes`
6. **Conceptos en lenguaje sencillo** (cada uno con un ejemplo de la app)
   1. MTM y valor intrínseco `#c-mtm`
   2. Long y Short para un importador `#c-long-short`
   3. De centavos por bushel a dólares `#c-unidades`
   4. Efectividad acumulada y cómo calcularla (dollar-offset) `#c-efectividad`
   5. ORI, parte inefectiva y "a resultados" según el tipo de cobertura `#c-ori`
   6. La banda 80–125: una alerta interna `#c-banda`
   7. Qué significa "Preliminar" `#c-preliminar`
7. **Mensajes frecuentes y qué hacer** `#mensajes` (tabla: mensaje tal como sale en pantalla · qué significa · qué hacer)
8. **Glosario** `#glosario`
9. **A quién acudir** `#contacto`

Pie: última actualización y versión del motor.

---

## C · Sección de ejemplo: Coberturas

> Así se vería el texto dentro de `ayuda.html`. Las etiquetas de rol van entre corchetes, por ejemplo **[Operador o administrador]**, y en la app se ven como una pastilla de color.

### Coberturas

**Para qué sirve.** Aquí se registran los instrumentos que contrata la empresa para protegerse del precio del maíz, la soya y la torta de soya, o del dólar. Cada cobertura queda ligada a lo que protege: un contrato de compra, una factura en dólares u otra partida. Desde aquí también se aprueban las coberturas nuevas y se piden los cambios: roll-over, cierre o reasignación.

#### Qué ves en la pantalla

- **Cuatro tarjetas arriba:**
  - **Coberturas vigentes:** cuántas hay abiertas, de cuántos commodities y con cuántas contrapartes.
  - **MTM intrínseco hoy:** cuánto ganan (verde) o pierden (rojo) hoy todas las coberturas vigentes, en dólares. Si dice *Preliminar*, algún precio no es de hoy (ver [Qué significa "Preliminar"](#c-preliminar)).
  - **Vencen en 30 días:** en rojo si alguna vence en 15 días o menos; en ámbar si vence en 30 días o menos.
  - **Por aprobar:** coberturas y novedades que esperan a un segundo usuario.
- **Por aprobar:** la lista de lo pendiente. Si lo registraste tú, verás *Lo aprueba otro usuario*.
- **Coberturas:** el listado completo. Columnas: Código, Commodity, Instrumento, Cubre, Strike, Vence, Contraparte, MTM USD y Estado.
  - **Cubre** es la cantidad de la partida por el ratio de cobertura. Ejemplo: 50.000 bu al 80 % cubre 40.000 bu.
  - Para encontrar una cobertura, escribe en **Buscar cobertura** un código, una contraparte, un contrato o un número de ticket. También puedes filtrar por **Estado** (Vigentes, Pendientes, Cerradas, Rechazadas, Todas), **Instrumento** y **Commodity**.
  - Haz clic en una fila para abrir su ficha.

#### La ficha de una cobertura

Al abrir una cobertura ves:

- **Instrumento:** estado, commodity, contraparte, cantidad × ratio, strike y vencimiento, con los días que faltan.
- **Partida y valoración:** el riesgo cubierto, la **Partida designada**, la **Ventana** de designación, quién la registró y quién la aprobó, y el **MTM hoy**.
- **Designación NIIF 9:** el tipo de cobertura y el objetivo de riesgo, tal como se aprobaron.
- **Asignación a facturas y contratos:**
  - a qué factura o contrato está atribuida hoy la cobertura, y desde cuándo;
  - en facturas pagadas, cuánto se **usó en el pago**;
  - las filas en gris son historia: asignaciones que ya se movieron;
  - al pie dice cuánto queda **sin asignar**.
- **Ledger de transacciones:** apertura, cierres, roll-overs y margin calls, con el resultado realizado. No se edita: se corrige con una novedad.
- **Novedades:** los cambios pedidos sobre esta cobertura y su estado.

Botones al pie, según el estado y tu rol:

| Botón | Para qué | Quién |
|---|---|---|
| **Roll-over** | Cerrar la pata vigente y abrir otra con nuevo strike y vencimiento | [Operador o administrador] |
| **Cerrar posición** | Cierre anticipado, ejercicio o expiración, total o parcial | [Operador o administrador] |
| **Reasignar** | Pasar toda o parte de la cobertura a otra factura o contrato, o liberarla | [Operador o administrador] |
| **Otra novedad** | Margin call, corrección u otra nota (abre Novedades) | [Operador o administrador] |
| **Editar** / **Eliminar** | Solo mientras la cobertura está pendiente y la registraste tú | [Operador o administrador] |
| **Aprobar** / **Rechazar** | Solo si está pendiente y la registró otro usuario | [Operador o administrador] |

Ninguno de estos botones cambia la cobertura al instante: todos crean un registro **pendiente** que otro usuario aprueba (ver [Cómo funciona la aprobación](#aprobacion)).

#### Registrar una cobertura nueva **[Operador o administrador]**

1. Pulsa **Nueva cobertura**. Se abre un asistente de 4 pasos: *Qué se cubre → Instrumento → Designación NIIF 9 → Soporte y resumen*. Avanza con **Siguiente** y vuelve con **Anterior**.
2. **Qué se cubre.**
   - En **Riesgo que se cubre** elige *Precio del commodity* o *Tasa de cambio*.
   - Elige el **Commodity** (en dólar es *Dólar USD/COP (TRM)*).
   - En **Partida cubierta** elige *Contrato de compra*, *Factura en USD* u *Otra partida*.
   - Si es contrato o factura, escógelo de la lista. Si es otra partida, descríbela en **Describe la partida cubierta**.
3. **Instrumento.**
   - Elige el **Instrumento**, la **Contraparte** y la **Posición**: *Long · comprado* si te proteges de que el precio o el dólar **suban**, que es lo normal para un importador.
   - Digita la **Cantidad de la partida**. La app sugiere la cantidad del contrato o de la factura y avisa si ya hay otras coberturas sobre ella (*Ya cubierto: …*).
   - Digita el **Ratio de cobertura %**.
   - Digita el **Strike**. En un forward de dólar se llama **Tasa pactada**. En un collar son dos: **Strike put (vendida)** y **Strike call (comprada)**.
   - Completa la **Prima USD** (solo opciones y collares), el **Contrato futuro** (por ejemplo ZCK27), las fechas de contratación, inicio y vencimiento, y el **Número de ticket / confirmación**.
4. **Designación NIIF 9.**
   - Elige el **Tipo de cobertura NIIF 9**: *Flujo de efectivo*, *Valor razonable* o *No designada (económica)*. Si no sabes cuál, pregúntale a contabilidad; en compras futuras suele ser flujo de efectivo.
   - Escribe el **Objetivo y estrategia de gestión del riesgo**: mínimo 50 caracteres. El contador debajo te dice cuántos llevas. Es la designación formal y queda en el expediente para auditoría.
   - Pulsa **Usar plantilla (grupo de pagos, prórroga y anticipo)**: arma el texto con los datos que ya digitaste. Revísalo y ajústalo. Si quedan datos entre corchetes, como *[desde]*, la app no te deja avanzar.
   - Llena la **Ventana de designación desde / hasta**: el período de pagos o entregas que cubre. Recomendado: un trimestre. Con ella la app sabe si una reasignación posterior es *operativa* o una *redesignación*.
   - Si quieres, agrega **Notas internas**.
5. **Soporte y resumen.**
   - Adjunta el archivo en **Soporte (confirmación del banco o broker)**: PDF, PNG o JPG de máximo 10 MB.
   - Revisa el resumen y pulsa **Enviar a aprobación**.
6. La cobertura queda **pendiente**. Otro operador o administrador la revisa en *Por aprobar*. Al aprobarla, la base registra la apertura en el ledger y la asigna a su partida.

**Ejemplo de objetivo con ventana** (dólar, un trimestre):

> Cubrir el riesgo de tipo de cambio USD/COP de los primeros USD 1,000,000 de pagos a proveedores de materia prima con vencimiento entre el 01/01/2027 y el 31/03/2027, mediante Forward de divisa (NDF) comprado con Banco de Bogotá, como cobertura de flujo de efectivo. La tesorería puede prorrogar o anticipar el instrumento, o asignarlo a otra factura o contrato del mismo grupo, para alinearlo con la fecha real de pago o entrega, sin que eso termine la relación de cobertura. La efectividad se mide por compensación de flujos (dollar-offset) acumulada desde la designación.
>
> Ventana: 01/01/2027 – 31/03/2027.

Por qué así: designar contra "los primeros USD 1,000,000 de pagos del trimestre", y no contra una sola factura, deja mover el forward entre facturas de ese trimestre como un cambio **operativo**, sin romper la designación. Pídele al contador que valide la redacción la primera vez.

#### Aprobar o rechazar una cobertura **[Operador o administrador]**

1. En **Por aprobar**, abre la cobertura con su código y revisa los datos y el soporte (**Ver soporte**).
2. Pulsa **Aprobar**. O pulsa **Rechazar** y escribe el **Motivo del rechazo** (mínimo 5 caracteres; quien la registró lo verá).
3. No puedes aprobar lo que tú registraste. Si lo intentas por otra vía, la base responde: *No puedes aprobar ni rechazar un registro que tú mismo creaste.*

#### Cómo se calcula el MTM que ves aquí

Es el **valor intrínseco**: cuánto valdría la cobertura si se liquidara hoy al último precio aprobado, sin valor tiempo. Ejemplo con soya Long:

- Strike 1.342 ¢/bu, precio de hoy 1.358,50 ¢/bu → diferencia 16,5 ¢/bu = 0,165 USD/bu.
- Cantidad 50.000 bu al 80 % → 40.000 bu cubiertos.
- MTM = 0,165 × 40.000 = **USD 6.600** (ganancia, en verde).

Más detalle en [MTM y valor intrínseco](#c-mtm) y [De centavos por bushel a dólares](#c-unidades).

#### Lo que hace cada rol aquí

- **Consultor:** ve todo (listado, fichas, ledger, asignaciones, MTM); no ve botones de cambio.
- **Operador y administrador:** registran coberturas y novedades, y aprueban o rechazan lo que registró otro usuario.

#### Problemas comunes

| Si ves… | Qué pasa | Qué hacer |
|---|---|---|
| *El objetivo de riesgo (designación NIIF 9) debe tener al menos 50 caracteres.* | El objetivo es muy corto | Complétalo o usa la plantilla |
| *La plantilla todavía tiene datos por completar entre corchetes.* | Quedó un *[desde]*, *[hasta]*, *[cantidad]* o *[contraparte]* | Llena esos datos en el asistente y vuelve a usar la plantilla, o edita el texto |
| *En un collar, el strike de la call (comprada) debe ser mayor que el de la put (vendida)…* | Strikes invertidos | Revisa cuál es la put y cuál la call |
| *La ventana de designación termina antes de empezar.* | La fecha "hasta" es anterior a "desde" | Corrige las fechas |
| MTM con *Preliminar* | Falta el precio o la TRM aprobados de hoy | Que alguien capture los precios del día y otro los apruebe (ver [La rutina diaria](#rutina)) |
| *Sin precio aprobado de …* en la columna MTM | No hay ningún precio aprobado de ese commodity en los últimos 120 días | Captura y aprueba el precio en Precios |

---

## D · Lo que necesito que decidas

1. ¿El índice cubre lo que esperas? ¿Algo sobra o falta?
2. ¿El tono y el nivel de detalle de la sección Coberturas son los adecuados?
3. Contacto: ¿agrego un texto fijo (correo o extensión del administrador) en `_config.js`, o basta con la lista en vivo de administradores?
