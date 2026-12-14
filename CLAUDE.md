# HedgeDesk Lite — CLAUDE.md

Contexto permanente del proyecto. Léelo completo antes de cualquier tarea.

## Qué es

App web para administrar coberturas de commodities (maíz, soya en frijol, torta de soya) y de FX USD/COP en Santa Anita Nápoles S.A.S. (Colombia). Dueño funcional: Hermann Gómez López, Gerencia de Tesorería. Hasta 5 usuarios simultáneos, 3 roles.

Objetivo de negocio: registrar los instrumentos de cobertura contratados, contrastarlos contra la factura en dólares o el contrato de commodity que cubren, y consultar la liquidación de cada caso con precios del día.

Patrón central: **varios capturan → otro aprueba → los datos aprobados alimentan MTM, alertas e informes.** Cada usuario solo ve lo de su empresa, garantizado en Postgres.

Esta es la versión **Lite**. Después de probarla en operación real se evolucionará a **Pro** (Black-Scholes, simulador de escenarios, conciliación, márgenes, paquete NIIF 9 formal). Toda decisión de hoy debe dejar ese camino abierto: nada de atajos que obliguen a reescribir el esquema.

## Stack — no cambiar sin preguntar

| Capa | Tecnología |
|---|---|
| Frontend | HTML + JavaScript vanilla, un `.html` por pantalla, ES modules |
| Cliente BD | `https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2/+esm` |
| Iconos / fuente | Tabler Icons webfont por CDN · Inter (Google Fonts) |
| Base de datos | Supabase (PostgreSQL) con Row Level Security |
| Auth | Supabase Auth (email + contraseña, invitaciones, recuperación) |
| Deploy | Vercel estático conectado a GitHub, sin build step |
| PDF | `window.print()` + `@media print`, sin librerías |

Sin React, sin npm, sin bundler, sin backend propio. Costo de infraestructura $0: restricción dura.

## División del trabajo

- **Hermann corre todo el SQL** en el SQL Editor de Supabase. Tú escribes los archivos en `supabase/migrations/NNN_descripcion.sql`, cada uno con su reversa `NNN_descripcion.down.sql`. Nunca asumas que un SQL ya se corrió: pregúntale y pídele el resultado de los checks.
- **Tú construyes el frontend** y lo verificas en el navegador.
- **Hermann hace el deploy** en Vercel (tú dejas `vercel.json` y el README listos).

## Estructura

```
hedgedesk-lite/
├── CLAUDE.md
├── README.md
├── supabase/migrations/      ← SQL numerado + .down.sql
├── supabase/checks/          ← consultas de verificación de solo lectura
├── assets/_styles.css        ← variables de color y componentes base
├── assets/_supabase.js       ← cliente, sesión, guardias de rol, formateadores
├── assets/_layout.js         ← barra superior compartida (inyectada)
├── assets/_tema.js           ← tema claro/oscuro (script clásico en <head>)
├── assets/_mtm.js            ← motor de valoración (funciones puras)
├── tests/mtm.test.html       ← pruebas del motor en el navegador
├── index.html                ← login
├── dashboard.html  precios.html  coberturas.html  mtm.html
├── facturas.html   novedades.html  alertas.html  informes.html
├── maestros.html   usuarios.html   ayuda.html (manual de usuario, única fuente)
└── vercel.json
```

## Modelo de datos

**Plataforma compartida.** El proyecto Supabase aloja varias herramientas, cada una en su esquema (`ppto`, `hedge`, …). HedgeDesk vive en el esquema **`hedge`**; nunca escribe en `public` ni en los esquemas de otras herramientas. La identidad es común y vive en `core` (no se modifica desde HedgeDesk):
- `core.empresa` (tenant), `core.perfil` (espejo de `auth.users`, lo crea el trigger `core_on_auth_user_created`), `core.acceso_app` (rol por app: `hedge` → `admin`, `operador`, `consultor`), `core.app`, `core.auditoria`.
- `core.mi_rol('hedge')` devuelve el rol vigente; el administrador general (`es_superadmin`) es `admin` en todas las apps. `core.asignar_acceso`, `core.quitar_acceso` y `core.activar_usuario` solo los usa el administrador general (o SQL directo). `core.fn_acceso_guard` impide cambiar los propios permisos.

Tenant: `empresa_id` → `core.empresa`. Las tablas padre lo llevan; los hijos heredan alcance por FK + `EXISTS` contra el padre, sin duplicar el campo salvo que simplifique mucho una política. `created_by` y `approved_by` → `core.perfil`.

- Configuración: `hedge.config` (por empresa: banda de efectividad, días de alerta, tolerancia de variación)
- Maestros: `hedge.commodity`, `hedge.contraparte`
- Operación: `hedge.contrato_compra`, `hedge.factura`, `hedge.precio_mercado`, `hedge.cobertura`, `hedge.novedad`
- Auditoría inmutable: `hedge.transaccion_derivado`, `hedge.valoracion_mtm`; además las tablas editables registran en `core.auditoria` con `core.fn_auditar`
- Cliente JS: `createClient(url, key, { db: { schema: 'hedge' } })`; lo de plataforma con `supabase.schema('core').rpc(...)`. `hedge` debe estar en Settings → API → Exposed schemas.

Si Hermann comparte el `hedgedesk_schema.sql` existente, audítalo contra este archivo antes de escribir migraciones nuevas. Versiones anteriores listaban 9 tablas sin `factura` ni `novedad`; los módulos las necesitan.

Tipos: UUID como PK, `NUMERIC` para dinero y cantidades (nunca FLOAT), `TIMESTAMPTZ` para eventos, `DATE` para fechas valor. Zona horaria de negocio: `America/Bogota`.

