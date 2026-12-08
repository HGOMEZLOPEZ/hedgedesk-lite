// ============================================================
// HedgeDesk Lite · Cliente Supabase, sesión, guardias de rol y formateadores
// Toda la seguridad vive en Postgres (RLS + GRANT). Lo que hace este archivo
// con roles es solo comodidad visual: mostrar u ocultar.
// ============================================================
import { createClient } from 'https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2/+esm';
import { SUPABASE_URL, SUPABASE_KEY, ZONA_NEGOCIO } from './_config.js';

export const supabase = createClient(SUPABASE_URL, SUPABASE_KEY, {
  db: { schema: 'hedge' },
  auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: true },
});

export const ROLES = {
  admin: 'Administrador',
  operador: 'Operador',
  consultor: 'Consultor',
};

// ------------------------------------------------------------
// Sesión y acceso
// ------------------------------------------------------------

/**
 * Lee quién es el usuario y qué puede hacer en HedgeDesk.
 * El rol lo responde Postgres (hedge.mi_rol), no el navegador.
 * @returns {Promise<{estado: 'sin_sesion'|'inactivo'|'sin_empresa'|'sin_acceso'|'ok', user?, perfil?, rol?, esSuperadmin?, empresa?}>}
 */
export async function leerAcceso() {
  const { data: { session } } = await supabase.auth.getSession();
  if (!session) return { estado: 'sin_sesion' };
  const user = session.user;

  const [perfilR, rolR] = await Promise.all([
    supabase.schema('core').from('perfil')
      .select('id, email, nombre, activo, es_superadmin, empresa_id')
      .eq('id', user.id).maybeSingle(),
    supabase.rpc('mi_rol'),
  ]);
  if (rolR.error) throw new ErrorApp('No se pudo consultar tu rol en HedgeDesk.', rolR.error);
  const perfil = perfilR.data ?? null;
  const rol = rolR.data ?? null;

  if (!rol) {
    if (perfil && perfil.activo === false) return { estado: 'inactivo', user, perfil };
    if (perfil && !perfil.empresa_id) return { estado: 'sin_empresa', user, perfil };
    return { estado: 'sin_acceso', user, perfil };
  }

  let empresa = null;
  if (perfil?.empresa_id) {
    const { data } = await supabase.schema('core').from('empresa')
      .select('id, nombre').eq('id', perfil.empresa_id).maybeSingle();
    empresa = data ?? null;
  }
  return { estado: 'ok', user, perfil, rol, esSuperadmin: perfil?.es_superadmin === true, empresa };
}

export const MENSAJE_ACCESO = {
  inactivo: 'Tu usuario está inactivo en la plataforma. Pídele al administrador general que lo active.',
  sin_empresa: 'Tu usuario no tiene empresa asignada en la plataforma. Pídele al administrador general que te la asigne.',
  sin_acceso: 'Tu usuario existe en la plataforma, pero no tiene acceso a HedgeDesk. Pídele al administrador general que te asigne un rol (admin, operador o consultor).',
};

export const puedeEscribir = (rol) => rol === 'admin' || rol === 'operador';
export const esAdmin = (rol) => rol === 'admin';

export async function cerrarSesion() {
  await supabase.auth.signOut();
  location.replace(rutaApp('index.html'));
}

// Ruta relativa a la raíz de la app (sirve igual en local y en Vercel)
export function rutaApp(archivo) {
  const base = location.pathname.replace(/[^/]*$/, '');
  return base + archivo;
}

// ------------------------------------------------------------
// Errores: qué pasó y qué hacer
// ------------------------------------------------------------
export class ErrorApp extends Error {
  constructor(mensaje, causa) {
    super(mensaje);
    this.causa = causa;
  }
}

/** Traduce un error de Supabase/Postgres a un mensaje útil en español. */
export function mensajeError(err, contexto = '') {
  if (!err) return '';
  const pre = contexto ? contexto + ': ' : '';
  if (err instanceof ErrorApp) {
    return err.message + (err.causa ? ' ' + mensajeError(err.causa) : '');
  }
  const msg = err.message || String(err);
  if (/Failed to fetch|NetworkError|Load failed/i.test(msg)) {
    return pre + 'No hay conexión con la base de datos. Revisa tu internet e inténtalo de nuevo.';
  }
  switch (err.code) {
    case '42501':
      return pre + 'No tienes permiso para esta acción con tu rol actual. Si crees que deberías, pídeselo al administrador general.';
    case '23505':
      return pre + 'Ya existe un registro con esos datos. ' + (err.details || '');
    case '23503':
      return pre + 'El registro hace referencia a otro que no existe o no puedes ver. ' + (err.details || '');
    case '23514':
      return pre + 'Un dato no cumple las reglas: ' + (err.details || msg);
    case 'PGRST116':
      return pre + 'No se encontró el registro, o no tienes alcance para verlo.';
    case 'P0001':
      return pre + msg; // RAISE EXCEPTION de nuestros triggers: ya viene en español
    default:
      return pre + msg + (err.hint ? ' (' + err.hint + ')' : '');
  }
}

