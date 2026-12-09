// ============================================================
// HedgeDesk Lite · Asignaciones de coberturas a facturas y contratos (013)
// Lectura y cálculo comunes para coberturas, novedades, facturas e informes.
// La base manda: hedge.asignacion_cobertura solo la escriben los triggers
// (aprobación de la cobertura, novedad de reasignación aprobada, pago).
//
// Unidad de cantidad: la del instrumento ya con el ratio (USD en dólar; bu o st
// en precio). El total asignable de una cobertura es cantidad × ratio / 100.
// Vigente en la fecha d: vigente_desde <= d < vigente_hasta (o sin hasta).
// ============================================================
import { supabase, leerTodo, fmtNum } from './_supabase.js';
import { sumar, restar, multiplicar, dividir, comparar, texto as decTexto } from './_mtm.js';

export const ORIGEN_ASIGNACION = { designacion: 'Designación', reasignacion: 'Reasignación', migracion: 'Carga inicial (013)' };
export const CLASIF_NIIF9 = {
  operativa: { texto: 'Operativa', ayuda: 'La partida destino está dentro de la partida designada (mismo riesgo y dentro de la ventana). Sin efecto contable.' },
  redesignacion: { texto: 'Redesignación', ayuda: 'La partida destino queda fuera de la designación: termina la relación anterior y empieza una nueva con otro objetivo. Avísale a contabilidad.' },
};

/** Lee todas las asignaciones visibles (RLS: las de mi empresa), paginando. */
export function leerAsignaciones() {
  return leerTodo(() => supabase.from('asignacion_cobertura')
    .select('id, cobertura_id, factura_id, contrato_id, cantidad, cantidad_usada, vigente_desde, vigente_hasta, origen, novedad_id, novedad_cierre_id, created_by, created_at')
    .order('vigente_desde').order('created_at'));
}

export const vigenteEn = (a, fecha) => a.vigente_desde <= fecha && (!a.vigente_hasta || fecha < a.vigente_hasta);
export const vigenteHoy = (a) => !a.vigente_hasta;

/** Total que la cobertura puede asignar: cantidad × ratio / 100 (texto exacto). */
export const baseCobertura = (k) => decTexto(dividir(multiplicar(k.cantidad, k.ratio_cobertura_pct), 100, 4), 4);

/**
 * Comprometido (igual que hedge.fn_asignacion_comprometida): lo vigente asignado,
 * más lo usado en pagos de asignaciones ya cerradas.
 */
export function comprometida(asigs, coberturaId) {
  return asigs.filter(a => a.cobertura_id === coberturaId)
    .reduce((t, a) => sumar(t, vigenteHoy(a) ? a.cantidad : (a.cantidad_usada ?? 0)), '0');
}

/** Lo que queda sin asignar de la cobertura (puede ser 0). */
export function libre(asigs, k) {
  const l = restar(baseCobertura(k), comprometida(asigs, k.id));
  return comparar(l, 0) > 0 ? decTexto(l, 4) : '0';
}

/** Lo que se puede mover desde una asignación (si la factura está pagada, solo lo que no se usó). */
export function disponible(a, facturaPorId) {
  const f = a.factura_id ? facturaPorId(a.factura_id) : null;
  if (f?.status_pago === 'pagada') {
    const d = restar(a.cantidad, a.cantidad_usada ?? a.cantidad);
    return comparar(d, 0) > 0 ? decTexto(d, 4) : '0';
  }
  return String(a.cantidad);
}

/**
 * Asignaciones de una factura que entran en su liquidación, con la cantidad que
 * cuenta: pagada → lo usado en el pago; por pagar → lo vigente hoy.
 * @returns {Array<{a, cantidad}>}
 */
export function paraLiquidarFactura(asigs, f) {
  const deLa = asigs.filter(a => a.factura_id === f.id);
  if (f.status_pago === 'pagada') {
    return deLa.filter(a => a.cantidad_usada != null && comparar(a.cantidad_usada, 0) > 0).map(a => ({ a, cantidad: String(a.cantidad_usada) }));
  }
  return deLa.filter(vigenteHoy).map(a => ({ a, cantidad: String(a.cantidad) }));
}

/** Asignaciones de un contrato vigentes en la fecha. */
export const delContratoEn = (asigs, contratoId, fecha) => asigs.filter(a => a.contrato_id === contratoId && vigenteEn(a, fecha));

/** Proporción (texto exacto, 10 decimales) del resultado de la cobertura que le toca a una cantidad asignada. */
export const proporcion = (cantidad, k) => decTexto(dividir(cantidad, baseCobertura(k), 10), 10);

/**
 * Sugerencia de clasificación NIIF 9 al reasignar.
 * @param {object} k cobertura (designacion_desde / _hasta, fecha_inicio, fecha_vencimiento)
 * @param {string|null} fechaDestino vencimiento de la factura o fin del contrato destino
 * @returns {{clasif: 'operativa'|'redesignacion', motivo: string}}
 */
export function sugerirClasificacion(k, fechaDestino) {
  if (!fechaDestino) return { clasif: 'operativa', motivo: 'Liberar la cobertura no cambia la designación.' };
  const desde = k.designacion_desde ?? k.fecha_inicio, hasta = k.designacion_hasta;
  if (!hasta) return { clasif: 'operativa', motivo: 'La cobertura no tiene ventana de designación registrada: revisa que la partida destino esté dentro del objetivo documentado.' };
  if (fechaDestino >= desde && fechaDestino <= hasta) return { clasif: 'operativa', motivo: 'La partida destino vence dentro de la ventana de designación.' };
  return { clasif: 'redesignacion', motivo: 'La partida destino vence fuera de la ventana de designación. Si la estrategia documentada prevé prórrogas o anticipos, puede ser operativa: anótalo en la descripción.' };
}

/** Texto de una cantidad asignada en su unidad (y toneladas si es de precio). */
export function fmtCantidad(cantidad, c) {
  const base = `${fmtNum(cantidad, c?.tipo === 'divisa' ? 2 : 0)} ${c?.unidad_fisica ?? ''}`.trim();
  if (c?.tipo !== 'divisa' && c?.factor_comercial_a_fisica) {
    return `${base} (≈ ${fmtNum(decTexto(dividir(cantidad, c.factor_comercial_a_fisica, 2), 2), 2)} ${c.unidad_comercial ?? 't'})`;
  }
  return base;
}