`commodity` guarda explícitamente dos sistemas de unidades: `unidad_fisica` (la del instrumento y de la cantidad cubierta: bu, st, USD), `unidad_cotizacion` (cUSD/bu, USD/st, COP/USD), `factor_a_usd` (0.01 para centavos; 1 para USD/st; NULL en divisa, que usa la TRM), `unidad_comercial` (la de contratos y facturas: t métrica) y `factor_comercial_a_fisica` (maíz 39.3680 bu/t, soya 36.7437 bu/t, torta 1.10231 st/t). Torta de soya (ZM, CBOT) cotiza en USD por tonelada corta; soya (ZS) y maíz (ZC) en centavos por bushel. El FX USD/COP es una fila de `commodity` con `tipo='divisa'` y código `USDCOP`; la TRM del día es su `precio_spot`. El motor nunca asume unidades.

Diseño completo y decisiones aprobadas: `docs/fase0-diseno.md`.

## Seguridad — la regla más importante

**Toda la seguridad vive en Postgres. Ocultar botones en JS es solo comodidad visual.** La `anon key` es pública por diseño; sin RLS cualquiera lee, inserta y borra desde la consola del navegador.

1. RLS activado en todas las tablas. Eliminar políticas permisivas heredadas: las políticas se combinan con OR y una sola `USING (true)` para `public` deja todo abierto.
   ```sql
   SELECT tablename, policyname, cmd, roles FROM pg_policies WHERE schemaname='public';
   ```
2. Funciones `SECURITY DEFINER` con `SET search_path = ''` y nombres calificados: `hedge.mi_empresa_id()`, `hedge.mi_rol()`, `hedge.es_admin()`, `hedge.es_operador_o_admin()`, `hedge.es_sql_directo()`. Envuelven a `core`. `hedge.mi_empresa_id()` es NULL si el usuario no tiene acceso `hedge` activo: estar en la plataforma no da acceso a HedgeDesk.
3. Acceso total en HedgeDesk solo con rol `admin` de la app `hedge`. Perfil inactivo, sin empresa o sin acceso `hedge` no ve nada.
4. `GRANT` explícitos a `authenticated`. RLS decide filas; GRANT decide si se toca la tabla. Sin GRANT el error es `permission denied for table` y no menciona RLS.
5. `transaccion_derivado` y `valoracion_mtm`: sin políticas ni GRANT de UPDATE/DELETE. Correcciones se hacen con una `novedad` aprobada que inserta un registro compensatorio, nunca editando el original.
6. Usuarios y roles: los gestiona el administrador general con las funciones de `core`. Nadie cambia sus propios permisos (`core.fn_acceso_guard` y `core.fn_perfil_guard`); la UI deshabilita además la fila propia.
7. `anon` no tiene USAGE sobre el esquema `hedge` ni GRANT sobre ninguna tabla.

## Flujo de aprobación (forzado por triggers)

- Todo registro sujeto a aprobación entra como `pendiente` con `created_by = auth.uid()`, sin importar lo que mande el cliente.
- Solo `admin` y `operador` cambian estado, y **nunca sobre algo que ellos mismos crearon**. Se valida en el trigger y en la política; la UI solo lo refleja.
- Estados de novedad: `pendiente → aprobada | rechazada → cerrada`. Rechazo exige motivo.
- Índices únicos parciales (`WHERE status = 'aprobada'`) cuando varias capturas pendientes del mismo dato son legítimas. **Un índice parcial no sirve para `ON CONFLICT`**: usa `insert` / `update` explícitos, nunca `upsert` sobre esas columnas.

## Reglas de negocio

- `cobertura.objetivo_riesgo`: mínimo 50 caracteres (CHECK en BD). Es la designación NIIF 9 y debe existir desde el inicio. La UI muestra contador y bloquea el envío.
- `precio_mercado`: índice único **parcial** `(commodity_id, fecha) WHERE status='aprobada'`; varias capturas pendientes son legítimas. Variación > `empresa.variacion_precio_max_pct` (5%) vs el último precio aprobado → la UI advierte y pide confirmación.
- Pasan por aprobación: `cobertura`, `novedad`, `precio_mercado`, `factura`. Maestros y `contrato_compra` los escriben operador y admin directamente. El ledger `transaccion_derivado` solo lo escriben los triggers de aprobación.
- Convención de signo (importador): `posicion='Long'` = comprado. En FX se refiere al USD: comprar dólares forward es Long. El collar comprador es `Long`: call comprada (`strike_2`) + put vendida (`strike`). `cantidad` es la de la partida cubierta; el instrumento cubre `cantidad × ratio / 100`.
- `mtm.html` puede mostrar MTM con precios pendientes rotulado "preliminar"; guardar exige precios aprobados del día (el trigger lo verifica y copia los insumos desde la fuente).
- Roll-over: cierre de la posición vigente + apertura de la nueva en una sola función SQL (`rpc`), atómica. Nunca dos llamadas sueltas desde JS.
- Una cobertura puede cubrir una factura en USD o un contrato de commodity. La pantalla de liquidación contrasta: monto/cantidad cubierta vs instrumento, resultado del instrumento, costo neto efectivo.
- Una sola ruta de escritura por entidad. Si dos pantallas crean el mismo tipo de registro, llaman la misma función.
- Creación idempotente donde aplique.
- El sistema no decide en silencio: muestra, sugiere y pide confirmación.
- Errores específicos: qué fila, qué campo, qué se esperaba. Nunca "0 filas procesadas".
- Si un dato no aparece, la UI distingue "no existe" de "no tienes alcance para verlo" cuando sea posible.

## Motor MTM (Lite: valor intrínseco / lineal)

Vive en `assets/_mtm.js` como funciones puras, detrás de una interfaz `valorar(posicion, mercado)` para enchufar Black-Scholes en Pro. El mismo código alimenta pantalla, guardado e informes.

