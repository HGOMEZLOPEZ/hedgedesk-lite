# HedgeDesk Lite — Fase 0 · Diseño del esquema (para aprobación)

Fecha: 16/11/2026 · Estado: **borrador para revisión de Hermann**. No se ha escrito SQL.

Fuentes auditadas:
- `CLAUDE.md` (fuente de verdad).
- `HedgeDesk_Lite_Prompts_DesarrolloClaudeCode.docx` (Descargas): contiene el SQL de 9 tablas. Es el "esquema existente"; no hay `hedgedesk_schema.sql` en la carpeta.
- `HedgeDesk_Lite_Documento_Tecnico_Desarrollo.docx` (Descargas, 3 copias idénticas): describe 11 tablas en prosa (incluye `factura` y `novedad`) sobre un stack React + Edge Functions que CLAUDE.md ya descartó.
- `HedgeDesk_Pro_v2_Automatico.xlsx`: el modelo Excel actual (COB-001 a COB-006, facturas, maestros). Lo uso para validar instrumentos, unidades y convenciones.

---

## 1. Auditoría del esquema existente (9 tablas) contra CLAUDE.md

### 1.1 Diferencias

| # | Esquema existente | CLAUDE.md exige | Impacto |
|---|---|---|---|
| 1 | 9 tablas, sin `factura` ni `novedad` | 11 tablas | Facturas y flujo de aprobación no tienen dónde vivir |
| 2 | `commodity.unidad_medida` texto libre, sin unidad de cotización ni factor | Unidad física, unidad de cotización, factor a USD, bolsa, ticker | El motor MTM del prompt da **100× el valor real** en soya/maíz (16.5 × 50,000 × 0.8 = 660,000 en vez de 6,600) porque no convierte centavos a dólares |
| 3 | Sin estado de aprobación en `cobertura`, `precio_mercado` (solo `validado` bool), `contrato_compra` | Captura → `pendiente` → otro aprueba | El patrón central no existe en BD |
| 4 | `set_created_by` solo en `cobertura` y `transaccion_derivado`; sin trigger que fuerce `status='pendiente'` | `created_by = auth.uid()` y `pendiente` siempre, "sin importar lo que mande el cliente" | Un operador podría insertar ya aprobado |
| 5 | Políticas RLS escritas solo para `profiles` y `cobertura`; el resto dice "repetir para…" | RLS completo con matriz por rol | Con RLS activado y sin políticas, nadie lee nada (falla cerrado, pero la app no sirve); si alguien agrega `USING (true)` para salir del paso, queda todo abierto |
| 6 | `precio_mercado`, `transaccion_derivado`, `valoracion_mtm` no tienen `empresa_id` ni política de alcance | Alcance por FK + `EXISTS` contra el padre | Sin diseño de alcance para hijos |
| 7 | `GRANT UPDATE ON transaccion_derivado` | Sin UPDATE/DELETE en ledger | Contradice la inmutabilidad |
| 8 | `GRANT INSERT, UPDATE ON empresa` a `authenticated` | Solo admin ajusta umbrales | Innecesario y peligroso si aparece una política permisiva |
| 9 | `cobertura.update_operador` sin restricción sobre `status` ni `created_by` | Nadie aprueba lo propio | Un operador se autoaprueba con un `update` desde consola |
| 10 | No hay trigger `handle_new_user` sobre `auth.users` | `profiles` espeja `auth.users` | Un usuario invitado nunca obtiene perfil; el admin no puede asignarle rol desde la UI |
| 11 | `profiles_admin_update` no acota `empresa_id` | Cada usuario solo ve lo de su empresa | Un admin podría mover un usuario a otra empresa |
| 12 | `contrato_compra.numero_contrato UNIQUE` global | Tenant por `empresa_id` | Choque entre empresas; debe ser `UNIQUE(empresa_id, numero_contrato)` |
| 13 | `cobertura.contrato_id` nullable y sin `factura_id` | Cobertura cubre factura **o** contrato | El FX forward del Excel (COB-005) no tiene partida cubierta |
| 14 | `transaccion_derivado` con un solo `precio_strike`; `status` texto sin CHECK | Collares (dos strikes), opciones con prima | No se puede registrar un collar |
| 15 | `valoracion_mtm` sin `mtm_cop`, sin snapshot de insumos (spot, TRM, cantidad, ratio), `metodo_calculo` default `'lineal'`, sin `UNIQUE(transaccion, fecha)`, sin `created_by` | `metodo_calculo = 'intrinseco'`; "si ya existe no se sobrescribe" | Informes no reproducibles; duplicados silenciosos |
| 16 | `precio_mercado.tasa_usd_cop` repetida en cada fila de commodity | "TRM del día" única | Cuatro TRM distintas para la misma fecha |
| 17 | `factura.status_pago` incluye `'vencida'` almacenada (doc técnico) | — | Un estado que depende de la fecha de hoy se pudre; debe derivarse |
| 18 | Seed con `ON CONFLICT DO NOTHING` sobre `empresa` sin restricción única | Creación idempotente | Cada corrida duplica la empresa |
| 19 | `uuid-ossp` + `uuid_generate_v4()` | — | Usar `gen_random_uuid()` nativo; una dependencia menos |
| 20 | Doc técnico: React, Edge Functions, Resend, "1 empresa por instancia" | HTML vanilla, $0, `empresa_id` | Ya resuelto por CLAUDE.md; **sin Edge Functions no hay correos de alerta** en Lite (queda en el panel de alertas) |
| 21 | Sin `updated_at`, sin `approved_by/approved_at`, sin `motivo_rechazo` | Rechazo exige motivo; auditoría | Falta rastro de quién aprobó |
| 22 | `profiles.ultimo_acceso` | — | Nadie puede actualizarlo bajo RLS; se elimina |

