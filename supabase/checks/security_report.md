# Reporte de seguridad final · HedgeDesk Lite

**Fecha:** 09/12/2026 · **Proyecto:** Supabase compartido (esquema `hedge`) · **Resultado: aprobado, sin hallazgos abiertos.**

La prueba se hizo de dos formas complementarias:

1. **SQL** (`supabase/checks/11_seguridad.sql`, corrido por Hermann en el SQL Editor): se hace pasar por cada usuario con su JWT simulado y prueba 27 operaciones por persona. Cada prueba se deshace sola (subbloque que termina en error a propósito), así que no dejó datos; se comprobó después que no quedó ningún rastro.
2. **Navegador** (consola, con la publishable key, la misma que usa la app): sin sesión y luego con sesión de admin, operador y consultor, contra la API REST real de Supabase. Solo intentos que no cambian datos aunque pasaran.

Usuarios: admin = administrador general de la plataforma; operador y consultor = usuarios de prueba con su rol en `hedge`.

## 1. Check SQL 11 · 108 de 108 pruebas en `ok = true`

Esperado: **lee** = la consulta funciona · **permite** = la escritura pasa · **niega** = 42501 o 0 filas · **trigger** = lo rechaza un trigger de negocio (P0001).

| Prueba | Admin | Operador | Consultor | Sin sesión |
|---|---|---|---|---|
| Leer las 10 tablas, `v_posicion_vigente`, `v_alerta`, `usuarios_empresa()` | lee ✅ | lee ✅ | lee ✅ | 42501 schema hedge ✅ |
| Leer `core.perfil` | lee (3) ✅ | lee (solo el propio) ✅ | lee (solo el propio) ✅ | 42501 schema core ✅ |
| Insertar contraparte | permite ✅ | permite ✅ | 42501 RLS ✅ | 42501 ✅ |
| Insertar precio de mercado | permite ✅ | permite ✅ | 42501 RLS ✅ | 42501 ✅ |
| Aprobar un precio propio | P0001 ✅ | P0001 ✅ | 42501 RLS ✅ | 42501 ✅ |
| Aprobar una novedad propia | P0001 ✅ | P0001 ✅ | 42501 RLS ✅ | 42501 ✅ |
| Aprobar la factura que creó el operador | permite ✅ | P0001 (es suya) ✅ | 0 filas ✅ | 42501 ✅ |
| Modificar `config` | permite ✅ | 0 filas ✅ | 0 filas ✅ | 42501 ✅ |
| Insertar en el ledger (`transaccion_derivado`) | 42501 ✅ | 42501 ✅ | 42501 ✅ | 42501 ✅ |
| Modificar / borrar el ledger | 42501 ✅ | 42501 ✅ | 42501 ✅ | 42501 ✅ |
| Modificar / borrar `valoracion_mtm` | 42501 ✅ | 42501 ✅ | 42501 ✅ | 42501 ✅ |
| Borrar una cobertura aprobada | 0 filas ✅ | 0 filas ✅ | 0 filas ✅ | 42501 ✅ |
| Cambiarse el propio rol (`core.asignar_acceso`) | P0001 ✅ | 42501 ✅ | 42501 ✅ | 42501 ✅ |

Mensajes obtenidos (textuales): *"No puedes aprobar ni rechazar un registro que tú mismo creaste"*, *"No puedes cambiar tus propios permisos."*, *"Solo el administrador general asigna permisos."*, *"permission denied for table transaccion_derivado"*, *"new row violates row-level security policy"*.

## 2. Navegador con la publishable key

### Sin sesión

| Operación | Esperado | Obtenido |
|---|---|---|
| Leer las 12 tablas y vistas de `hedge` | Denegado | 401 · permission denied for schema hedge ✅ |
| Insertar contraparte | Denegado | 401 ✅ |
| Modificar / borrar `valoracion_mtm` | Denegado | 401 ✅ |
| RPC `usuarios_empresa` | Denegado | 401 ✅ |
| Leer `core.perfil` | Denegado | 401 · permission denied for schema core ✅ |
| Listar Storage `hedge-soportes` | Nada visible | 200 · lista vacía ✅ |

