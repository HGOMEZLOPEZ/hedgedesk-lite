Vamos a construir HedgeDesk Lite completo. Lee CLAUDE.md de principio a fin; es la fuente de verdad del proyecto.

Contexto rápido: soy Tesorero de una empresa avícola colombiana que importa maíz, soya y torta de soya y paga en dólares. Necesito registrar las coberturas contratadas (futuros, opciones, collares, swaps, forwards de dólar), contrastarlas contra la factura en USD o el contrato de commodity que cubren, y ver la liquidación de cada caso con precios del día. Seremos hasta 5 usuarios con 3 roles.

Cómo vamos a trabajar:
- Yo corro todo el SQL en Supabase y te devuelvo los resultados. Tú escribes los archivos SQL y nunca asumes que ya se corrieron.
- Tú construyes el frontend en HTML + JS vanilla, sin npm ni build, y lo verificas.
- Una fase a la vez. Al iniciar cada fase dame un plan corto y espera mi aprobación. Al cerrarla, dime exactamente qué probar y actualiza "Estado actual" en CLAUDE.md.
- Calidad sobre velocidad: seguridad en Postgres, cálculos con pruebas que cuadran exacto, mensajes de error útiles.

Empecemos por la Fase 0. Antes de escribir SQL:
1. Revisa si hay un hedgedesk_schema.sql en la carpeta; si existe, audítalo contra CLAUDE.md y lista diferencias y riesgos.
2. Propón el modelo de datos final tabla por tabla (campos, tipos, FKs, constraints, quién lo crea, si pasa por aprobación).
3. Propón la matriz de políticas RLS por tabla y rol.
4. Señala cualquier cosa de CLAUDE.md que te parezca incorrecta o incompleta para el dominio (unidades de cotización, NIIF 9, FX).

No escribas código hasta que apruebe el diseño.