/** Lee todas las filas de una consulta paginando (Supabase corta en 1,000 sin avisar). */
export async function leerTodo(construir, tam = 1000) {
  const filas = [];
  for (let desde = 0; ; desde += tam) {
    const { data, error } = await construir().range(desde, desde + tam - 1);
    if (error) throw error;
    filas.push(...data);
    if (data.length < tam) return filas;
  }
}

// ------------------------------------------------------------
// Fechas (zona de negocio America/Bogota)
// ------------------------------------------------------------
export function hoyBogota() {
  // en-CA da AAAA-MM-DD
  return new Intl.DateTimeFormat('en-CA', { timeZone: ZONA_NEGOCIO, year: 'numeric', month: '2-digit', day: '2-digit' }).format(new Date());
}

/** 'AAAA-MM-DD' (o timestamptz) → 'dd/mm/aaaa'. Sin Date para no correr un día por zona horaria. */
export function fmtFecha(v) {
  if (!v) return '—';
  const s = String(v);
  if (/^\d{4}-\d{2}-\d{2}$/.test(s)) {
    const [a, m, d] = s.split('-');
    return `${d}/${m}/${a}`;
  }
  const dt = new Date(s);
  if (Number.isNaN(dt.getTime())) return s;
  const p = new Intl.DateTimeFormat('es-CO', { timeZone: ZONA_NEGOCIO, day: '2-digit', month: '2-digit', year: 'numeric' }).formatToParts(dt);
  const g = (t) => p.find(x => x.type === t).value;
  return `${g('day')}/${g('month')}/${g('year')}`;
}

/** Días entre hoy (Bogotá) y una fecha 'AAAA-MM-DD'. */
export function diasHasta(fecha) {
  const a = Date.UTC(...hoyBogota().split('-').map((x, i) => i === 1 ? x - 1 : +x));
  const b = Date.UTC(...String(fecha).slice(0, 10).split('-').map((x, i) => i === 1 ? x - 1 : +x));
  return Math.round((b - a) / 86400000);
}

export function claseDias(dias) {
  if (dias <= 15) return 'dias-rojo';
  if (dias <= 30) return 'dias-ambar';
  return '';
}

// ------------------------------------------------------------
// Números: trabajan sobre el texto decimal, sin pasar por float
// ------------------------------------------------------------
function partir(v, decimales) {
  let s = typeof v === 'number' ? (Number.isFinite(v) ? v.toFixed(Math.max(decimales, 0) + 6) : '0') : String(v ?? '0').trim();
  const neg = s.startsWith('-');
  s = s.replace(/^[+-]/, '');
  let [ent, fr = ''] = s.split('.');
  ent = ent.replace(/^0+(?=\d)/, '') || '0';
  // redondeo mitad lejos de cero sobre el texto
  if (fr.length > decimales) {
    const sube = fr[decimales] >= '5';
    fr = fr.slice(0, decimales);
    if (sube) {
      const todo = (BigInt(ent + fr) + 1n).toString().padStart(decimales + 1, '0');
      ent = decimales ? todo.slice(0, -decimales) : todo;
      fr = decimales ? todo.slice(-decimales) : '';
    }
  } else {
    fr = fr.padEnd(decimales, '0');
  }
  const cero = /^0*$/.test(ent + fr);
  return { neg: neg && !cero, ent, fr };
}
const agrupar = (ent, sep) => ent.replace(/\B(?=(\d{3})+(?!\d))/g, sep);

/** Número en formato USD: 1,234,567.89 */
export function fmtNum(v, decimales = 0) {
  if (v === null || v === undefined || v === '') return '—';
  const { neg, ent, fr } = partir(v, decimales);
  return (neg ? '-' : '') + agrupar(ent, ',') + (fr ? '.' + fr : '');
}
/** USD: $1,234,567 */
export function fmtUSD(v, decimales = 0) {
  if (v === null || v === undefined || v === '') return '—';
  const { neg, ent, fr } = partir(v, decimales);
  return (neg ? '-' : '') + '$' + agrupar(ent, ',') + (fr ? '.' + fr : '');
}
/** COP: $1.234.567.890 */
export function fmtCOP(v, decimales = 0) {
  if (v === null || v === undefined || v === '') return '—';
  const { neg, ent, fr } = partir(v, decimales);
  return (neg ? '-' : '') + '$' + agrupar(ent, '.') + (fr ? ',' + fr : '');
}
/** Clase de color por signo (MTM verde > 0, rojo < 0) */
export function claseSigno(v) {
  const s = String(v ?? '').trim();
  if (!s || /^[+-]?0*\.?0*$/.test(s)) return '';
  return s.startsWith('-') ? 'negativo' : 'positivo';
}

/** Escapa texto para insertarlo en HTML */
export function esc(v) {
  return String(v ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
}