### 1.2 Riesgos de seguridad concretos del esquema existente

1. **Autoaprobación**: la política de UPDATE de `cobertura` deja cambiar cualquier columna, incluido `status` y `created_by`.
2. **Ledger editable**: `UPDATE` concedido sobre `transaccion_derivado`.
3. **Fuga entre empresas**: `profiles_admin_update` no verifica `empresa_id` en `WITH CHECK`.
4. **Fallo silencioso de alcance**: tablas hijas sin política de SELECT; el desarrollador tentado a poner `USING (true)`.
5. **Usuarios huérfanos**: sin `handle_new_user`, los perfiles se crean a mano con SQL; error humano garantizado.

Conclusión: **se reescribe el esquema desde cero** siguiendo CLAUDE.md. Se conservan nombres de tablas y columnas del esquema existente donde no estorban, para que los prototipos y el Excel sigan siendo referencia.

---

## 2. Modelo de datos propuesto

Convenciones comunes a todas las tablas:
- `id UUID PRIMARY KEY DEFAULT gen_random_uuid()`.
- Dinero `NUMERIC(18,2)`, precios `NUMERIC(18,6)`, cantidades `NUMERIC(18,4)`, porcentajes `NUMERIC(5,2)`, TRM `NUMERIC(12,4)`.
- `created_at TIMESTAMPTZ DEFAULT now()`, `updated_at` (trigger) en tablas editables, `created_by UUID → profiles` fijado por trigger.
- Fecha de negocio: función `hoy_bogota()` = `(now() AT TIME ZONE 'America/Bogota')::date`. Nunca `CURRENT_DATE` (es UTC; a las 7 pm de Bogotá ya es mañana).
- Columnas de aprobación (mismo juego en las 4 tablas que lo tienen): `status TEXT CHECK IN ('pendiente','aprobada','rechazada')`, `approved_by`, `approved_at`, `motivo_rechazo`.
- Borrado físico: solo en maestros y solo si no hay dependencias (FK `RESTRICT`). Lo demás se desactiva o se compensa.

### 2.1 Maestros

**`empresa`** — una fila por empresa. Crea: seed (Hermann). Aprobación: no. Edita: administrador.

| Columna | Tipo | Regla |
|---|---|---|
| nombre | TEXT NOT NULL | |
| nit | TEXT UNIQUE | base de la idempotencia del seed |
| moneda_funcional | CHAR(3) DEFAULT 'COP' | antes `moneda_reporte` |
| moneda_exposicion | CHAR(3) DEFAULT 'USD' | antes `moneda_base` (el nombre confundía) |
| umbral_niif9_min / umbral_niif9_max | NUMERIC(5,2) 80 / 125 | CHECK min < max. Es **banda interna de alerta** (ver §4.1) |
| dias_alerta_alta / media / baja | INT 15 / 30 / 60 | CHECK alta < media < baja. La UI los lee de aquí, no los fija |
| variacion_precio_max_pct | NUMERIC(5,2) DEFAULT 5 | el 5% de precios deja de estar quemado en JS |
| zona_horaria | TEXT DEFAULT 'America/Bogota' | |

**`profiles`** — espejo de `auth.users`. Crea: trigger `handle_new_user` (rol `consultor`, `empresa_id NULL` → no ve nada hasta que un admin lo asigne). Aprobación: no.

| Columna | Tipo | Regla |
|---|---|---|
| id | UUID PK → auth.users ON DELETE CASCADE | |
| empresa_id | UUID → empresa, NULL | admin solo puede asignar **su propia** empresa |
| nombre, email | TEXT | email copiado del auth; trigger impide cambiarlo |
| rol | TEXT CHECK ('administrador','operador','consultor') DEFAULT 'consultor' | |
| activo | BOOLEAN DEFAULT true | inactivo ⇒ las funciones `my_*()` devuelven NULL ⇒ no ve nada |

La invitación se hace desde el dashboard de Supabase (requiere service role; no hay backend). `usuarios.html` solo asigna rol/empresa/activo.

**`commodity`** — Crea/edita: operador y administrador. Aprobación: no. El FX USD/COP es una fila con `tipo='divisa'`; así precios, coberturas y MTM comparten el mismo esquema.

| Columna | Tipo | Regla / ejemplo |
|---|---|---|
| empresa_id | UUID NOT NULL → empresa | |
| codigo | TEXT NOT NULL | `ZC`, `ZS`, `ZM`, `USDCOP`; UNIQUE(empresa_id, codigo) |
| nombre | TEXT NOT NULL | UNIQUE(empresa_id, nombre) |
| tipo | TEXT CHECK ('agricola','divisa') | metal/energía se agregan cuando existan |
| unidad_fisica | TEXT | unidad en que se expresa la **cantidad cubierta** = la del instrumento: `bu`, `st` (tonelada corta), `USD` |
| unidad_cotizacion | TEXT | `cUSD/bu`, `USD/st`, `COP/USD` |
| factor_a_usd | NUMERIC(18,8) | USD por unidad física por 1 unidad de cotización: ZC/ZS = 0.01; ZM = 1; divisa = NULL (el motor usa la TRM) |
| unidad_comercial | TEXT | unidad en que se compran los contratos físicos: `t` (métrica). Divisa: `USD` |
| factor_comercial_a_fisica | NUMERIC(18,8) | unidades físicas por unidad comercial: maíz 39.3680 bu/t, soya 36.7437 bu/t, torta 1.10231 st/t, divisa 1 |
| tamano_contrato | NUMERIC(18,4) | 5000 bu (ZC, ZS), 100 st (ZM); informativo (nº de contratos) |
| decimales_cotizacion | INT DEFAULT 2 | ZS/ZC cotizan en cuartos de centavo |
| bolsa, ticker | TEXT | `CBOT` / `ZS` |
| activo | BOOLEAN | |