```
delta_cot = Long ? spot − strike : strike − spot          (en unidad de cotización)
delta_usd = delta_cot × factor_a_usd                      (centavos→USD = 0.01; COP/USD ver FX)
mtm_usd   = delta_usd × cantidad_fisica × ratio_cobertura_pct / 100
mtm_cop   = mtm_usd × TRM del día
efectividad = |Δ acumulado instrumento| / |Δ acumulado partida| × 100, desde la designación, > 0
flujo_efectivo:   ori_usd = efectividad ≤ 100 ? mtm_usd : round2(mtm_usd × 100 / efectividad)   ("lower of")
valor_razonable,
no_designada:     ori_usd = 0                                (todo el MTM a resultados)
inef_usd  = mtm_usd − ori_usd     (rótulo "inefectiva" en flujo; "a resultados" en los otros dos)
en_rango  = umbral_min ≤ efectividad ≤ umbral_max            (solo alerta interna, de hedge.config; no calcula)
```

- FX forward: el diferencial sale en COP por USD; `mtm_cop = (strike − spot) × nocional_usd` (Short), `mtm_usd = mtm_cop / TRM`.
- Opciones y collares en Lite: payoff intrínseco por pata (call comprada o put comprada; collar comprador = call comprada + put vendida; `Short` invierte el signo). La UI lo rotula "valor intrínseco, sin valor tiempo", también para FX (sin puntos forward ni descuento).
- Redondeo canónico (igual en `_mtm.js` y en `fn_resultado_intrinseco` de SQL, que verifica cada guardado): agrícola `mtm_usd = round2(delta × factor × cantidad × ratio/100)`, `mtm_cop = round2(mtm_usd × TRM)`; divisa `mtm_cop = round2(delta × nocional × ratio/100)`, `mtm_usd = round2(mtm_cop / TRM)`.
- La banda 80–125 es una **banda interna de alerta** configurable (viene de la NIC 39; NIIF 9 no fija rango): marca `en_rango` y la alerta, pero no interviene en la partición y no impide guardar. `efectividad_pct` en Lite la digita el operador (dollar-offset acumulado desde la designación). La partición vive en `particionNiif9` (`_mtm.js`) y en `hedge.fn_particion_niif9` (migración 012), que usa el trigger; `valoracion_mtm.regla_particion` dice con qué regla se guardó cada fila (`nic39-banda` = anterior a la 012, `niif9-lower-of` = vigente).
- Guardar la valoración del día inserta en `valoracion_mtm` con `metodo_calculo = 'intrinseco'`. Si ya existe para esa fecha y posición, no se sobrescribe: se avisa.

Casos de prueba obligatorios en `tests/mtm.test.html` (deben cuadrar exacto):
1. Soya Long, strike 1342 ¢/bu, spot 1358.50 ¢/bu, 50,000 bu, ratio 80% → delta 16.5 ¢ → **mtm_usd = 6,600**
2. FX Short, strike 4,190, spot 4,185, nocional USD 2,100,000, ratio 100% → **mtm_cop = 10,500,000**, mtm_usd = 10,500,000 / 4,185 ≈ **2,508.96**
3. Partición NIIF 9 con mtm_usd 10,000 (reemplaza el caso NIC 39 de 78,300 / 21,700): flujo 78.3 % → **ori 10,000, inef 0**; flujo 100 % → **10,000 / 0**; flujo 110 % → **9,090.91 / 909.09**; flujo 130 % → **7,692.31 / 2,307.69**; flujo −10,000 a 125 % → **−8,000 / −2,000**; valor razonable 95 % → **ori 0, a resultados 10,000**; efectividad 0 → **rechazada**
4. Put comprada strike 480, spot 500 → intrínseco 0; spot 460 → delta 20 ¢/bu

## Límites de Supabase

- Consultas sin `.range()` se cortan en 1,000 filas **sin error**. Toda lectura que pueda crecer pagina en bucle.
- Con RLS activo, "no hay datos" puede ser RLS funcionando: los diagnósticos se corren en el SQL Editor.

## Diseño de interfaz

`assets/_styles.css`:
```
--navy #0A2342  --blue #1464A0  --teal #0D9A8A  --amber #E8A020
--red  #C0392B  --gray #F4F7FA  --text #1A1A1A  --muted #5F5E5A
```
- Decisión de Hermann (07/12/2026): estilo de tarjetas redondeadas sobre un marco, con **menú superior en píldoras** en lugar de sidebar. Barra superior: logo, píldoras de las pantallas principales (badges de pendientes) + "Más" para el resto, chip de TRM del día, botón de tema, campana de alertas y avatar con usuario, rol y salir. Bajo 1180px las píldoras pasan a un panel con botón de menú. "Usuarios" solo para el administrador general (`core.es_superadmin()`), porque solo él asigna accesos.
- Dos temas, claro y oscuro: sigue al sistema y se puede fijar con el botón (se guarda en `localStorage`). Siempre con la paleta de abajo; los colores por tema son tokens `--c-*` en `_styles.css`. Ningún color fijo en las pantallas: usa los tokens.
- Movimiento (pedido de Hermann: "clave"): entrada escalonada de tarjetas (`.aparecer` con `--i`), esqueletos mientras carga (`.esqueleto`), cifras que cuentan hasta su valor y terminan en el texto exacto, barras que crecen, medidor y minigráficas que se trazan, menús que se despliegan y cambio de tema con transición de colores. Discreto y rápido (≤ 1.4 s); todo se apaga con `prefers-reduced-motion`.
- Dashboard: exposición total USD, % cubierto, P&L MTM del día, coberturas fuera de rango NIIF 9; tabla de posiciones con filtro por instrumento; exposición por commodity (barras CSS); alertas del día.
- MTM verde si > 0, rojo si < 0. Días al vencimiento: rojo ≤ 15, ámbar ≤ 30.
- Consultor: ninguna acción de escritura visible.
- Formatos: USD `$1,234,567`, COP `$1.234.567.890`, fechas `dd/mm/aaaa`.
- Español, sentence case, errores que dicen qué pasó y qué hacer.
- Accesible: labels en todos los inputs, foco visible, contraste AA, usable a 1280px y en tablet.

