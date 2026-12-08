// HedgeDesk Lite · Conexión al proyecto Supabase compartido.
// La publishable key es pública por diseño: va en el navegador de todos modos.
// Lo que protege los datos es RLS + GRANT en Postgres (supabase/migrations/006).
// NUNCA pongas aquí la secret key ni la service_role.
export const SUPABASE_URL = 'https://vmzdfmwvgrqwoglevtqd.supabase.co';
export const SUPABASE_KEY = 'sb_publishable_bUwXn3CLAOX3CONI3io-Nw_NTqeqAo9';
export const ZONA_NEGOCIO = 'America/Bogota';