### Con sesión

| Operación | Admin | Operador | Consultor |
|---|---|---|---|
| Leer las 12 tablas y vistas | Todas ✅ | Todas ✅ | Todas ✅ |
| Modificar `valoracion_mtm` | 403 42501 ✅ | 403 42501 ✅ | 403 42501 ✅ |
| Borrar `valoracion_mtm` | 403 42501 ✅ | 403 42501 ✅ | 403 42501 ✅ |
| Insertar / modificar / borrar en el ledger | 403 42501 ✅ | 403 42501 ✅ | 403 42501 ✅ |
| Aprobar una factura propia | — | 400 P0001 ✅ | — |
| Aprobar facturas pendientes | — | — | 0 filas ✅ |
| Insertar contraparte / novedad | — | — | 403 42501 ✅ |
| Modificar coberturas | — | — | 0 filas ✅ |
| Modificar `config` | — | 0 filas ✅ | — |
| Cambiarse rol / perfil | 400 P0001 ✅ | 403 42501 ✅ | 403 42501 ✅ |

Pruebas de fases anteriores que complementan este reporte (ver "Estado actual" en `CLAUDE.md`): autoaprobación de precio (fase 2), de cobertura y novedad (fases 3 y 5), objetivo NIIF 9 corto → 23514 (fase 3), cifra de MTM manipulada → P0001 "no cuadra" y duplicado → 23505 (fase 4), factura duplicada → 409 (fase 5).

## 3. Cabeceras HTTP (`vercel.json`)

Aplicadas en local con `tools/servidor_local.py` (mismas cabeceras) y recorridas las 11 pantallas más `tests/mtm.test.html` con sesión de admin: **ningún bloqueo de la Content-Security-Policy** en consola; el motor cuadra (17 casos, 32 comprobaciones).

| Cabecera | Valor |
|---|---|
| Content-Security-Policy | `default-src 'self'`; scripts de este sitio y jsDelivr; estilos de este sitio, jsDelivr y Google Fonts; conexiones solo a este sitio, al proyecto Supabase y a jsDelivr; `object-src 'none'`; `frame-ancestors 'none'` |
| X-Frame-Options | `DENY` |
| X-Content-Type-Options | `nosniff` |
| Referrer-Policy | `strict-origin-when-cross-origin` |
| Permissions-Policy | cámara, micrófono, ubicación, pagos y USB apagados |
| Strict-Transport-Security | `max-age=31536000` |
| Cache-Control | `no-cache` (revalida cada archivo en cada carga) |

## 4. Hallazgo corregido en esta fase

Vercel publicaba todo el repositorio: `https://hedgedesk-lite.vercel.app/supabase/migrations/…sql` y `/CLAUDE.md` respondían 200. No contenían claves (la publishable key es pública por diseño y la seguridad vive en Postgres), pero exponían el diseño interno y datos del negocio. Se agregó `.vercelignore` para que solo se publiquen las pantallas, `assets/` y `tests/`. Verificación después del despliegue: esas rutas deben responder 404.

## 5. Riesgos aceptados en Lite

| Tema | Situación | Mitigación / camino |
|---|---|---|
| `'unsafe-inline'` en la CSP | Las pantallas tienen su JavaScript dentro del `.html` | Sin datos de terceros pintados sin escapar (todo pasa por `esc()`); en Pro mover los scripts a archivos y quitarlo |
| Una sola empresa | No se pudo probar el aislamiento entre empresas con datos reales | Las políticas filtran por `hedge.mi_empresa_id()` en todas las tablas; probar con una segunda empresa antes de ser multiempresa |
| Bloquear un usuario | Lo bloquea en toda la plataforma, no solo en HedgeDesk | La pantalla lo advierte; para solo HedgeDesk usar "Quitar acceso" |
| Correos de Supabase | Límite por hora del SMTP incluido | Configurar SMTP propio si se necesitan más invitaciones |
| `'Send invitation'` del panel | Lleva a otra herramienta (Site URL compartido) | Alta documentada en el README: Add user + "Enviar enlace" de HedgeDesk |
