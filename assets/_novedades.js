// ============================================================
// HedgeDesk Lite · Novedades de coberturas (única ruta de escritura)
// coberturas.html (fase 3) y novedades.html (fase 5) llaman SOLO estas
// funciones. La BD manda: fn_novedad_validar revisa cada tipo, el flujo de
// aprobación impide aprobar lo propio y fn_novedad_aprobada aplica el efecto
// (roll-over = cierre + apertura + actualización) en una sola transacción.
// Aquí se valida antes para dar errores claros, sin reemplazar a la BD.
// ============================================================
import { supabase, mensajeError } from './_supabase.js';
import { subirSoporte, validarArchivo } from './_soportes.js';

export const TIPOS_NOVEDAD = {
  rollover: { texto: 'Roll-over', icono: 'ti-refresh', ayuda: 'Cierra la pata vigente al precio de hoy y abre una nueva con otro strike y vencimiento.' },
  cierre_anticipado: { texto: 'Cierre anticipado', icono: 'ti-door-exit', ayuda: 'Cierra toda o parte de la posición antes del vencimiento.' },
  ejercicio: { texto: 'Ejercicio', icono: 'ti-bolt', ayuda: 'La opción se ejerce al precio de liquidación.' },
  expiracion: { texto: 'Expiración', icono: 'ti-hourglass-empty', ayuda: 'El instrumento llega a su vencimiento y se liquida.' },
  margin_call: { texto: 'Margin call', icono: 'ti-cash', ayuda: 'Aporte (+) o devolución (−) de margen. Exige soporte.' },
  correccion: { texto: 'Corrección', icono: 'ti-eraser', ayuda: 'Corrige un dato de la pata vigente con un registro compensatorio.' },
  reasignacion: { texto: 'Reasignación', icono: 'ti-arrows-exchange', ayuda: 'Mueve toda o parte de la cobertura a otra factura o contrato, o la libera.' },
  otro: { texto: 'Otro', icono: 'ti-note', ayuda: 'Nota sin efecto en el ledger.' },
};

export const ESTADOS_NOVEDAD = {
  pendiente: { texto: 'Pendiente', clase: 'etiqueta-pendiente' },
  aprobada: { texto: 'Aplicada', clase: 'etiqueta-aprobada' },
  cerrada: { texto: 'Aplicada', clase: 'etiqueta-aprobada' },
  rechazada: { texto: 'Rechazada', clase: 'etiqueta-rechazada' },
};

/**
 * Validación previa (espejo de fn_novedad_validar). Devuelve [{campo, mensaje}].
 * @param {object} n         la novedad a crear
 * @param {object} cobertura la cobertura (tipo_instrumento, status, estado, codigo)
 * @param {object|null} pata la pata vigente de v_posicion_vigente
 */
