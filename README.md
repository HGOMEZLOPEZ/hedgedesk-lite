# HedgeDesk Lite

Administración de coberturas de commodities (maíz, soya, torta de soya) y de dólar (USD/COP) para Santa Anita Nápoles S.A.
Registra los instrumentos contratados, los contrasta con el contrato o la factura que cubren, valora el MTM diario con partición NIIF 9 y produce alertas e informes imprimibles.

Patrón central: **varios capturan → otro aprueba → lo aprobado alimenta MTM, alertas e informes.**
El contexto completo del proyecto y las decisiones están en [`CLAUDE.md`](CLAUDE.md) y [`docs/fase0-diseno.md`](docs/fase0-diseno.md).

## Cómo está armado

| Capa | Qué es |
|---|---|
| Pantallas | Un `.html` por pantalla, JavaScript sin frameworks (ES modules), sin build |
| Base de datos | Supabase (Postgres), esquema `hedge` del proyecto compartido de la plataforma |
| Seguridad | RLS, GRANT y triggers en Postgres. Ocultar botones en la pantalla es solo comodidad |
| Identidad | Esquema `core` de la plataforma (empresa, perfiles, rol por herramienta). HedgeDesk no lo modifica |
| Hosting | Vercel estático conectado a GitHub (`main` se despliega solo) |
| PDF | `window.print()` con estilos de impresión |

```
assets/_config.js      URL de Supabase y publishable key (pública por diseño)
assets/_supabase.js    cliente, sesión, rol, formatos
assets/_layout.js      barra superior, campana, menú
assets/_mtm.js         motor de valoración (valor intrínseco, decimal exacto)
assets/_alertas.js     lectura de la vista hedge.v_alerta
assets/_ui.js          diálogos, avisos, campos
supabase/migrations/   SQL numerado, cada uno con su .down.sql
supabase/checks/       consultas de verificación (solo lectura, salvo donde se indica)
tests/mtm.test.html    pruebas del motor (abrir en el navegador)
tools/servidor_local.py  servidor de desarrollo con las cabeceras de vercel.json
vercel.json            caché y cabeceras de seguridad
.vercelignore          lo que no se publica (SQL, documentos, herramientas)
```

## Base de datos (Supabase)

Todo el SQL se corre a mano en **SQL Editor**, un archivo a la vez, y después su check.
Orden y resultado esperado de cada paso: [`supabase/checks/00_README.md`](supabase/checks/00_README.md).

| Migración | Qué hace |
|---|---|
| 001 – 008 | Esquema, tablas, ledger, aprobación, RLS y grants, Storage, datos de prueba |
| 009 | Vista de alertas `hedge.v_alerta` |
| 010 | Nombres de usuarios de la empresa y ajuste de "por aprobar" |
| 011 | Limpieza de la operación de prueba (respalda antes; ver abajo) |

Configuración del proyecto que HedgeDesk necesita:

1. **Settings → API → Exposed schemas:** debe incluir `hedge`.
2. **Authentication → URL Configuration → Redirect URLs:** `https://hedgedesk-lite.vercel.app/index.html` y, para desarrollo, `http://127.0.0.1:5500/index.html`.
3. **No cambiar el Site URL.** Pertenece a otra herramienta de la plataforma (presupuesto-avicola). Por eso las invitaciones del panel de Supabase llevan allá; HedgeDesk usa su propio enlace (ver "Usuarios").
4. **Storage:** bucket privado `hedge-soportes` (lo crea la migración 007).

Nunca pongas la secret key ni la `service_role` en el repositorio. La publishable key de `assets/_config.js` es pública por diseño.

## Despliegue (Vercel)

1. El repositorio `HGOMEZLOPEZ/hedgedesk-lite` está conectado a Vercel: cada push a `main` publica en https://hedgedesk-lite.vercel.app.
2. Configuración del proyecto en Vercel: *Framework preset* **Other**, sin *Build command*, *Output directory* la raíz. No hay variables de entorno.
3. `vercel.json` agrega:
   - `Cache-Control: no-cache`: el navegador revalida cada archivo, así nadie se queda con un `.js` viejo después de un despliegue.
   - Cabeceras de seguridad: `Content-Security-Policy` (solo este sitio, Supabase, jsDelivr y Google Fonts), `X-Frame-Options: DENY`, `nosniff`, `Referrer-Policy`, `Permissions-Policy` y HSTS.