## Forma de trabajar

1. **Diseño antes que código.** Al iniciar cada fase, plan corto (archivos, decisiones, riesgos) y espera el visto bueno de Hermann.
2. **Un cambio a la vez.** Termina, verifica, commit, y solo entonces sigue.
3. **Solo lectura antes de cualquier escritura** sobre datos reales.
4. **Verifica en el navegador**: login con los 3 roles, consola sin errores, red sin 4xx/5xx inesperados. Si tienes navegador disponible, úsalo; si no, dale a Hermann la lista exacta de qué probar.
5. Commits pequeños en español: `feat(mtm): ...`, `fix(rls): ...`.
6. Si una petición choca con este archivo, pregunta antes de decidir.
7. Al cerrar cada sesión, actualiza "Estado actual".
8. **El manual va con el código.** Cada cambio de pantalla o de regla de negocio actualiza su sección de `ayuda.html` (y la constante `ACTUALIZADO`) en el mismo commit. El texto vive solo ahí: las pantallas enlazan a `ayuda.html#<id de la pantalla>` y nunca lo copian.

## Fases

| Fase | Entregable | Hecho cuando |
|---|---|---|
| 0 | Auditoría del esquema + migraciones (tablas, funciones, RLS, triggers, grants, seed) + checks | Hermann corre el SQL y los checks pasan, incluida lectura anónima = 0 filas |
| 1 | `_styles.css`, `_supabase.js`, `_layout.js`, `_mtm.js` + pruebas, `index.html` | Login con 3 roles; las 4 pruebas del motor pasan |
| 2 | `maestros.html`, `precios.html` | CRUD con validaciones; variación > 5% advierte |
| 3 | `coberturas.html` (wizard + transacciones + soportes en Storage) | `objetivo_riesgo` < 50 bloquea; roll-over atómico |
| 4 | `mtm.html` | Valoración diaria sin duplicar; totales USD/COP |
| 5 | `facturas.html` (liquidación vs cobertura), `novedades.html` | Nadie aprueba lo propio, probado contra la API |
| 6 | `alertas.html` (vistas SQL), `dashboard.html` | Carga < 2 s con el seed |
| 7 | `informes.html` (3 imprimibles), `usuarios.html` | Admin no puede editarse a sí mismo |
| 8 | `vercel.json`, README de despliegue, prueba de seguridad final | Reporte de seguridad completo |

## Prueba de seguridad final (obligatoria antes de producción)

Desde la consola del navegador con la anon key, sin sesión y luego con cada rol: leer cada tabla, insertar, aprobar una novedad propia, actualizar y borrar en `valoracion_mtm`. Documentar esperado vs obtenido en `supabase/checks/security_report.md`.

## Camino a Pro (no construir, no bloquear)

- `valorar()` intercambiable por Black-Scholes; `metodo_calculo` ya en `valoracion_mtm`.
- Tablas futuras: `escenario_simulacion`, `margin_call`, `conciliacion`, `bitacora_decision`.
- Si Pro cambia de frontend, la BD y las funciones SQL se reutilizan.

## Estado actual