**`contraparte`** — Crea/edita: operador y administrador. Aprobación: no.
`empresa_id`, `nombre` (UNIQUE por empresa), `tipo CHECK ('banco','broker','proveedor','bolsa')`, `pais`, `rating_credito`, `cupo_credito_usd NUMERIC(18,2)`, `activo`.

### 2.2 Operación

**`contrato_compra`** — contrato físico de importación. Crea/edita: operador y administrador. Aprobación: **no** (decisión a confirmar, §5-B).

| Columna | Tipo | Regla |
|---|---|---|
| empresa_id, commodity_id, proveedor_id | UUID NOT NULL | trigger: el proveedor debe ser `contraparte.tipo='proveedor'` y de la misma empresa |
| numero_contrato | TEXT NOT NULL | UNIQUE(empresa_id, numero_contrato) |
| cantidad_total | NUMERIC(18,4) > 0 | en `unidad_comercial` del commodity (t) |
| precio_referencia_usd | NUMERIC(18,6) NULL | USD por unidad comercial; NULL = por fijar |
| fecha_inicio, fecha_fin | DATE | CHECK fin ≥ inicio |
| incoterm | TEXT | |
| status | TEXT CHECK ('activo','cerrado','cancelado') | |
| notas, created_by | | |

**`factura`** — factura del proveedor en USD. Crea: operador/admin. Aprobación: **sí** (a confirmar, §5-A).

| Columna | Tipo | Regla |
|---|---|---|
| empresa_id, proveedor_id | NOT NULL | |
| contrato_id | NULL | si existe, el commodity se hereda del contrato |
| commodity_id | NULL | obligatorio si no hay contrato |
| numero_factura | TEXT NOT NULL | índice único parcial (empresa, proveedor, numero) WHERE status <> 'rechazada' |
| fecha_emision, fecha_vencimiento | DATE | CHECK vto ≥ emisión |
| cantidad | NUMERIC(18,4) NULL | unidad comercial |
| monto_usd | NUMERIC(18,2) > 0 | |
| status_pago | TEXT CHECK ('pendiente','pagada') | `vencida` se deriva en vista: pendiente y vto < hoy |
| fecha_pago, trm_pago, monto_cop_pagado | NULL | se llenan al marcar pagada; trigger exige los tres juntos |
| status, approved_*, motivo_rechazo, created_by | | aprobación estándar |

Relación con coberturas: no hay FK aquí. La cobertura apunta a la factura (`cobertura.factura_id`) o al contrato (`cobertura.contrato_id`). La pantalla de liquidación de una factura busca coberturas con `factura_id = f.id` **o** `contrato_id = f.contrato_id`.

**`precio_mercado`** — un precio por commodity y fecha. Crea: operador/admin. Aprobación: **sí** (§5-A). Alcance: `EXISTS` contra `commodity.empresa_id`.

| Columna | Tipo | Regla |
|---|---|---|
| commodity_id, fecha | NOT NULL | **índice único parcial** (commodity_id, fecha) WHERE status='aprobada'. Varias capturas pendientes son legítimas; `upsert` queda prohibido sobre estas columnas |
| precio_spot | NUMERIC(18,6) > 0 | en `unidad_cotizacion`. Para `USDCOP` es la **TRM** vigente ese día |
| precio_futuro, contrato_futuro | NUMERIC NULL, TEXT NULL | primer vencimiento, p. ej. `ZSF27`; opcional en Lite |
| fuente | TEXT DEFAULT 'manual' | `CME`, `SFC`, `Banrep`… |
| status, approved_*, motivo_rechazo, created_by | | |

La TRM deja de ser columna de cada precio: es `precio_spot` de la fila `USDCOP`. Una sola fuente de verdad.

**`cobertura`** — designación de la relación de cobertura y términos de la posición inicial. Crea: operador/admin. Aprobación: **sí**. Al aprobarse, un trigger inserta la transacción `apertura` en el ledger (atómico, misma transacción SQL).

