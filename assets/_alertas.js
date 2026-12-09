// ============================================================
// HedgeDesk Lite · Alertas (lectura de la vista SQL hedge.v_alerta)
// La regla vive en Postgres (migración 009); aquí solo se lee y se pinta.
// La usan la campana (_layout.js), alertas.html y el dashboard.
// ============================================================
import { supabase, esc, rutaApp, puedeEscribir } from './_supabase.js';

export const TIPOS_ALERTA = {
  cobertura_vence: { texto: 'Vencimiento de cobertura', icono: 'ti-calendar-due' },
  factura_vence: { texto: 'Factura por pagar', icono: 'ti-file-alert' },
  precio_faltante: { texto: 'Precio del día', icono: 'ti-chart-line' },
  fuera_banda: { texto: 'Efectividad NIIF 9', icono: 'ti-alert-triangle' },
  sin_valoracion: { texto: 'MTM sin guardar', icono: 'ti-calculator' },
  sobrecobertura: { texto: 'Sobrecobertura', icono: 'ti-stack-2' },
  sin_partida: { texto: 'Sin partida asignada', icono: 'ti-link-off' },
  por_aprobar: { texto: 'Por aprobar', icono: 'ti-checklist' },
};

export const SEVERIDADES = {
  alta: { texto: 'Urgente', clase: 'etiqueta-rechazada' },
  media: { texto: 'Atención', clase: 'etiqueta-pendiente' },
  baja: { texto: 'Próximo', clase: '' },
  info: { texto: 'Para saber', clase: '' },
};

/** Lee las alertas visibles para el usuario. El consultor no recibe "por aprobar" (no puede aprobar). */
export async function leerAlertas(rol) {
  const { data, error } = await supabase.from('v_alerta')
    .select('tipo, severidad, entidad, entidad_id, codigo, titulo, detalle, fecha_ref, dias, pantalla, orden')
    .order('orden').order('dias', { ascending: true, nullsFirst: false }).order('codigo');
  if (error) throw error;
  return puedeEscribir(rol) ? data : data.filter(a => a.tipo !== 'por_aprobar');
}

/** Alertas que cuentan en la campana: urgentes y de atención. */
export const cuentaUrgentes = (alertas) => alertas.filter(a => a.severidad === 'alta' || a.severidad === 'media').length;

export function textoDias(a) {
  if (a.dias === null || a.dias === undefined) return '';
  if (a.tipo === 'fuera_banda' || a.tipo === 'sin_valoracion') return a.dias === 0 ? 'hoy' : `hace ${a.dias} d`;
  if (a.tipo === 'precio_faltante') return 'hoy';
  if (a.dias < 0) return `hace ${-a.dias} d`;
  return a.dias === 0 ? 'hoy' : `en ${a.dias} d`;
}

/** Una alerta como fila (misma presentación en dashboard y alertas.html). */
export function htmlAlerta(a, i = 0, { boton = true } = {}) {
  const t = TIPOS_ALERTA[a.tipo] ?? { icono: 'ti-bell', texto: a.tipo };
  const s = SEVERIDADES[a.severidad] ?? SEVERIDADES.info;
  const dias = textoDias(a);
  return `<div class="alerta sev-${esc(a.severidad)} fila-aparecer" style="--i:${Math.min(i, 20)}">
    <span class="alerta-icono"><i class="ti ${t.icono}" aria-hidden="true"></i></span>
    <div class="alerta-texto"><strong>${a.codigo ? esc(a.codigo) + ' · ' : ''}${esc(a.titulo)}</strong><span>${esc(a.detalle)}</span></div>
    <div class="alerta-lado">
      <span class="etiqueta ${s.clase}">${esc(s.texto)}${dias ? ' · ' + esc(dias) : ''}</span>
      ${boton && a.pantalla ? `<a class="btn btn-secundario btn-chico" href="${esc(rutaApp(a.pantalla))}" aria-label="Resolver: ${esc(a.titulo)}${a.codigo ? ' ' + esc(a.codigo) : ''}">Resolver<i class="ti ti-arrow-right" aria-hidden="true"></i></a>` : ''}
    </div>
  </div>`;
}

