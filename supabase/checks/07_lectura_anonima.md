# Check 07 · Lectura anónima = 0 filas

Este check no se puede correr en el SQL Editor (ahí eres `postgres`). Se corre desde la consola del navegador (F12 → Console) en cualquier página, con la **anon key** del proyecto (Settings → API). La anon key es pública por diseño; lo que protege es RLS + GRANT.

Reemplaza `URL` y `KEY` y pega el bloque completo:

```js
const URL = 'https://XXXXXXXX.supabase.co';
const KEY = 'eyJ...anon...';
const tablas = ['empresa','profiles','commodity','contraparte','contrato_compra','factura',
                'precio_mercado','cobertura','novedad','transaccion_derivado','valoracion_mtm','v_posicion_vigente'];
for (const t of tablas) {
  const r = await fetch(`${URL}/rest/v1/${t}?select=*&limit=1`, { headers: { apikey: KEY, Authorization: `Bearer ${KEY}` } });
  console.log('SELECT', t, r.status, (await r.text()).slice(0, 120));
}
const ins = await fetch(`${URL}/rest/v1/commodity`, {
  method: 'POST',
  headers: { apikey: KEY, Authorization: `Bearer ${KEY}`, 'Content-Type': 'application/json' },
  body: JSON.stringify({ codigo: 'HACK', nombre: 'hack', tipo: 'agricola', unidad_fisica: 'bu', unidad_cotizacion: 'x', factor_a_usd: 1, unidad_comercial: 't' })
});
console.log('INSERT commodity', ins.status, (await ins.text()).slice(0, 160));
const rpc = await fetch(`${URL}/rest/v1/rpc/my_empresa_id`, { method: 'POST', headers: { apikey: KEY, Authorization: `Bearer ${KEY}`, 'Content-Type': 'application/json' }, body: '{}' });
console.log('RPC my_empresa_id', rpc.status, (await rpc.text()).slice(0, 120));
```

## Resultado esperado

| Llamada | Esperado |
|---|---|
| `SELECT` de cada tabla y de la vista | status `401` o `403` con `permission denied for table …` (o `for view`). **Nunca** `200` con `[...]` que tenga filas |
| `INSERT commodity` | `401`/`403` `permission denied for table commodity` |
| `RPC my_empresa_id` | `401`/`403`/`404` (anon no puede ejecutarla) |

Un `200` con `[]` vacío también sería sospechoso: significaría que anon tiene GRANT y solo RLS lo frena. Con esta migración anon no tiene GRANT, así que el error debe ser `permission denied`.

Copia la salida de la consola y pégamela.
