# Checks de la Fase 0

Todo se corre en el SQL Editor de Supabase (como `postgres`, que no está sujeto a RLS), salvo el check 07 que se corre desde la consola del navegador.

## Orden de ejecución de las migraciones

```
supabase/migrations/001_base.sql
supabase/migrations/002_maestros.sql
supabase/migrations/003_operacion.sql
supabase/migrations/004_ledger_y_novedad.sql
supabase/migrations/005_aprobacion.sql
supabase/migrations/006_rls_grants.sql
supabase/migrations/007_storage.sql
supabase/migrations/008_seed.sql          ← antes, reemplazar el NIT '000.000.000-0'
supabase/seed_usuarios.sql                ← después de invitar a los usuarios
```

Cada migración se pega completa y se corre una sola vez. Si una falla a mitad, corre su `.down.sql` y vuelve a correrla. Para deshacer todo: los `.down.sql` en orden inverso (008 → 001).

## Checks

| Archivo | Qué verifica | Resultado esperado |
|---|---|---|
| `00_inventario.sql` | **Correr primero, antes de cualquier migración.** Qué tablas, funciones, políticas, triggers, grants, buckets, usuarios y datos existen, comparado con la Fase 0 | La fila VEREDICTO dice desde dónde seguir |
| `00b_objetos_ajenos.sql` | Código de los triggers sobre `auth.users`, event triggers, funciones de public y esquemas no estándar | Ninguno debe escribir en tablas de public que crea HedgeDesk |
| `00c_esquemas_core_ppto.sql` | Tablas, columnas, RLS, políticas, privilegios y funciones de los esquemas `core` y `ppto` de la otra app | Insumo para decidir convivencia o integración |
| `00d_core_detalle.sql` | Apps registradas, empresa, perfiles con accesos, restricciones, triggers y código de las funciones de `core` | Insumo para escribir las migraciones de `hedge` |
| `01_rls_activo.sql` | RLS activo en las 11 tablas | 0 filas |
| `02_politicas.sql` | Ninguna política abierta (`USING (true)`) ni para `public`/`anon`; conteo por tabla | 0 filas en la segunda consulta |
| `03_grants.sql` | `anon` sin privilegios; matriz de `authenticated` | 0 filas para anon; matriz igual a `docs/fase0-diseno.md` §3 |
| `04_funciones.sql` | Funciones `SECURITY DEFINER` con `search_path` fijado; triggers instalados | 0 filas en la primera consulta |
| `05_motor_casos.sql` | Los 4 casos de prueba del motor en SQL | Valores exactos indicados en el archivo |
| `06_seed.sql` | Conteos del seed y MTM esperado de las 4 posiciones vigentes | Valores indicados en el archivo |
| `07_lectura_anonima.md` | Lectura e inserción anónima con la anon key | Ningún 200 con filas; todo `permission denied` |

Devuélveme la salida de cada uno (copiar y pegar basta).
