# Check 07 · Lectura anónima del esquema hedge = 0 filas

No se puede correr en el SQL Editor (ahí eres `postgres`). Se corre desde la consola del navegador (F12 → Console) en cualquier página, con la llave pública del proyecto: la **publishable key** (`sb_publishable_...`, Settings → API Keys) o la **anon key** legada (`eyJ...`). Nunca la secret ni la service_role. La anon key es pública por diseño y es la misma para todas las herramientas de la plataforma; lo que protege es RLS + GRANT.

Requisito: `hedge` ya agregado en Settings → API → Exposed schemas.

Reemplaza `URL` (sin `/rest/v1/`) y `KEY` y pega el bloque completo. Solo se manda el header `apikey`: una publishable key no es un JWT y en `Authorization` daría un 401 falso que no prueba nada.

```js
const URL = 'https://XXXXXXXX.supabase.co';
const KEY = 'sb_publishable_...';
const h = (extra = {}) => ({ apikey: KEY, 'Accept-Profile': 'hedge', ...extra });
const tablas = ['config','commodity','contraparte','contrato_compra','factura','precio_mercado',
                'cobertura','novedad','transaccion_derivado','valoracion_mtm','v_posicion_vigente'];
for (const t of tablas) {
  const r = await fetch(`${URL}/rest/v1/${t}?select=*&limit=1`, { headers: h() });
  console.log('SELECT', t, r.status, (await r.text()).slice(0, 120));
}
const ins = await fetch(`${URL}/rest/v1/commodity`, {
  method: 'POST',
  headers: h({ 'Content-Type': 'application/json', 'Content-Profile': 'hedge' }),
  body: JSON.stringify({ codigo: 'HACK', nombre: 'hack', tipo: 'agricola', unidad_fisica: 'bu', unidad_cotizacion: 'x', factor_a_usd: 1, unidad_comercial: 't' })
});
console.log('INSERT commodity', ins.status, (await ins.text()).slice(0, 160));
const rpc = await fetch(`${URL}/rest/v1/rpc/mi_empresa_id`, {
  method: 'POST', headers: h({ 'Content-Type': 'application/json', 'Content-Profile': 'hedge' }), body: '{}'
});
console.log('RPC mi_empresa_id', rpc.status, (await rpc.text()).slice(0, 120));
```

## Resultado esperado

| Llamada | Esperado |
|---|---|
| `SELECT` de cada tabla y de la vista | `401` o `403` con `permission denied for schema hedge`. **Nunca** `200` |
| `INSERT commodity` | `401`/`403` `permission denied for schema hedge` |
| `RPC mi_empresa_id` | `401`/`403`/`404` |

Si sale `406` con "The schema must be one of the following", falta agregar `hedge` en Exposed schemas: agrégalo y repite.

Copia la salida de la consola y pégamela.