| Columna | Tipo | Regla |
|---|---|---|
| empresa_id, commodity_id, contraparte_id | NOT NULL | contraparte tipo banco/broker/bolsa |
| codigo | TEXT | `COB-2026-001`, asignado por trigger, UNIQUE por empresa |
| contrato_id, factura_id | NULL | CHECK: **no ambos**. Si ambos NULL, `partida_cubierta` obligatoria (§5-D) |
| partida_cubierta | TEXT | p. ej. "compra prevista altamente probable de 3,000 t de torta, ene-mar 2027" |
| tipo_instrumento | TEXT CHECK ('futuro','forward','swap','opcion_call','opcion_put','collar','fx_forward') | |
| posicion | TEXT CHECK ('Long','Short') | ver convención §4.2. Para collar: `Long` = collar comprador (call comprada + put vendida) |
| cantidad | NUMERIC(18,4) > 0 | en `unidad_fisica` del commodity (bu, st) o nocional USD |
| strike | NUMERIC(18,6) | futuro/forward/swap: precio pactado; opción: strike; collar: strike del **put**; fx: tasa pactada |
| strike_2 | NUMERIC(18,6) NULL | solo collar: strike del **call**; CHECK strike_2 > strike |
| prima_usd | NUMERIC(18,2) DEFAULT 0 | pagada > 0, recibida < 0; CHECK = 0 si futuro/forward/swap/fx |
| ratio_cobertura_pct | NUMERIC(5,2) | 0 < x ≤ 100 |
| fecha_contratacion, fecha_inicio, fecha_vencimiento | DATE | CHECK inicio ≤ vencimiento |
| contrato_futuro | TEXT NULL | `ZMZ26` |
| objetivo_riesgo | TEXT | CHECK length(trim) ≥ 50 |
| tipo_cobertura_niif9 | TEXT CHECK ('flujo_efectivo','valor_razonable','no_designada') DEFAULT 'flujo_efectivo' | §4.1 |
| riesgo_cubierto | TEXT CHECK ('precio_commodity','tipo_cambio') | se valida contra `commodity.tipo` |
| status_niif9 | TEXT CHECK ('designada','discontinuada') DEFAULT 'designada' | efectiva/inefectiva **no se guarda**: se deriva de la última valoración |
| estado | TEXT CHECK ('vigente','cerrada') DEFAULT 'vigente' | lo cambian solo las funciones del ledger (cierre, expiración, ejercicio) |
| numero_ticket, soporte_path | TEXT | `soporte_path` = ruta en bucket privado `soportes`, no URL |
| status, approved_*, motivo_rechazo, created_by | | tras `aprobada`, el trigger bloquea cambios salvo `status_niif9` por operador/admin |

**`novedad`** — única vía para mover una cobertura aprobada: roll-over, cierre anticipado, ejercicio, expiración, margin call, corrección. Crea: operador/admin. Aprobación: **sí**. Al aprobarse, un trigger `SECURITY DEFINER` inserta las transacciones correspondientes y pasa la novedad a `cerrada`, todo en una sola transacción SQL.

| Columna | Tipo | Regla por tipo |
|---|---|---|
| empresa_id, cobertura_id | NOT NULL | `empresa_id` duplicado a propósito: simplifica la política |
| tipo | TEXT CHECK ('rollover','cierre_anticipado','ejercicio','expiracion','margin_call','correccion','otro') | |
| fecha_valor | DATE NOT NULL | |
| precio | NUMERIC NULL | rollover: precio de cierre de la pata vieja; cierre: precio de cierre |
| nuevo_strike, nuevo_strike_2, nueva_fecha_vencimiento, nuevo_contrato_futuro | NULL | obligatorios en rollover |
| cantidad | NULL | parcial permitido (cierre parcial); default = cantidad vigente |
| monto_usd | NULL | obligatorio en margin_call (signo: + aporte, − devolución) |
| campo_corregido, valor_anterior, valor_nuevo | TEXT NULL | obligatorios en correccion; campos permitidos: strike, cantidad, prima_usd, fecha_vencimiento, numero_ticket |
| descripcion | TEXT NOT NULL | |
| soporte_path | TEXT | obligatorio en margin_call |
| status | CHECK ('pendiente','aprobada','rechazada','cerrada') | `aprobada` es transitoria: el mismo trigger la deja en `cerrada` al aplicar. `rechazada` → `cerrada` manual (archivar). Ver §5-F |
| approved_*, motivo_rechazo, created_by | | |

Efecto de cada aprobación sobre el ledger:
- `rollover`: `rollover_cierre` de la pata vigente a `precio` (resultado realizado) + `rollover_apertura` con nuevos términos; `cobertura.fecha_vencimiento`, `strike`, `strike_2`, `contrato_futuro` se actualizan.
- `cierre_anticipado` / `expiracion` / `ejercicio`: transacción de cierre con resultado realizado; si cierra toda la cantidad, `cobertura.estado='cerrada'`.
- `margin_call`: transacción `margin_call` con `monto_usd` (no cambia la posición; alimenta el flujo de caja del informe).
- `correccion`: transacción `ajuste` que **reversa** la pata afectada + nueva pata con el valor corregido (`compensa_a` apunta a la original). El original nunca se edita.

### 2.3 Ledger inmutable (sin UPDATE ni DELETE para nadie)

**`transaccion_derivado`** — escrito **solo** por los triggers de aprobación (`SECURITY DEFINER`). `authenticated` solo tiene SELECT. Sin columna de estado: todo lo que está aquí está aprobado.

| Columna | Tipo |
|---|---|
| cobertura_id, novedad_id (NULL en apertura) | UUID |
| tipo | CHECK ('apertura','rollover_cierre','rollover_apertura','cierre','ejercicio','expiracion','margin_call','ajuste') |
| fecha_valor | DATE |
| posicion, cantidad, strike, strike_2, prima_usd | copia de los términos de la pata |
| precio_liquidacion, resultado_realizado_usd | solo en cierres |
| monto_usd | solo margin_call |
| abre_posicion | BOOLEAN | true en apertura/rollover_apertura: es la **pata vigente** mientras no tenga cierre |
| cierra_a | UUID → transaccion_derivado NULL | qué pata cierra |
| compensa_a | UUID → transaccion_derivado NULL | en ajustes |
| numero_ticket, soporte_path, notas, created_by, created_at | |

Vista `v_posicion_vigente`: por cobertura, la última pata con `abre_posicion` sin cierre total. Es lo que valora el MTM.

**`valoracion_mtm`** — una fila por pata vigente y fecha. Crea: operador/admin desde `mtm.html` (el motor es JS en `_mtm.js`). INSERT permitido; UPDATE/DELETE sin política ni GRANT.