- 26/11/2026 · Supabase inspeccionado con `supabase/checks/00_inventario.sql`, `00b`, `00c` y `00d` (solo lectura): Postgres 17.12, `public` vacío, plataforma `core` + herramienta `ppto` ya instaladas, app `hedge` ya registrada en `core.app` con roles `admin, operador, consultor`, una empresa (Santa Anita Nápoles, NIT por definir en core) y un usuario: Hermann, administrador general (por eso es `admin` en hedge sin fila en `acceso_app`).
- Decisión de Hermann: HedgeDesk vive en el esquema `hedge` de la plataforma compartida y usa la identidad de `core` (`docs/fase0-diseno.md` §6).
- Migraciones `001_hedge_base` a `008_hedge_seed` reescritas para `hedge`, con sus `.down.sql`, `supabase/seed_usuarios.sql` y checks `00e`, `01`–`08`. Las versiones para `public` se retiraron sin haberse ejecutado.
- 07/12/2026 · Hermann corrió el prevuelo `00e` (18/18 ok) y las migraciones 001 a 008 en Supabase, sin errores. Checks pasados: 01 (RLS en las 10 tablas), 02 (ninguna política abierta), 03 (anon sin nada), 04 (todas con search_path), 05 (9 casos del motor cuadran) y 06 (conteos y MTM del seed exactos).
- `hedge` agregado en Exposed schemas (junto a `public`, `graphql_public`, `ppto`, `core`). Check 07 pasado: con la publishable key y sin sesión, las 11 lecturas, el INSERT y el RPC dan `401 permission denied for schema hedge`.
- Usuarios de prueba creados en Auth: `hermanng+operador@…` (operador) y `hermanng+consultor@…` (consultor); Hermann es admin por ser administrador general. Check 08 pasado: los 3 activos en Santa Anita Nápoles.
- **Fase 0 cerrada el 07/12/2026.**
- Fase 1 (aprobada el 07/12/2026) construida: `_config.js` (URL + publishable key), `_styles.css`, `_supabase.js`, `_layout.js`, `_mtm.js` (decimal exacto con BigInt, redondeo mitad lejos de cero como Postgres), `tests/mtm.test.html` (17 casos, 32 comprobaciones, todas cuadran), `index.html` (login, recuperar y definir contraseña) y `dashboard.html`. Servidor local: `.claude/launch.json` → `http://127.0.0.1:5500`.
- Verificado en el navegador: pruebas del motor en verde, sin sesión el dashboard vuelve al login, credenciales malas dan mensaje claro, consola limpia. - Rediseño (07/12/2026, a pedido de Hermann): menú en píldoras, temas claro/oscuro y `dashboard.html` con datos reales adelantado de la fase 6 (MTM del día con `_mtm.js`, exposición y % cubierto estimados a precio spot, precios con variación, transacciones recientes del ledger, medidor de cobertura, alertas calculadas en el navegador y tabla de posiciones con filtro). En la fase 6 las alertas pasan a vistas SQL. Exposición en USD = contratos de commodities a spot + facturas por pagar sin contrato; el medidor promedia cobertura de precio y de dólar. Probado como admin en ambos temas, a 1440px y angosto, consola limpia. Login probado con los 3 roles (admin, operador, consultor): cada uno ve su rol, los mismos datos de su empresa, los pendientes solo admin/operador, "Usuarios" solo el administrador general; Salir funciona; consola limpia.
- **Fase 1 cerrada el 07/12/2026.** Sin probar: recuperación de contraseña (requiere agregar `http://127.0.0.1:5500/index.html` y luego el dominio de Vercel en Authentication → URL Configuration → Redirect URLs). Siguiente: plan de Fase 2 (`maestros.html`, `precios.html`), pendiente de aprobación.
- 08/12/2026 · Repo en GitHub (`HGOMEZLOPEZ/hedgedesk-lite`, privado) conectado a Vercel: https://hedgedesk-lite.vercel.app. Redirect URL `https://hedgedesk-lite.vercel.app/index.html` agregada en Supabase. **No cambiar el Site URL**: es el de `presupuesto-avicola` (proyecto compartido); por eso una invitación desde el panel de Supabase lleva a esa app; para HedgeDesk el usuario usa "¿Olvidaste tu contraseña?" (resolver en fase 7).
- Fase 2 (aprobada el 08/12/2026) construida: `assets/_ui.js` (avisos, diálogos, confirmar, pestañas, `leerDecimal` que acepta `1.234,5` y `1234.5`, vista previa "Se guardará como…"), `maestros.html` (commodities, contrapartes, contratos, configuración; borrar solo admin y con mensaje "desactívalo" si está en uso; cambiar tipo o factores de un commodity con coberturas pide confirmación; configuración editable solo por admin) y `precios.html` (captura masiva del día, variación en vivo y confirmación si supera la tolerancia de `config`, por aprobar con aprobar/rechazar con motivo ≥ 5, edición y borrado de capturas propias pendientes, histórico con gráfica y paginación).
- Verificado como operador: captura del 08/12 (maíz 495, TRM 4.450 → advierte +6.33 %), pendientes con "Lo aprueba otro usuario", **autoaprobación contra la API rechazada** (`400 P0001 No puedes aprobar ni rechazar un registro que tú mismo creaste`), errores de campo obligatorio, alta de contraparte y contrato, configuración en solo lectura, confirmación al cambiar factor (cancelada), sin botones de borrar; consola limpia.
- **Fase 2 cerrada el 08/12/2026 con pendientes de verificación** (no se pudo abrir sesión de admin en el navegador controlado): aprobar/rechazar como admin (rechazo con motivo < 5 bloquea; fila aprobada queda bloqueada), validación de configuración (mín < máx), borrar contraparte en uso → mensaje, vista del consultor sin escritura. Datos de prueba por limpiar como admin: precios pendientes del 08/12 (maíz 495 y TRM 4.450), contraparte "Prueba Fase 2 S.A.S." y contrato `PRUEBA-F2`. Hacerlo al arrancar la Fase 3. Lista completa: `supabase/checks/fase2_pruebas.md`.
- 08/12/2026 · Pendientes de Fase 2 verificados en la Fase 3: admin aprobó maíz 495 (fila queda bloqueada) y rechazó la TRM 4.450 (motivo "abc" bloqueado); configuración mín 130 / máx 125 bloqueada; borrar contraparte en uso → mensaje "desactívalo"; consultor sin botones de escritura en precios ni maestros. **Fase 2 completa.**
- Fase 3 (aprobada el 08/12/2026), sin SQL nuevo: el roll-over atómico ya lo hace `fn_novedad_aprobada` (cierre + apertura + actualización en una sola transacción al aprobar la novedad). Construido: `assets/_soportes.js` (Storage `{empresa}/{entidad}/{id}/archivo`, valida tipo y tamaño antes de subir, URL firmada de 5 min), `assets/_novedades.js` (única ruta de escritura de novedades: crear, aprobar, rechazar, archivar, eliminar; la reutiliza `novedades.html` en la fase 5) y `coberturas.html` (KPIs, por aprobar coberturas + novedades, listado con filtros y MTM intrínseco, asistente de 4 pasos con sugerencia de cantidad desde contrato/factura y "ya cubierto", contador de objetivo NIIF 9, detalle con ledger y novedades, roll-over y cierre con resultado realizado previo). El id de la cobertura/novedad se genera en el navegador para subir el soporte a su carpeta antes del insert. `_ui.js`: el diálogo respeta el texto del botón si `alEnviar` lo cambia.
- Verificado con los 3 roles en el navegador: operador crea COB-2026-006 (futuro Long maíz, contrato PRUEBA-F2, 50 %, strike 480; MTM 2,509.71 cuadra a mano), edita su pendiente y sube soporte PDF; por API: objetivo corto → 23514, autoaprobación → P0001, INSERT en ledger → 403. Admin aprueba (apertura en ledger) y registra roll-over 495 → strike 500, vence 14/05/2027. Operador lo aprueba: ledger = apertura 480, cierre por roll-over 495 con resultado 2,952.60 (BD = pantalla), apertura 500; cobertura actualizada, MTM −984.20. Consultor: sin botones de escritura y INSERT de novedad → 403 RLS.
- **Fase 3 cerrada el 08/12/2026.** Datos de prueba que quedan (aprobados, no se borran): COB-2026-006 con su roll-over, contrato PRUEBA-F2, contraparte "Prueba Fase 2 S.A.S.", precio de maíz 495 del 08/12. Antes de operar en real conviene un script de limpieza (con su reversa) o un proyecto limpio. Pendiente menor: el nombre de otros usuarios sale "Otro usuario" (la lectura de `core.perfil` solo trae el propio); resolver con la pantalla de usuarios (fase 7). Servidor local: `tools/servidor_local.py` (sin caché).
- Fase 4 (aprobada el 08/12/2026), sin SQL nuevo: `mtm.html` con fecha (hoy por defecto, sin futuras), estado de precios por commodity, tabla por pata vigente (MTM USD/COP con `_mtm.js`, efectividad digitada con sugerencia de la última guardada o 100, banda, ORI e inefectiva en vivo con `particionNiif9`), totales y por commodity, guardado solo con precios aprobados de la fecha (prevalida duplicados, confirma con resumen, un solo insert) e histórico con gráfica. Sin precios aprobados del día la fila sale "Preliminar" y no se guarda. Fechas pasadas: solo patas vigentes hoy que ya existían (el trigger toma la cantidad vigente actual).
- Verificado: consultor ve todo sin botón e INSERT → 403 RLS; operador guarda el 07/12 (4 posiciones, $54,357.44 / $227.485.884; soya con 78.3 % → ORI 5,167.80, inefectiva 1,432.20; BD = pantalla); por API: cifra manipulada y partición falsa → P0001 "no cuadra", duplicado → 409 23505, UPDATE/DELETE → 403; hoy 08/12 sale preliminar (TRM sin aprobar); admin ve lo guardado y quién lo guardó. **Fase 4 cerrada el 08/12/2026.** Dato de prueba que queda: valoración del 07/12.
- Fase 5 (aprobada el 08/12/2026), sin SQL nuevo. Decisiones de Hermann: (A) el resultado de las coberturas de precio de un contrato se reparte entre sus facturas **por toneladas**; (B) el pago de una factura aprobada lo registra operador o admin **sin otra aprobación**. Limitación conocida: una cobertura de dólar solo entra en la liquidación de una factura si se le asignó al crearla (no se reasigna después; queda para Pro o una fase futura).
- `facturas.html`: KPIs (por pagar, vencen ≤ 30 d, vencidas derivadas, por aprobar), por aprobar, listado con filtros, alta/edición de factura pendiente (commodity desde el contrato, aviso de duplicado y de sobrefacturación del contrato), registrar pago (sugiere la TRM aprobada de la fecha y el monto COP; confirma si difiere > 1 %), liquidación (precio: realizado del ledger + MTM vigente de las coberturas del contrato, parte de la factura por toneladas, precio efectivo/t; dólar: coberturas con `factura_id`, USD cubiertos, resultado COP, costo neto y TRM efectiva) e imprimible. `novedades.html`: listado con estados aplicada/archivada derivados, aprobar/rechazar/archivar/eliminar, detalle con efecto en el ledger y alta de los 7 tipos con `_novedades.js` (única ruta). Coberturas → detalle → "Otra novedad" abre `novedades.html?cobertura=…&nueva=1`.
- Verificado: admin aprueba FA-SEED-035, paga FA-SEED-028 (TRM 4.185, aviso de monto que no cuadra), liquidación de FA-SEED-031 cuadra a mano (6,600 × 680/1,361 = 3,297.58; precio efectivo 500.15/t); operador aprueba COB-2026-007 (forward 4.200 asignado a FA-SEED-031) → resultado −5.151.000 COP y TRM efectiva 4.200; corrección de ticket aplicada como reversa + pata corregida. Por API: autoaprobación de factura y de novedad → P0001, factura duplicada → 409, consultor INSERT factura/novedad → 403 y UPDATE → 0 filas; consultor sin botones de escritura. **Fase 5 cerrada el 08/12/2026.** Datos de prueba nuevos: COB-2026-007, factura PRUEBA-F5-001 (pendiente), pago de FA-SEED-028, aprobación de FA-SEED-035, corrección de ticket de COB-2026-006. Siguiente: plan de Fase 6 (`alertas.html` con vistas SQL, `dashboard.html`).
- Fase 6 (aprobada el 08/12/2026): migración `009_hedge_alertas` (vista `hedge.v_alerta`, security_invoker, solo lectura para authenticated) con reversa y check `09_alertas.sql`. Tipos: cobertura por vencer (días de `config`; vencida y vigente → alta), factura aprobada sin pagar (≤ días media; vencida → alta), falta precio/TRM aprobado de hoy (días hábiles, solo commodities con coberturas vigentes), fuera de banda en la última valoración guardada, sin valoración guardada > 3 días, contrato sobrecubierto (> 101 %, tolerancia por conversión t↔bu), cobertura sin partida (info) y por aprobar por tipo (info; el consultor no las ve). Sin descartar/posponer en Lite. `assets/_alertas.js` (lectura y pintura común), `alertas.html` (KPIs por severidad que filtran, filtro por tipo, botón Resolver a la pantalla), campana global en `_layout.js` con urgentes + atención, dashboard con alertas de la vista (6 + "ver todas"), fuera de banda de la última valoración y P&L del día desde la valoración guardada si cubre todas las patas (si no, en vivo "preliminar").
- Verificado: Hermann corrió 009 y el check (13 alertas, iguales a las esperadas). Consultor 11 (sin por aprobar), operador y admin 13; campana 9 en las 7 pantallas; filtros y enlaces; sin sesión la vista da 401; dashboard con datos en 0.55 s (consultor/operador) y 0.84–1.28 s (admin). Pendiente menor: "por aprobar" también le sale al creador del registro (la vista cuenta por empresa). **Fase 6 cerrada el 08/12/2026.** Siguiente: plan de Fase 7 (`informes.html`, `usuarios.html`).
- Fase 7 (aprobada el 08/12/2026): migración `010_hedge_usuarios` (con reversa y check `10_usuarios.sql`): `hedge.usuarios_empresa()` (SECURITY DEFINER, id/nombre/rol/activo de los perfiles de mi empresa, sin correos, vacía sin acceso hedge) reemplaza la lectura de `core.perfil` en las 5 pantallas (adiós "Otro usuario"); `v_alerta` ya no cuenta como "por aprobar" lo que creó quien consulta. `usuarios.html` (solo administrador general): rol, quitar acceso, bloquear/activar (avisa que bloquea toda la plataforma) con `core.asignar_acceso` / `quitar_acceso` / `activar_usuario`; fila propia y superadmin sin acciones; "Enviar enlace" usa `resetPasswordForEmail` con redirect a HedgeDesk. **Alta de usuarios:** Supabase → Add user → Create new user (Auto Confirm, sin "Send invitation", que lleva a presupuesto-avicola) → asignar rol → Enviar enlace. `informes.html`: A Posiciones y MTM a una fecha (guardada; si no hay, preliminar), B Expediente NIIF 9 por cobertura, C Resultado del período (realizados, margin calls, pagos con TRM de pago vs del día, MTM apertura vs cierre); hoja blanca, carta horizontal, numeración de páginas con `@page`, firmas.
- Verificado: Hermann corrió 010 y el check (todo como se esperaba). Admin: informe A = $54,357.44 / ORI 52,925.24 / inefectiva 1,432.20 (cuadra con la fase 4); expediente COB-2026-006 con roll-over 2,952.60 y nombres reales; período 01/11–08/12 realizado 2,952.60. Por API, el admin no puede activarse ni asignarse a sí mismo (P0001); operador y consultor no asignan ni bloquean (42501), no ven Usuarios y solo leen su propio perfil; al operador ya no le sale "Facturas por aprobar" de su propia factura. **Fase 7 cerrada el 08/12/2026.** Hermann revisó la vista previa de impresión: se ve bien. Pendiente opcional: probar "Enviar enlace" (límite de correos de Supabase). Siguiente: Fase 8 (`vercel.json`, README de despliegue, prueba de seguridad final, script de limpieza de datos de prueba).
- Fase 8 (aprobada el 09/12/2026): `vercel.json` (`no-cache` + CSP, X-Frame-Options DENY, nosniff, Referrer-Policy, Permissions-Policy, HSTS), `.vercelignore` (Vercel publicaba `supabase/`, `docs/` y `CLAUDE.md`: ahora 404), `tools/servidor_local.py` (aplica las cabeceras de `vercel.json` en local; `.claude/` está en `.gitignore`), `README.md` de despliegue, check `11_seguridad.sql` (se hace pasar por cada usuario y deshace cada prueba) y `supabase/checks/security_report.md`. Migración `011_hedge_limpieza_operacion` (respalda en `hedge_respaldo` y borra la operación; conserva commodities, contrapartes salvo la de prueba y configuración) con reversa: **escrita, sin correr**.
- Verificado: check 11 = 108/108 (Hermann lo corrió; no dejó rastros). Navegador sin sesión: todo 401, Storage vacío. Con admin, operador y consultor por API: ledger y valoraciones 403, autoaprobación P0001, consultor sin escritura (403 / 0 filas), cambiarse el rol rechazado. Las 11 pantallas y el test del motor cargan sin bloqueos de CSP en local; en producción las 7 cabeceras están activas y las rutas internas dan 404. **Fase 8 cerrada el 09/12/2026.** Usuarios de prueba: decisión de Hermann (09/12/2026), se quedan con su rol (operador y consultor) para demostraciones y capacitación. (Storage `hedge-soportes` vaciado por Hermann el 09/12/2026: el PDF de prueba se borró; solo queda el marcador vacío `.emptyFolderPlaceholder` que deja el panel de Supabase, inofensivo.)
- 09/12/2026 · Hermann corrió la limpieza `011` (la primera versión falló por `transaccion_cierre_chk` sin dejar cambios; corregida en `51ca9d2`). Respaldadas en `hedge_respaldo`: 4 valoraciones, 10 movimientos de ledger, 3 novedades, 7 coberturas, 5 facturas, 4 contratos, 10 precios y la contraparte de prueba; en `hedge` quedan 0 de operación, 4 commodities, 6 contrapartes y la configuración. Verificado en el navegador: las pantallas muestran sus estados vacíos ("Todavía no hay…", alertas "Todo al día"), consola limpia. **La operación real empieza en blanco.** Si se necesitara volver atrás, `011_….down.sql` restaura mientras no haya operación nueva.
- **HedgeDesk Lite listo para operación real el 09/12/2026** (ya no vale: la base volvió a tener datos de prueba, ver la última entrada). Primer paso al operar: capturar precios y TRM del día y que otro usuario los apruebe (sin eso el MTM sale preliminar). Siguiente etapa: usarlo en real y anotar lo que falte para Pro.
- 09/12/2026 · **Partición NIIF 9 corregida (Parte A, aprobada el 09/12/2026).** Antes se usaba la regla NIC 39 (dentro de la banda todo a ORI; fuera, ORI = MTM × ef/100). Ahora: flujo de efectivo "lower of" (ef ≤ 100 → todo a ORI; ef > 100 → ORI = round2(MTM × 100/ef)); valor razonable y no designada → ORI 0, todo a resultados; efectividad ≤ 0 rechazada; la banda solo alerta. `_mtm.js` (`particionNiif9` con tipo, `VERSION_MOTOR = lite-intrinseco-2`, `REGLA_PARTICION`, `TIPOS_NIIF9`), migración `012_hedge_particion_niif9` (+ reversa): `hedge.fn_particion_niif9`, trigger que la usa, columnas `valoracion_mtm.regla_particion` (filas viejas `nic39-banda`, sin reescribirlas) y `tipo_cobertura_niif9`, y texto de `v_alerta`. `mtm.html` (efectividad "acumulada desde la designación", tipo por fila, totales ORI / inefectiva de flujo / a resultados, advertencia fuera de banda sin bloquear) e `informes.html` A y B (tipo, rótulos, marca "REGLA ANTERIOR"). Para probar se restauraron los datos de prueba con `011….down.sql` (Hermann eligió la opción 1).
- Verificado: pruebas del motor 25 casos / 49 comprobaciones; check 05 17/17; check 11 108/108. Operador capturó precios del 09/12 (preliminar, sin guardar); admin los aprobó y guardó 6 posiciones con 78.3 / 100 / 110 / 130 / 125 / 100 %: ORI 57,492.00, inefectiva 4,173.34 (BD = pantalla = cálculo a mano). Por API: regla vieja, partición inventada y efectividad 0 → P0001; duplicado → 409. Informe A del 07/12 marca "REGLA ANTERIOR" con sus cifras originales; expediente de COB-2026-001 muestra ambas reglas. **Pendiente:** soporte del cálculo de efectividad (propuesta: `nota_efectividad` obligatoria cuando ≠ 100 y cambia frente a la última guardada, adjunto opcional); al terminar las pruebas, limpieza nueva (014) para volver a dejar la operación en blanco antes de operar en real.
- 09/12/2026 · **Parte B: reasignación de coberturas (aprobada el 09/12/2026).** Diseño en `docs/parteB-reasignacion-diseno.md`. Migración `013_hedge_asignacion_cobertura` (+ reversa) y check `12_asignacion.sql`: tabla `hedge.asignacion_cobertura` con vigencia (solo la escriben triggers; cantidad en unidad del instrumento después del ratio; `cantidad_usada` en facturas pagadas), novedad `reasignacion` (origen = asignación o parte libre; destino factura, contrato o liberar; clasificación `operativa` / `redesignacion` con nuevo objetivo y ventana), ventana de designación en `cobertura` (el roll-over la puede ampliar), factura `anulada` (uno solicita con motivo ≥ 10, otro aprueba; bloqueada si tiene asignaciones vigentes o está pagada), pago por `hedge.registrar_pago_factura` con lo usado de cada cobertura (lo no usado queda libre para reasignar) y `v_alerta` sobre asignaciones (factura sobrecubierta, parte sin asignar, anulaciones por aprobar). Pantallas: `assets/_asignaciones.js`, `novedades.html` (alta y detalle de reasignación con sugerencia de clasificación y aviso de sobrecobertura), `coberturas.html` (historial de asignaciones, Reasignar, ventana y plantilla de objetivo para un grupo de pagos con prórroga/anticipo), `facturas.html` (liquidación por lo asignado al corte, pago con uso, anulación) e `informes.html` (A partida al corte, B asignaciones y redesignaciones, C coberturas usadas por pago).
- Verificado: Hermann corrió 013 (relleno: 5 asignaciones de migración), check 12 27/27 y check 11 108/108. En el navegador: admin registra reasignación parcial de COB-2026-007 (USD 100.000 de FA-SEED-031 a FA-SEED-035), operador la aprueba (origen cerrado, 243.400 + 100.000 vigentes); operador paga FA-SEED-031 usando 200.000 (liquidación −4.000.000 COP, TRM efectiva 4.191,65, cuadra a mano) y reasigna los 43.400 libres a FA-SEED-035; solicita anular FA-SEED-035; admin: aprobar la anulación → bloqueada por asignaciones, aprobar la reasignación → bloqueada por anulación pendiente, descarta la anulación y aprueba (FA-SEED-035 = 143.400; comprometido = 343.400). Consola sin errores inesperados. Datos de prueba nuevos: esas 2 reasignaciones, el pago de FA-SEED-031 y la reasignación de COB-2026-007. Pendiente: limpieza 014 (respaldo en un esquema distinto de `hedge_respaldo`, incluye `asignacion_cobertura`); probar una anulación aprobada de punta a punta en pantalla (la cubrió el check 12); cifra sin formato en el mensaje del escenario 14 del check 12 (cosmético).
- 09/12/2026 · Check 05 restaurado: el commit f142708 lo había dejado vacío; se reconstruyó con sus 17 casos (f90f9f9). Conviene que Hermann lo corra otra vez y confirme 17/17.
- 13/12/2026 · **Manual de usuario en la app** (índice y sección de Coberturas aprobados el 13/12/2026), sin SQL. `ayuda.html`: 9 capítulos en HTML, índice y numeración generados desde los títulos, buscador sin tildes ni mayúsculas ("rollover" = "roll-over", Enter salta entre resultados), franja según el rol, etiquetas de rol, administradores en vivo con `usuarios_empresa()`, `CONTACTO_SOPORTE` en `_config.js` (correo de Hermann; el archivo es público) e impresión en hoja blanca (25 páginas, índice y numeración; también con Ctrl+P en tema oscuro). `_layout.js` pone el botón Ayuda, la entrada del menú del avatar y "¿Cómo se usa esta pantalla?". Barra superior compacta por debajo de 1480 px para que quepa el botón. Corregido en Maestros › Configuración el texto que aún decía que la banda separa la parte inefectiva.
- Verificado con una copia local que simula los roles (sin sesión real): las 10 anclas, búsquedas "roll-over", "reasignar", "TRM" y "no cuadra", impresión, 768 a 1485 px y sin bloqueos de CSP. Repetido el 13/12/2026 con sesión real de administrador general, operador y consultor: franja del rol, sección correcta, lista de administradores y consola limpia (búsquedas también con operador y consultor). Nombre de la empresa corregido a Santa Anita Nápoles S.A.S. en `core.empresa` (`supabase/corregir_nombre_empresa.sql`, corrido por Hermann); NIT 900.211.167-1: `supabase/corregir_nit_empresa.sql`, corrido por Hermann y comprobado en la base. Huecos que el manual deja escritos: no hay cómo corregir un precio aprobado, un cierre aplicado, un pago ni una valoración guardada; y un solo punto se lee como decimal (4.190 = 4,19).
- **Antes de operar en real falta la limpieza 014.** Hoy la base volvió a tener datos de prueba: se restauraron con `011….down.sql` para probar las partes A y B, y se sumaron las reasignaciones y el pago de prueba. Mientras no se corra la 014, la base no está en blanco y no se debe operar en real.