export function validarNovedad(n, cobertura, pata) {
  const e = [];
  const add = (campo, mensaje) => e.push({ campo, mensaje });
  const num = (v) => v !== null && v !== undefined && v !== '' && !Number.isNaN(Number(v));
  if (!TIPOS_NOVEDAD[n.tipo]) add('tipo', 'Elige el tipo de novedad.');
  if (!n.fecha_valor) add('fecha_valor', 'Falta la fecha valor.');
  if (!n.descripcion || n.descripcion.trim().length < 10) add('descripcion', 'Describe la novedad (mínimo 10 caracteres).');
  if (n.tipo !== 'otro') {
    if (cobertura.status !== 'aprobada') add('tipo', `La cobertura ${cobertura.codigo} no está aprobada: solo admite novedades de tipo "Otro".`);
    if (cobertura.estado !== 'vigente') add('tipo', `La cobertura ${cobertura.codigo} ya está cerrada.`);
    if (!pata && n.tipo !== 'margin_call') add('tipo', `La cobertura ${cobertura.codigo} no tiene una pata vigente en el ledger.`);
  }
  switch (n.tipo) {
    case 'rollover':
      if (!num(n.precio) || Number(n.precio) <= 0) add('precio', 'Falta el precio de cierre de la pata vigente (mayor que cero).');
      if (!num(n.nuevo_strike) || Number(n.nuevo_strike) <= 0) add('nuevo_strike', 'Falta el strike de la nueva pata.');
      if (!n.nueva_fecha_vencimiento || n.nueva_fecha_vencimiento <= n.fecha_valor) add('nueva_fecha_vencimiento', 'El nuevo vencimiento debe ser posterior a la fecha valor.');
      if (cobertura.tipo_instrumento === 'collar') {
        if (!num(n.nuevo_strike_2) || Number(n.nuevo_strike_2) <= Number(n.nuevo_strike)) add('nuevo_strike_2', 'En un collar, el strike de la call debe ser mayor que el de la put.');
      } else if (n.nuevo_strike_2 != null) add('nuevo_strike_2', 'El segundo strike solo aplica a collares.');
      if (n.cantidad != null && pata && Number(n.cantidad) <= 0) add('cantidad', 'La cantidad debe ser mayor que cero.');
      break;
    case 'cierre_anticipado': case 'ejercicio': case 'expiracion':
      if (!num(n.precio) || Number(n.precio) <= 0) add('precio', 'Falta el precio de liquidación del subyacente.');
      if (n.cantidad != null && pata && Number(n.cantidad) > Number(pata.cantidad_vigente)) add('cantidad', `La cantidad a cerrar supera la vigente (${pata.cantidad_vigente}).`);
      break;
    case 'margin_call':
      if (!num(n.monto_usd) || Number(n.monto_usd) === 0) add('monto_usd', 'Falta el monto en USD (+ aporte, − devolución).');
      if (!n.soporte_path && !n._archivo) add('soporte', 'El margin call exige soporte documental.');
      break;
    case 'correccion':
      if (!n.campo_corregido) add('campo_corregido', 'Elige el campo a corregir.');
      if (!n.valor_nuevo) add('valor_nuevo', 'Falta el valor nuevo.');
      break;
    case 'reasignacion':
      if (!n.asignacion_origen_id && !n.factura_destino_id && !n.contrato_destino_id) add('destino', 'Elige de dónde sale y a dónde va (o liberar).');
      if (n.cantidad != null && !(Number(n.cantidad) > 0)) add('cantidad', 'La cantidad a mover debe ser mayor que cero.');
      if (!n.asignacion_origen_id && n.cantidad == null) add('cantidad', 'Indica cuánto de la parte sin asignar quieres asignar.');
      if (!n.clasificacion_niif9) add('clasificacion_niif9', 'Indica si es operativa o redesignación.');
      if (n.clasificacion_niif9 === 'redesignacion' && (n.objetivo_riesgo_nuevo ?? '').trim().length < 50) add('objetivo_riesgo_nuevo', 'La redesignación exige el nuevo objetivo de gestión de riesgo (mínimo 50 caracteres).');
      if (n.nueva_designacion_desde && n.nueva_designacion_hasta && n.nueva_designacion_desde > n.nueva_designacion_hasta) add('nueva_designacion_hasta', 'La ventana termina antes de empezar.');
      break;
  }
  return e;
}

/**
 * Crea una novedad pendiente. Si trae archivo, lo sube primero a
 * {empresa}/novedad/{id}/… con el mismo id que tendrá la fila.
 * @returns {Promise<object>} la fila creada
 */
export async function crearNovedad({ datos, archivo = null, empresaId }) {
  const msgArchivo = validarArchivo(archivo);
  if (msgArchivo) throw new Error(msgArchivo);
  const id = crypto.randomUUID();
  const fila = { ...datos, id };
  delete fila._archivo;
  if (archivo) fila.soporte_path = await subirSoporte({ empresaId, entidad: 'novedad', id, archivo });
  const { data, error } = await supabase.from('novedad').insert(fila).select('*').single();
  if (error) {
    throw new Error(mensajeError(error, 'No se registró la novedad')
      + (archivo ? ' El soporte quedó subido, pero sin novedad asociada; al reintentar se sube de nuevo.' : ''));
  }
  return data;
}

/** Cambia el estado y verifica que de verdad cambió. */
async function cambiarEstado(id, cambios, que) {
  const { data, error } = await supabase.from('novedad').update(cambios).eq('id', id).select('id, status');
  if (error) throw new Error(mensajeError(error, `No se pudo ${que} la novedad`));
  if (!data?.length) throw new Error(`No se pudo ${que}: la novedad ya no está en ese estado o no tienes alcance sobre ella. Recarga la página.`);
  return data[0];
}

/** Aprueba: la BD aplica el efecto (ledger + cobertura) en la misma transacción. */
export const aprobarNovedad = (id) => cambiarEstado(id, { status: 'aprobada' }, 'aprobar');

export function rechazarNovedad(id, motivo) {
  if (!motivo || motivo.trim().length < 5) throw new Error('Escribe el motivo del rechazo (mínimo 5 caracteres).');
  return cambiarEstado(id, { status: 'rechazada', motivo_rechazo: motivo.trim() }, 'rechazar');
}

/** Archiva una novedad rechazada (rechazada → cerrada). */
export const archivarNovedad = (id) => cambiarEstado(id, { status: 'cerrada' }, 'archivar');

/** Solo quien la creó y mientras está pendiente (política de la BD). */
export async function eliminarNovedad(id) {
  const { data, error } = await supabase.from('novedad').delete().eq('id', id).select('id');
  if (error) throw new Error(mensajeError(error, 'No se eliminó la novedad'));
  if (!data?.length) throw new Error('No se eliminó: solo quien registró una novedad pendiente puede eliminarla.');
}