| Columna | Tipo | Regla |
|---|---|---|
| transaccion_id, cobertura_id | NOT NULL | UNIQUE(transaccion_id, fecha_valoracion) → "ya existe, no se sobrescribe" |
| fecha_valoracion | DATE | |
| precio_mercado_id, precio_trm_id | UUID → precio_mercado | deben estar `aprobada` y con `fecha = fecha_valoracion` (trigger) |
| precio_spot, trm, strike, strike_2, cantidad, ratio_cobertura_pct, factor_a_usd | snapshot | el trigger **los copia desde las filas fuente**, ignorando lo que mande el cliente. Así el informe es reproducible y el insumo no es manipulable; el resultado (JS) sí se confía en Lite |
| mtm_usd, mtm_cop | NUMERIC(18,2) | |
| efectividad_pct | NUMERIC(6,2) | **manual en Lite** (§5-G) |
| en_rango | BOOLEAN | contra umbrales de `empresa` en el momento del guardado |
| ori_usd, inefectivo_usd | NUMERIC(18,2) | |
| metodo_calculo | TEXT DEFAULT 'intrinseco' | Pro: `black_scholes` |
| version_motor | TEXT | p. ej. `lite-1.0` |
| created_by, created_at | | |

### 2.4 Storage

Bucket privado `soportes`. Ruta obligatoria `{empresa_id}/{cobertura_id}/{archivo}`. Políticas sobre `storage.objects`: leer si el primer segmento = `my_empresa_id()`; subir si además operador/admin; sin borrar ni sobrescribir. Las tablas guardan `soporte_path`; la UI pide una URL firmada al mostrar.

### 2.5 Funciones y triggers (resumen; todas `SECURITY DEFINER` + `SET search_path = public`, `REVOKE EXECUTE FROM anon, public`)

| Función | Para qué |
|---|---|
| `my_empresa_id()`, `my_rol()`, `is_admin()`, `is_operador_or_admin()` | helpers RLS; devuelven NULL/false si el perfil está inactivo o sin empresa |
| `hoy_bogota()` | fecha de negocio |
| `handle_new_user()` | AFTER INSERT en `auth.users` → fila en `profiles` |
| `fn_set_updated_at()` | |
| `fn_captura_insert()` | BEFORE INSERT en factura, precio_mercado, cobertura, novedad: fuerza `status='pendiente'`, `created_by=auth.uid()`, `approved_*=NULL` |
| `fn_flujo_aprobacion()` | BEFORE UPDATE en las mismas 4 tablas: solo operador/admin cambian `status`; nunca `created_by = auth.uid()`; `rechazada` exige `motivo_rechazo`; fija `approved_by/at`; tras `aprobada` bloquea cambios de contenido; el creador puede editar contenido solo mientras `pendiente` |
| `fn_cobertura_aprobada()` | AFTER UPDATE en cobertura cuando pasa a `aprobada`: inserta `apertura` en el ledger |
| `fn_novedad_aprobada()` | AFTER UPDATE en novedad cuando pasa a `aprobada`: valida por tipo, inserta transacciones, actualiza cobertura, deja la novedad en `cerrada` |
| `fn_valoracion_validar()` | BEFORE INSERT en valoracion_mtm: precios aprobados y de la fecha, pata vigente, copia snapshot, `created_by` |
| `fn_codigo_cobertura()` | `COB-AAAA-NNN` por empresa |
| `fn_validar_contraparte_tipo()` | proveedor en contratos/facturas; banco/broker/bolsa en coberturas |

No hay RPC suelto para roll-over: la atomicidad la da el trigger de aprobación de la novedad (una sola `UPDATE novedad SET status='aprobada'` desde JS). Cumple "nunca dos llamadas sueltas".

---

## 3. Matriz RLS por tabla y rol

Alcance implícito en todo: `empresa_id = my_empresa_id()` (directo o vía `EXISTS` al padre). `anon`: sin GRANT sobre ninguna tabla ni función. Perfil inactivo o sin empresa: 0 filas en todo.

| Tabla | SELECT | INSERT | UPDATE | DELETE |
|---|---|---|---|---|
| empresa | todos (su fila) | nadie | admin (su fila; trigger impide cambiar `id`, `nit`) | nadie |
| profiles | todos (misma empresa) | nadie (trigger desde auth) | admin, `id <> auth.uid()`, misma empresa; `WITH CHECK empresa_id = my_empresa_id()`; trigger: solo `rol`, `activo`, `nombre`, `empresa_id` | nadie |
| commodity, contraparte | todos | operador, admin | operador, admin | admin (FK RESTRICT protege) |
| contrato_compra | todos | operador, admin | operador, admin | admin si sin facturas/coberturas |
| factura | todos | operador, admin (trigger fuerza pendiente) | operador, admin; trigger de aprobación decide qué columnas | creador mientras `pendiente` |
| precio_mercado | todos (vía commodity) | operador, admin | operador, admin + trigger | creador mientras `pendiente` |
| cobertura | todos | operador, admin | operador, admin + trigger | creador mientras `pendiente` |
| novedad | todos | operador, admin | operador, admin + trigger | creador mientras `pendiente` |
| transaccion_derivado | todos (vía cobertura) | **nadie** (solo triggers definer) | nadie | nadie |
| valoracion_mtm | todos (vía cobertura) | operador, admin + trigger | nadie | nadie |
| storage.objects (`soportes`) | todos, prefijo de su empresa | operador, admin, prefijo de su empresa | nadie | nadie |

GRANTs a `authenticated` exactamente iguales a la matriz (sin GRANT de UPDATE/DELETE donde dice "nadie"). Regla "nadie aprueba lo propio" aplica también al administrador.

Vistas (`v_posicion_vigente`, alertas en Fase 6) se crean con `security_invoker = true` para que hereden RLS.

