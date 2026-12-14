# Manual de usuario en la app: propuesta para aprobación

Fecha: 09/12/2026 · Estado: **aprobada el 13/12/2026 y construida en `ayuda.html`**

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

## C · Sección de ejemplo

Aprobada. El texto vigente está solo en `ayuda.html#coberturas`.

---

## D · Decisiones

Índice y sección de Coberturas aprobados por Hermann el 13/12/2026. Contacto: lista en vivo de administradores, más un texto opcional (`CONTACTO_SOPORTE` en `assets/_config.js`), vacío por ahora.
