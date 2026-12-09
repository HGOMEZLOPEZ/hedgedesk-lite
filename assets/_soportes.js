// ============================================================
// HedgeDesk Lite · Soportes documentales (Supabase Storage)
// Bucket privado 'hedge-soportes' (migración 007). Ruta obligatoria:
//   {empresa_id}/{entidad}/{id}/{archivo}
// La política de Storage exige que la primera carpeta sea tu empresa y que
// seas operador o admin para subir. Nadie borra ni sobrescribe: un archivo
// subido queda. Por eso todo se valida ANTES de subir.
// ============================================================
import { supabase } from './_supabase.js';

export const BUCKET = 'hedge-soportes';
export const TIPOS_PERMITIDOS = ['application/pdf', 'image/png', 'image/jpeg'];
export const TAMANO_MAX = 10 * 1024 * 1024; // 10 MB, igual que el bucket

/** Devuelve null si el archivo sirve, o el mensaje de por qué no. */
export function validarArchivo(archivo) {
  if (!archivo) return null;
  if (!TIPOS_PERMITIDOS.includes(archivo.type)) {
    return `"${archivo.name}" es ${archivo.type || 'de un tipo desconocido'}. Solo se aceptan PDF, PNG o JPG.`;
  }
  if (archivo.size > TAMANO_MAX) {
    return `"${archivo.name}" pesa ${(archivo.size / 1048576).toFixed(1)} MB. El máximo es 10 MB.`;
  }
  if (archivo.size === 0) return `"${archivo.name}" está vacío.`;
  return null;
}

/** Nombre de archivo seguro: sin tildes, espacios ni caracteres raros. */
function nombreSeguro(nombre) {
  const limpio = nombre.normalize('NFD').replace(/[̀-ͯ]/g, '')
    .replace(/[^A-Za-z0-9._-]+/g, '_').replace(/_+/g, '_').slice(-80);
  const marca = new Date().toISOString().replace(/[-:T]/g, '').slice(0, 14);
  return `${marca}_${limpio || 'soporte'}`;
}

/**
 * Sube un soporte y devuelve su ruta (soporte_path).
 * @param {{ empresaId: string, entidad: 'cobertura'|'novedad'|'factura', id: string, archivo: File }} p
 */
export async function subirSoporte({ empresaId, entidad, id, archivo }) {
  const error = validarArchivo(archivo);
  if (error) throw new Error(error);
  if (!empresaId) throw new Error('No se conoce tu empresa: recarga la página e intenta de nuevo.');
  const ruta = `${empresaId}/${entidad}/${id}/${nombreSeguro(archivo.name)}`;
  const { error: e } = await supabase.storage.from(BUCKET).upload(ruta, archivo, { contentType: archivo.type, upsert: false });
  if (e) {
    const msg = String(e.message ?? e);
    if (/row-level security|unauthorized|403/i.test(msg)) {
      throw new Error('Storage rechazó el archivo: solo operador o administrador suben soportes, y solo a la carpeta de su empresa.');
    }
    if (/exists|duplicate/i.test(msg)) throw new Error('Ya existe un archivo con ese nombre para este registro. Cámbiale el nombre y vuelve a intentar.');
    throw new Error(`No se pudo subir "${archivo.name}": ${msg}`);
  }
  return ruta;
}

/** URL firmada (5 minutos) para abrir un soporte. */
export async function urlSoporte(ruta) {
  const { data, error } = await supabase.storage.from(BUCKET).createSignedUrl(ruta, 300);
  if (error) throw new Error(`No se pudo abrir el soporte: ${error.message}. Puede que el archivo no exista o que no tengas alcance para verlo.`);
  return data.signedUrl;
}

/** Nombre legible de una ruta de soporte. */
export const nombreSoporte = (ruta) => String(ruta ?? '').split('/').pop().replace(/^\d{14}_/, '');