Checks de Fase 0 (`supabase/checks/`), solo lectura:
1. RLS activo en las 11 tablas (`pg_tables.rowsecurity`).
2. Listado de políticas: ninguna con `USING (true)` ni rol `public`.
3. GRANTs de `anon`: 0 sobre `public`. GRANTs de `authenticated` = matriz.
4. Funciones `SECURITY DEFINER` con `search_path` fijado.
5. Lectura anónima = 0 filas: snippet `fetch` para la consola del navegador con la anon key (no se puede probar desde el SQL Editor).

Plan de archivos (cada uno con su `.down.sql`): `001_base` (empresa, profiles, helpers), `002_maestros`, `003_operacion` (contrato_compra, factura, precio_mercado, cobertura), `004_ledger_y_novedad` (transaccion_derivado, novedad, valoracion_mtm, vista, motor SQL), `005_aprobacion` (triggers), `006_rls_grants`, `007_storage`, `008_seed`. Más `supabase/seed_usuarios.sql` (plantilla de roles) y `supabase/checks/00_README.md` con el orden y los resultados esperados.

Ajustes hechos al escribir el SQL respecto a este diseño:
- `novedad` se creó en 004 (necesita la FK a `transaccion_derivado`).
- `valoracion_mtm` guarda además `tipo_instrumento`, `posicion`, `delta_cot`, `umbral_min/max`; y el trigger **verifica** `mtm_usd`, `mtm_cop`, `delta_cot`, `ori_usd`, `inefectivo_usd` contra `fn_resultado_intrinseco` (tolerancia 0.01). El JS no se confía a ciegas.
- `factura` permite editar tras aprobada solo `status_pago`, `fecha_pago`, `trm_pago`, `monto_cop_pagado`, `notas`; `cobertura` solo `status_niif9`, `notas`.
- Admin puede ver y reclamar perfiles con `empresa_id IS NULL` (recién invitados). Con una sola empresa no expone nada; en Pro multiempresa se cambia por tabla de invitaciones.
- Con `auth.uid()` NULL (SQL Editor, seed) los triggers de aprobación no aplican reglas de rol: así corre el seed y así Hermann puede intervenir. Desde la API siempre hay sesión.

---

## 4. Observaciones al dominio en CLAUDE.md

### 4.1 NIIF 9: el rango 80–125% es de la NIC 39, no de la NIIF 9
NIIF 9 eliminó la prueba cuantitativa 80–125%. Exige relación económica, que el riesgo de crédito no domine y un ratio de cobertura coherente; la inefectividad se mide como la diferencia entre el cambio acumulado del instrumento y el de la partida cubierta, y en coberturas de flujo de efectivo el ORI se limita al **menor** de ambos acumulados ("lower of"). Además, en coberturas de valor razonable nada va a ORI: todo va a resultados.

Propuesta Lite: se mantiene la fórmula y los 4 casos de prueba de CLAUDE.md tal cual (cuadran exacto), pero se rotula la banda como **"banda interna de alerta"** configurable en `empresa`, no como criterio NIIF 9; se agrega `tipo_cobertura_niif9` para que Pro aplique el "lower of" y el tratamiento por tipo sin migrar datos. CLAUDE.md debería decir esto.

**Actualización 09/12/2026 (migración 012):** Lite ya aplica la regla NIIF 9. Flujo de efectivo: ORI = MTM si la efectividad acumulada ≤ 100 %; si es mayor, ORI = MTM × 100 / efectividad ("lower of") y el exceso es inefectivo. Valor razonable y no designada: ORI = 0, todo a resultados. La banda queda solo como alerta. Las valoraciones guardadas antes quedan marcadas `regla_particion = 'nic39-banda'`.

### 4.2 Signo de las posiciones para un importador
- **FX**: quien paga dólares cubre **comprando USD forward = Long USD**. El Excel registra COB-005 como `Short` y el caso 2 de CLAUDE.md usa Short (strike 4,190 > spot 4,185 ⇒ ganancia). Para un importador que pactó comprar a 4,190 con mercado en 4,185 eso es una **pérdida** de 10.5 millones, no una ganancia. La aritmética del caso 2 es correcta para una posición Short; lo que hay que fijar es la convención: `posicion` se refiere al **USD** (`Long` = compra forward de dólares) y el seed del importador debe ser `Long`. Mantengo el caso 2 como prueba de fórmula y agrego un caso 2b Long con el mismo dato para que el signo quede probado en ambos sentidos.
- **Opciones y collares**: CLAUDE.md dice "put comprada, call vendida"; ese es el collar de un **productor**. El importador compra **call** (techo al costo) y, en collar, vende **put** (piso). El caso 4 (put) es válido como prueba matemática; el motor debe cubrir call comprada, put comprada, y collar en ambos sentidos. De ahí `posicion` en collar = comprador/vendedor y `strike` (put) + `strike_2` (call).

### 4.3 Unidades: dos sistemas, no uno
Los contratos físicos y las facturas vienen en **toneladas métricas**; los instrumentos van en **bushels** (ZC, ZS: 5,000 bu/contrato) o **toneladas cortas** (ZM: 100 st/contrato, USD/st). Para calcular "% cubierto" y la liquidación hay que convertir: maíz 39.368 bu/t, soya 36.744 bu/t, torta 1.10231 st/t. CLAUDE.md pide "unidad física" en singular; propongo `unidad_fisica` (instrumento) + `unidad_comercial` (contrato) + `factor_comercial_a_fisica`. Sin esto la cobertura "80% de 3,000 t de torta" no se puede contrastar contra "33 contratos ZM".