4. `.vercelignore` deja fuera de la publicación `supabase/`, `docs/`, `tools/`, `CLAUDE.md` y este README: en Vercel solo se sirven las pantallas, `assets/` y `tests/`.
5. Si se agrega otro servicio externo (otra CDN, otro proyecto Supabase), hay que sumarlo a la `Content-Security-Policy` o el navegador lo bloqueará. El error aparece en la consola como *Refused to load…*.
6. Después de cada despliegue: abrir la app, entrar y revisar la consola del navegador (F12) sin errores rojos.

## Desarrollo local

```powershell
python tools/servidor_local.py
```

Abre http://127.0.0.1:5500. El servidor no guarda caché y aplica las mismas cabeceras de `vercel.json`, así lo que funciona en local funciona en Vercel.
Las pruebas del motor están en http://127.0.0.1:5500/tests/mtm.test.html (todas deben salir en verde).

## Usuarios

Los gestiona solo el **administrador general** de la plataforma, en la pantalla **Usuarios**. Roles en HedgeDesk: `admin`, `operador` (captura y aprueba lo de otros) y `consultor` (solo lectura). Nadie puede cambiar sus propios permisos.

Para agregar a alguien:

1. Supabase → **Authentication → Users → Add user → Create new user**: correo, una contraseña temporal cualquiera y *Auto Confirm User*. **No** uses "Send invitation".
2. En HedgeDesk → **Usuarios** → Actualizar → **Asignar rol**.
3. **Enviar enlace**: le llega un correo que abre HedgeDesk para definir su contraseña. Supabase limita los correos por hora; si no llega, esperar.

Para retirar a alguien: **Quitar acceso** (solo HedgeDesk) o **Bloquear** (toda la plataforma). No se borra de Auth si ya registró operaciones: sus registros lo referencian.

## Seguridad

- RLS en todas las tablas de `hedge`; `anon` no tiene acceso al esquema.
- Aprobación forzada por triggers: lo que entra queda pendiente y nadie aprueba lo que creó.
- Ledger (`transaccion_derivado`) y valoraciones (`valoracion_mtm`) inmutables: se corrigen con una novedad compensatoria.
- Prueba de seguridad final: [`supabase/checks/security_report.md`](supabase/checks/security_report.md) (check SQL `11_seguridad.sql` + pruebas desde el navegador con cada rol).

## Pasar a operación real

1. Correr `supabase/migrations/011_hedge_limpieza_operacion.sql`: respalda toda la operación en el esquema `hedge_respaldo` y la borra. Conserva commodities, contrapartes (salvo la de prueba) y configuración. Su `.down.sql` la restaura desde el respaldo.
2. Vaciar los soportes de prueba en Supabase → **Storage → hedge-soportes** (borrar la carpeta de la empresa).
3. Decidir qué pasa con los usuarios de prueba (`+operador`, `+consultor`).
4. Cuando todo esté bien, el respaldo se puede eliminar con `DROP SCHEMA hedge_respaldo CASCADE;`.

## Si algo falla

| Síntoma | Causa probable |
|---|---|
| "No tienes acceso a HedgeDesk" | El usuario no tiene rol `hedge` o está bloqueado: revisar en Usuarios |
| Pantallas vacías sin error | RLS funcionando: el usuario no tiene empresa o acceso. Diagnosticar en el SQL Editor |
| `permission denied for schema hedge` | `hedge` no está en Exposed schemas, o se está usando sin sesión |
| Una lista se corta en 1,000 filas | Consulta sin paginar: usar `leerTodo` de `_supabase.js` |
| *Refused to load…* en la consola | Falta el host en la `Content-Security-Policy` de `vercel.json` |
| El correo de contraseña lleva a otra app | Se usó "Send invitation" del panel; usar "Enviar enlace" de HedgeDesk |
