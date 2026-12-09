# Migraciones y checks de HedgeDesk Lite

HedgeDesk vive en el esquema `hedge` del proyecto Supabase compartido. La empresa, los perfiles y los roles por app vienen de `core`. Nada de esto toca `ppto` ni las otras herramientas.

Todo se corre en el SQL Editor de Supabase, salvo el check 07, que se corre desde la consola del navegador. Cada archivo se pega completo y se corre una sola vez. Cada consulta devuelve una sola tabla.

## Orden de ejecución

| Paso | Archivo | Qué hace |
|---|---|---|
| 0 | `checks/00e_prevuelo_hedge.sql` | Solo lectura: confirma que `core` sigue igual y que `hedge` y su bucket no existen aún |
| 1 | `migrations/001_hedge_base.sql` | Crea el esquema `hedge`, la configuración y los helpers |
| 2 | `migrations/002_hedge_maestros.sql` | Commodities y contrapartes |
| 3 | `migrations/003_hedge_operacion.sql` | Contratos, facturas, precios y coberturas |
| 4 | `migrations/004_hedge_ledger_y_novedad.sql` | Ledger, novedades, valoraciones, vista y motor |
| 5 | `migrations/005_hedge_aprobacion.sql` | Triggers de aprobación y auditoría |
| 6 | `migrations/006_hedge_rls_grants.sql` | RLS, políticas y permisos |
| 7 | `migrations/007_hedge_storage.sql` | Bucket privado `hedge-soportes` |
| 8 | `migrations/008_hedge_seed.sql` | Datos de prueba sobre la empresa de `core` |
| 9 | Dashboard → Settings → API → Exposed schemas | Agregar `hedge` y guardar |
| 10 | Authentication → Users → Add user | Crear el usuario operador y el consultor de prueba |
| 11 | `seed_usuarios.sql` | Darles acceso a `hedge` (editar los correos antes) |
| 12 | `migrations/009_hedge_alertas.sql` | Vista de alertas (fase 6) |
| 13 | `migrations/010_hedge_usuarios.sql` | Nombres de usuarios y "por aprobar" sin lo propio (fase 7) |
| 14 | `migrations/011_hedge_limpieza_operacion.sql` | **Solo al pasar a operación real:** respalda en `hedge_respaldo` y borra la operación de prueba |
| 15 | `migrations/012_hedge_particion_niif9.sql` | Partición NIIF 9 ("lower of" en flujo de efectivo; valor razonable a resultados). Después: checks 05 y 11 |
| 16 | `migrations/013_hedge_asignacion_cobertura.sql` | Asignación y reasignación de coberturas, facturas anuladas, pago con lo usado (parte B). Después: checks 12 y 11 |

Si una migración falla a mitad, corre su `.down.sql` y vuelve a correrla. Para deshacer todo: los `.down.sql` en orden inverso, de 008 a 001.

## Checks

| Archivo | Cuándo | Resultado esperado |
|---|---|---|
| `00_inventario.sql` | Histórico: estado inicial de `public` | Ya corrido el 26/11/2026: `public` vacío |
| `00b_objetos_ajenos.sql` | Histórico | Ya corrido: triggers de `core` sobre `auth.users` |
| `00c_esquemas_core_ppto.sql` | Histórico | Ya corrido: estructura de `core` y `ppto` |
| `00d_core_detalle.sql` | Histórico | Ya corrido: apps, empresa y funciones de `core` |
| `00e_prevuelo_hedge.sql` | Antes del paso 1 | `ok` en true en las 18 filas |
| `01_rls_activo.sql` | Después del paso 6 | 10 tablas, todas con RLS |
| `02_politicas.sql` | Después del paso 7 | Ninguna política abierta; comandos por tabla según el archivo |
| `03_grants.sql` | Después del paso 6 | anon sin nada; authenticated según la matriz del archivo |
| `04_funciones.sql` | Después del paso 5 | Ninguna función sin `search_path` |
| `05_motor_casos.sql` (requiere 012) | Después del paso 4 | Columna `cuadra` en true en todas las filas |
| `06_seed.sql` | Después del paso 8 | Conteos y MTM del archivo |
| `07_lectura_anonima.md` | Después del paso 9 | Todo `permission denied`, nunca 200 |
| `08_accesos.sql` | Después del paso 11 | Tú como admin, operador y consultor con su rol |
| `09_alertas.sql` | Después de la migración 009 | Vista con security_invoker, sin acceso anon, alertas del día |
| `10_usuarios.sql` | Después de la migración 010 | Función SECURITY DEFINER con search_path vacío, sin acceso anon |
| `11_seguridad.sql` | Antes de producción (fase 8) | Columna `ok` en true en todas las filas. Escribe y deshace: no deja nada |
| `12_asignacion.sql` | Después de la migración 013 | Columna `ok` en true en las 27 filas. Escribe y deshace: no deja nada |

Pégame la salida de cada uno.