### 4.4 `precio_mercado UNIQUE(commodity_id, fecha)` choca con el flujo de aprobación
Si los precios pasan por aprobación, varias capturas pendientes de la misma fecha son legítimas (CLAUDE.md mismo lo prevé en "índices únicos parciales"). La unicidad debe ser **parcial sobre `status='aprobada'`**, y la UI de precios usa insert/update explícitos, nunca `upsert`.

### 4.5 TRM
- Una sola TRM por fecha: fila `USDCOP` en `precio_mercado`, no una columna repetida por commodity.
- La TRM que certifica la Superfinanciera para el día D se calcula con las operaciones de D−1. `fecha` = día de **vigencia**. La UI de precios lo dice en el label.
- El MTM Lite de un forward valora contra la TRM spot, sin puntos forward ni descuento. Rótulo obligatorio "valor intrínseco" también en FX, no solo en opciones.

### 4.6 Otros vacíos
- **Efectividad** en Lite: CLAUDE.md la usa como insumo pero no dice de dónde sale. Propuesta: la digita el operador en `mtm.html` por posición (precargada con la última), rotulada "dollar-offset manual". Pro la calcula.
- **Novedad `cerrada`**: CLAUDE.md no define el estado. Propuesta en §2.2.
- **Semáforos de días**: la sección de UI fija 15/30; deben leerse de `empresa.dias_alerta_*`.
- **`factura.status` `vencida`**: derivada, nunca almacenada.
- **Fecha de negocio**: usar `hoy_bogota()`; `CURRENT_DATE` en Supabase es UTC.
- **Correos de alerta**: sin Edge Functions no hay correo en Lite; el doc técnico lo prometía. Queda explícito como no-alcance.
- **Supabase free tier** pausa el proyecto tras 7 días sin tráfico. No es error de diseño, pero hay que saberlo antes de producción.
- **Invitaciones** requieren service role: Hermann invita desde el dashboard; el admin asigna rol en `usuarios.html`.

---

## 5. Decisiones que necesito de Hermann antes de escribir SQL

| # | Decisión | Mi recomendación |
|---|---|---|
| A | ¿`precio_mercado` y `factura` pasan por aprobación? | **Sí**. Para que no frene la operación diaria: `mtm.html` muestra el MTM con precios pendientes rotulado "preliminar", pero **guardar** exige precios aprobados |
| B | ¿`contrato_compra`, `commodity`, `contraparte` sin aprobación? | **Sí**, escriben operador y admin directamente |
| C | Convención FX: `posicion` se refiere al USD; seed del importador = Long | **Confirmar** |
| D | ¿Se permite cobertura sin contrato ni factura (compra prevista) con `partida_cubierta` obligatoria y alerta "sin partida asignada"? | **Sí**; es el caso normal del FX forward contratado antes de la factura |
| E | Cantidades de cobertura en unidad del instrumento (bu, st, USD) y contratos/facturas en toneladas métricas con factor por commodity | **Confirmar** que compran en t métricas |
| F | `novedad.cerrada` = aplicada (automático al aprobar) o archivada (manual tras rechazo) | **Confirmar** o proponer otra semántica |
| G | Efectividad manual en Lite | **Confirmar** |
| H | Seed: ¿contrapartes y proveedores reales (Bancolombia, Banco de Bogotá, Marex, Cargill, ADM como en el Excel) o ficticios? | Reales si ya son los suyos; se pueden editar luego |

Con las respuestas escribo las 8 migraciones con sus reversas y los checks, y te paso el orden exacto para correrlos.

---

## 6. Ajuste 26/11/2026 · HedgeDesk dentro de la plataforma compartida

**Decisión de Hermann:** un solo proyecto Supabase aloja todas las herramientas. Cada una tiene su esquema. HedgeDesk vive en `hedge`. La identidad (empresa, perfil, acceso por app) ya existe en `core` y la usa también `ppto`.

### 6.1 Lo que ya ofrece `core` (inspeccionado con `00c`)

| Objeto | Uso para HedgeDesk |
|---|---|
| `core.empresa (id, nombre, nit, activa)` | Tenant. Reemplaza a `public.empresa` |
| `core.perfil (id = auth.users.id, empresa_id, email, nombre, activo, es_superadmin)` | Usuario. Reemplaza a `public.profiles`. Lo crea el trigger `core_on_auth_user_created` |
| `core.acceso_app (usuario_id, app_codigo, rol, activo, otorgado_por)` | Rol **por herramienta**. HedgeDesk usa `app_codigo = 'hedge'` (por confirmar con `00d`) |
| `core.app (codigo, roles text[], activa)` | Catálogo de herramientas. HedgeDesk debe estar registrada con roles `administrador, operador, consultor` |
| `core.mi_empresa_id()`, `core.mi_rol(app)`, `core.tiene_rol(app, roles[])`, `core.es_superadmin()` | Helpers de RLS que usa `ppto` |
| `core.asignar_acceso`, `core.quitar_acceso`, `core.activar_usuario` | Ruta única para dar o quitar acceso. `usuarios.html` los llama |
| `core.auditoria` + `core.fn_auditar()` | Bitácora común. Se evalúa engancharla a las tablas de `hedge` cuando se vea su código |

Todas las tablas de `core` y `ppto` tienen RLS, solo SELECT para `authenticated` y nada para `anon`. Las escrituras van por funciones `SECURITY DEFINER`.

### 6.2 Cambios al modelo de la sección 2

