# Fase 2 · pruebas en el navegador

Abrir siempre `http://127.0.0.1:5500` (no `localhost`, no doble clic en el archivo). Tener abierta la consola (F12 → Console) y anotar cualquier texto rojo.

Usuarios: **A** = admin (Hermann) · **O** = operador · **C** = consultor.

## 1. Precios como operador (O)

| # | Acción | Esperado | OK |
|---|---|---|---|
| 1.1 | Menú → Precios | Tres tarjetas: Captura de precios, Por aprobar, Histórico. Sin errores en consola | |
| 1.2 | En Captura, fecha = hoy | Una fila por commodity activo con "Último aprobado" y "Ese día = Sin captura" | |
| 1.3 | Escribir en USD/COP un spot ~6 % distinto del último aprobado | El chip de Variación se pinta ámbar/rojo | |
| 1.4 | Escribir un spot normal en Maíz (≤ 5 %) y en Torta | Chip neutro; "Se guardará como …" muestra el número bien leído (probar `1.234,5` y `1234.5`) | |
| 1.5 | "Enviar a aprobación" | La confirmación lista la fila de USD/COP como "fuera de tolerancia". Confirmar | |
| 1.6 | Tras enviar | Aviso verde; las filas pasan a "1 pendiente"; aparecen en Por aprobar con "Capturado por: Tú" y la nota **"Lo aprueba otro usuario"** (sin botón Aprobar) | |
| 1.7 | Editar una captura propia (lápiz), cambiar el spot, guardar | Se actualiza la fila | |
| 1.8 | Eliminar otra captura propia (papelera) | Pide confirmación y desaparece | |
| 1.9 | Histórico: cambiar commodity, periodo y estado | La gráfica y la tabla cambian; paginador si hay > 25 filas | |

## 2. Autoaprobación contra la API (O)

Con la sesión del operador, en la pestaña de HedgeDesk, pegar en la consola:

```js
const s = JSON.parse(localStorage['sb-vmzdfmwvgrqwoglevtqd-auth-token']);
const U = 'https://vmzdfmwvgrqwoglevtqd.supabase.co/rest/v1/';
const h = { apikey: 'sb_publishable_bUwXn3CLAOX3CONI3io-Nw_NTqeqAo9', Authorization: 'Bearer ' + s.access_token,
  'Accept-Profile': 'hedge', 'Content-Profile': 'hedge', 'Content-Type': 'application/json', Prefer: 'return=representation' };
const mias = await (await fetch(U + `precio_mercado?select=id,status&status=eq.pendiente&created_by=eq.${s.user.id}`, { headers: h })).json();
const r = await fetch(U + `precio_mercado?id=eq.${mias[0].id}`, { method: 'PATCH', headers: h, body: JSON.stringify({ status: 'aprobada' }) });
console.log(r.status, await r.text());
```

Esperado: **un error** (400/403 con "No puedes aprobar…" o "permission denied"), nunca `200` con `"status":"aprobada"`. Copiar lo que imprime.

## 3. Aprobar como admin (A)

| # | Acción | Esperado | OK |
|---|---|---|---|
| 3.1 | Salir, entrar como A, Precios | Por aprobar muestra las capturas de O con botones Aprobar y Rechazar; badge de pendientes en el menú | |
| 3.2 | Aprobar la de Maíz | Confirmación → aviso verde; sale de Por aprobar; en Captura Maíz queda "Aprobado" y sus campos bloqueados | |
| 3.3 | Rechazar la de USD/COP con motivo "abc" | No deja (mínimo 5 caracteres). Con un motivo real, se rechaza | |
| 3.4 | Histórico, estado "Rechazados" | Aparece USD/COP con el motivo y "Aprobó / rechazó: Tú" | |
| 3.5 | Capturar de nuevo Maíz del mismo día | No se puede: la fila está bloqueada porque ya hay uno aprobado | |
| 3.6 | Dashboard | El chip de TRM y el MTM usan el precio aprobado de hoy | |

## 4. Maestros

| # | Acción | Rol | Esperado | OK |
|---|---|---|---|---|
| 4.1 | Menú → Más → Maestros | O | Pestañas Commodities, Contrapartes, Contratos, Configuración. Botones de crear/editar visibles; **sin** papelera | |
| 4.2 | Nueva contraparte vacía → Guardar | O | Errores en rojo bajo cada campo obligatorio | |
| 4.3 | Crear contraparte "Prueba S.A.S." tipo proveedor | O | Aparece en la tabla | |
| 4.4 | Nuevo contrato con esa contraparte, maíz, 1.000 t | O | Debajo de la cantidad muestra su equivalencia en bushels (≈ 39,368 bu); guarda | |
| 4.5 | Editar un commodity con coberturas y cambiar su factor | O | Pide confirmación avisando cuántas coberturas lo usan. Cancelar | |
| 4.6 | Configuración | O | Solo lectura, con el aviso "Solo un administrador cambia estos parámetros" | |
| 4.7 | Configuración: banda mínima 130 y máxima 125 | A | No deja guardar: mínima < máxima | |
| 4.8 | Eliminar "Prueba S.A.S." (tiene contrato) | A | Mensaje "No se puede borrar: … tiene registros asociados … Desactívalo en su lugar" | |
| 4.9 | Eliminar el contrato de prueba y luego la contraparte | A | Ambos se eliminan | |

## 5. Consultor (C)

| # | Acción | Esperado | OK |
|---|---|---|---|
| 5.1 | Precios | **No** aparece Captura ni botones Aprobar/Rechazar; Por aprobar sin acciones; sí Histórico | |
| 5.2 | Maestros | Tablas visibles, **ningún** botón de crear, editar ni eliminar | |
| 5.3 | Sin badges de pendientes en el menú | | |

## 6. General

- Cambiar a tema oscuro y claro en Precios y Maestros: todo legible.
- Ventana angosta (< 1180 px): menú en panel, tablas con scroll horizontal.
- Consola sin errores rojos en ninguna prueba.