1. **Esquema `hedge`** con las 9 tablas de negocio: `commodity`, `contraparte`, `contrato_compra`, `factura`, `precio_mercado`, `cobertura`, `novedad`, `transaccion_derivado`, `valoracion_mtm`. Mismas columnas, reglas, triggers de aprobación y ledger inmutable ya aprobados.
2. **Se eliminan** `empresa` y `profiles` propios y el trigger `handle_new_user` sobre `auth.users`. `empresa_id` apunta a `core.empresa(id)`; `created_by` y `approved_by` apuntan a `core.perfil(id)`.
3. **Nueva `hedge.config`** (PK `empresa_id` → `core.empresa`): moneda funcional y de exposición, banda de efectividad, días de alerta, tolerancia de variación de precios. Solo la edita el administrador de HedgeDesk.
4. **Helpers propios** que envuelven a `core`, para que las políticas queden iguales a las aprobadas:
   - `hedge.mi_rol()` = `core.mi_rol('hedge')`.
   - `hedge.mi_empresa_id()` = `core.mi_empresa_id()` **solo si** `hedge.mi_rol()` no es nulo. Así, estar inscrito en la plataforma no da acceso a HedgeDesk: hace falta un acceso `hedge` activo.
   - `hedge.es_admin()`, `hedge.es_operador_o_admin()`.
   - El superadministrador de la plataforma **no** obtiene acceso automático a los datos de HedgeDesk. Necesita su acceso `hedge` como cualquiera (regla 3 de seguridad de CLAUDE.md).
5. **Usuarios y roles** se gestionan con las funciones de `core`. La regla "un admin no se edita a sí mismo" se valida contra el código de `core.fn_acceso_guard` (`00d`). Si no la cumple, se propone el ajuste a Hermann porque toca la plataforma.
6. **Escrituras**: se mantiene el modelo aprobado (INSERT/UPDATE directo sobre las tablas, protegido por políticas y triggers). `ppto` usa solo funciones RPC; ambos modelos dejan la seguridad en Postgres. El roll-over y la aprobación siguen siendo atómicos dentro del trigger.
7. **Grants**: `USAGE` del esquema `hedge` solo para `authenticated`. Misma matriz de la sección 3 sobre las tablas de `hedge`. `anon` sin nada. Privilegios por defecto del esquema revocados.
8. **RLS automático**: el event trigger `ensure_rls` solo cubre `public`; las migraciones activan RLS explícitamente en `hedge`.
9. **Storage**: bucket privado `hedge-soportes`, ruta `{empresa_id}/{entidad}/{id}/{archivo}`.
10. **API**: Hermann agrega `hedge` en Settings → API → Exposed schemas. El cliente JS usa `createClient(url, key, { db: { schema: 'hedge' } })` y `supabase.schema('core').rpc(...)` para lo de plataforma.
11. **Seed**: usa la empresa existente de `core.empresa`; no crea empresa ni pide NIT. Los accesos de prueba se dan con `core.asignar_acceso`.

### 6.3 Migraciones resultantes (reemplazan a las de `public`, nunca ejecutadas)

| Archivo | Contenido |
|---|---|
| `001_hedge_base` | esquema `hedge`, registro de la app en `core.app` si falta, `hedge.config`, helpers |
| `002_hedge_maestros` | commodity, contraparte |
| `003_hedge_operacion` | contrato_compra, factura, precio_mercado, cobertura |
| `004_hedge_ledger_y_novedad` | transaccion_derivado, novedad, valoracion_mtm, vista, motor SQL |
| `005_hedge_aprobacion` | triggers de captura, aprobación y efectos |
| `006_hedge_rls_grants` | RLS, políticas, grants |
| `007_hedge_storage` | bucket `hedge-soportes` |
| `008_hedge_seed` | datos de prueba sobre la empresa de `core` |

Única escritura fuera de `hedge`: registrar la app en `core.app` (y los accesos de prueba vía `core.asignar_acceso`). Requiere el visto bueno de Hermann porque toca la plataforma.

### 6.4 Confirmado con `00d` y ajustes finales (26/11/2026)

- La app `hedge` **ya está registrada** en `core.app` con roles `admin, operador, consultor`. La migración 001 solo verifica que exista; no escribe en `core`.
- Los roles se llaman `admin`, `operador`, `consultor` (no `administrador`).
- **Se corrige §6.2 punto 4**: `core.mi_rol()` devuelve `admin` al administrador general en cualquier app activa. HedgeDesk sigue esa regla de la plataforma en lugar de crear una excepción. El superadmin solo se asigna desde el SQL Editor (`core.fn_perfil_guard`).
- Solo el administrador general asigna, quita o bloquea accesos (`core.puede_administrar`). `usuarios.html` será una pantalla del administrador general; un `admin` de HedgeDesk que no sea administrador general no gestiona usuarios.
- "Nadie cambia sus propios permisos" ya lo garantiza `core.fn_acceso_guard`; "nadie edita su propio perfil", `core.fn_perfil_guard`.
- `hedge.es_sql_directo()` envuelve a `core.es_sql_directo()` (sin JWT o con `service_role`). Reemplaza la condición `auth.uid() IS NULL` de las migraciones anteriores.
- Auditoría: las tablas editables de `hedge` llevan `trg_90_auditoria` con `core.fn_auditar`, igual que `core` y `ppto`. El ledger y las valoraciones no, porque ya son inmutables y guardan `created_by`.
- El seed no crea empresa: usa la primera empresa activa de `core`. Sus filas van marcadas (`CT-SEED-*`, `FA-SEED-*`, tickets `SEED-*`, precios con fuente `seed`) y la reversa borra solo eso.
- Las FK de `created_by`/`approved_by` a `core.perfil` impiden borrar de Auth a un usuario que ya registró operaciones: se bloquea con `core.activar_usuario`, no se borra.
