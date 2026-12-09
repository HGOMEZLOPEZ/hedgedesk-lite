// ============================================================
// HedgeDesk Lite · Componentes de interfaz compartidos
// Diálogos (<dialog> nativo, accesible), avisos flotantes, pestañas,
// lectura de números digitados y utilidades de formulario.
// ============================================================
import { esc, fmtNum } from './_supabase.js';

// ------------------------------------------------------------
// Avisos flotantes (toasts)
// ------------------------------------------------------------
let zonaAvisos;
export function avisar(texto, tipo = 'ok', ms = 4200) {
  if (!zonaAvisos) {
    zonaAvisos = document.createElement('div');
    zonaAvisos.className = 'zona-avisos';
    zonaAvisos.setAttribute('role', 'status');
    zonaAvisos.setAttribute('aria-live', 'polite');
    document.body.appendChild(zonaAvisos);
  }
  const icono = { ok: 'ti-circle-check', error: 'ti-alert-triangle', info: 'ti-info-circle', alerta: 'ti-alert-circle' }[tipo] ?? 'ti-info-circle';
  const el = document.createElement('div');
  el.className = `toast toast-${tipo}`;
  el.innerHTML = `<i class="ti ${icono}" aria-hidden="true"></i><div>${esc(texto)}</div>
    <button type="button" class="toast-cerrar" aria-label="Cerrar aviso"><i class="ti ti-x" aria-hidden="true"></i></button>`;
  const quitar = () => { el.classList.add('saliendo'); setTimeout(() => el.remove(), 250); };
  el.querySelector('.toast-cerrar').addEventListener('click', quitar);
  zonaAvisos.appendChild(el);
  if (tipo !== 'error') setTimeout(quitar, ms);
  return el;
}

// ------------------------------------------------------------
// Diálogo genérico. contenido: HTML (string) o nodo.
// acciones: [{ texto, valor, clase, enviar }]. Devuelve una promesa con el valor
// elegido (o null si se cierra). Si alguna acción tiene `enviar` y el diálogo
// trae un <form>, `alEnviar(form)` puede devolver false para no cerrar.
// ------------------------------------------------------------
export function dialogo({ titulo, contenido = '', acciones = [], ancho = 520, alEnviar = null, alAbrir = null }) {
  return new Promise((resolver) => {
    const d = document.createElement('dialog');
    d.className = 'dialogo';
    d.style.setProperty('--ancho', ancho + 'px');
    const idTitulo = 'dlg-' + Math.random().toString(36).slice(2, 8);
    d.setAttribute('aria-labelledby', idTitulo);
    d.innerHTML = `
      <form method="dialog" class="dialogo-form" novalidate>
        <header class="dialogo-cabeza">
          <h2 id="${idTitulo}">${esc(titulo)}</h2>
          <button type="button" class="btn-redondo btn-esquina" data-cerrar aria-label="Cerrar"><i class="ti ti-x" aria-hidden="true"></i></button>
        </header>
        <div class="dialogo-cuerpo"></div>
        <div class="dialogo-error" role="alert" aria-live="assertive"></div>
        <footer class="dialogo-pie">
          ${acciones.map((a, i) => `<button type="${a.enviar ? 'submit' : 'button'}" class="btn ${a.clase ?? 'btn-secundario'}" data-i="${i}">${a.icono ? `<i class="ti ${a.icono}" aria-hidden="true"></i>` : ''}${esc(a.texto)}</button>`).join('')}
        </footer>
      </form>`;
    const cuerpo = d.querySelector('.dialogo-cuerpo');
    if (typeof contenido === 'string') cuerpo.innerHTML = contenido; else cuerpo.appendChild(contenido);
    document.body.appendChild(d);

    let resultado = null;
    const cerrar = (v) => {
      resultado = v;
      d.classList.add('cerrando');
      setTimeout(() => d.close(), 160);
    };
    d.addEventListener('close', () => { d.remove(); resolver(resultado); });
    d.addEventListener('cancel', (e) => { e.preventDefault(); cerrar(null); });
    d.querySelector('[data-cerrar]').addEventListener('click', () => cerrar(null));
    d.addEventListener('click', (e) => { if (e.target === d) cerrar(null); });

    const form = d.querySelector('form');
    const errorEl = d.querySelector('.dialogo-error');
    form.mostrarError = (txt) => {
      errorEl.innerHTML = txt ? `<div class="aviso aviso-error"><i class="ti ti-alert-triangle" aria-hidden="true"></i><div>${esc(txt)}</div></div>` : '';
    };
    d.querySelectorAll('.dialogo-pie button[type="button"]').forEach(b =>
      b.addEventListener('click', () => cerrar(acciones[+b.dataset.i].valor)));
    form.addEventListener('submit', async (e) => {
      e.preventDefault();
      const boton = e.submitter ?? d.querySelector('.dialogo-pie button[type="submit"]');
      const accion = acciones[+boton.dataset.i];
      if (alEnviar) {
        form.mostrarError('');
        const botones = d.querySelectorAll('.dialogo-pie button');
        botones.forEach(b => b.disabled = true);
        const textoOriginal = boton.innerHTML;
        const guardando = '<i class="ti ti-loader-2 girando" aria-hidden="true"></i>Guardando…';
        boton.innerHTML = guardando;
        let ok;
        try { ok = await alEnviar(form, accion.valor); }
        catch (err) { form.mostrarError(err.message ?? String(err)); ok = false; }
        botones.forEach(b => b.disabled = false);
        // Si alEnviar cambió el texto del botón (p. ej. un asistente por pasos), se respeta
        if (boton.innerHTML === guardando) boton.innerHTML = textoOriginal;
        if (ok === false) return;
        cerrar(ok === undefined || ok === true ? accion.valor : ok);
      } else {
        cerrar(accion.valor);
      }
    });

    d.showModal();
    alAbrir?.(form);
    (d.querySelector('.dialogo-cuerpo input:not([disabled]), .dialogo-cuerpo select:not([disabled]), .dialogo-cuerpo textarea')
      ?? d.querySelector('.dialogo-pie .btn-primario, .dialogo-pie .btn-peligro'))?.focus();
  });
}

/** Confirmación simple. Devuelve true/false. */
export async function confirmar(titulo, mensajeHtml, { textoSi = 'Confirmar', peligro = false, icono = null } = {}) {
  const r = await dialogo({
    titulo,
    contenido: `<div class="confirmacion">${mensajeHtml}</div>`,
    acciones: [
      { texto: 'Cancelar', valor: false },
      { texto: textoSi, valor: true, clase: peligro ? 'btn-peligro' : 'btn-primario', icono },
    ],
  });
  return r === true;
}

// ------------------------------------------------------------
// Pestañas accesibles (role=tablist). Devuelve { activar(id) }.
// ------------------------------------------------------------
export function pestanas(contenedor, alCambiar) {
  const tabs = [...contenedor.querySelectorAll('[role="tab"]')];
  const activar = (id, foco = false) => {
    tabs.forEach(t => {
      const sel = t.dataset.tab === id;
      t.setAttribute('aria-selected', String(sel));
      t.tabIndex = sel ? 0 : -1;
      const panel = document.getElementById(t.getAttribute('aria-controls'));
      if (panel) panel.hidden = !sel;
      if (sel && foco) t.focus();
    });
    history.replaceState(null, '', '#' + id);
    alCambiar?.(id);
  };
  tabs.forEach((t, i) => {
    t.addEventListener('click', () => activar(t.dataset.tab));
    t.addEventListener('keydown', (e) => {
      const d = { ArrowRight: 1, ArrowLeft: -1 }[e.key];
      if (d) { e.preventDefault(); activar(tabs[(i + d + tabs.length) % tabs.length].dataset.tab, true); }
      if (e.key === 'Home') { e.preventDefault(); activar(tabs[0].dataset.tab, true); }
      if (e.key === 'End') { e.preventDefault(); activar(tabs.at(-1).dataset.tab, true); }
    });
  });
  const inicial = tabs.find(t => '#' + t.dataset.tab === location.hash) ?? tabs[0];
  activar(inicial.dataset.tab);
  return { activar };
}

// ------------------------------------------------------------
// Números digitados. Acepta "1358.5", "1.358,50", "1,358.50", "1358,5".
// Regla: si hay punto y coma, el último es el decimal. Si solo hay comas:
// una sola coma es decimal (costumbre en Colombia); varias son miles.
// Igual con puntos. Devuelve texto decimal normalizado ("1358.50") o null.
// ------------------------------------------------------------
export function leerDecimal(valor) {
  let s = String(valor ?? '').trim().replace(/\s|\$/g, '');
  if (!s) return null;
  const neg = s.startsWith('-');
  s = s.replace(/^[+-]/, '');
  const comas = (s.match(/,/g) ?? []).length, puntos = (s.match(/\./g) ?? []).length;
  if (comas && puntos) {
    const dec = s.lastIndexOf(',') > s.lastIndexOf('.') ? ',' : '.';
    const miles = dec === ',' ? '.' : ',';
    s = s.split(miles).join('');
    if ((s.match(new RegExp('\\' + dec, 'g')) ?? []).length > 1) return NaN;
    s = s.replace(dec, '.');
  } else if (comas) {
    s = comas === 1 ? s.replace(',', '.') : s.split(',').join('');
  } else if (puntos > 1) {
    s = s.split('.').join('');
  }
  if (!/^\d+(\.\d+)?$/.test(s) && !/^\.\d+$/.test(s)) return NaN;
  if (s.startsWith('.')) s = '0' + s;
  return (neg ? '-' : '') + s;
}

/** Muestra debajo de un input cómo se va a guardar lo digitado. */
export function vistaPreviaNumero(input, decimales = null, sufijo = '') {
  let ayuda = input.parentElement.querySelector('.ayuda-numero');
  if (!ayuda) {
    ayuda = document.createElement('span');
    ayuda.className = 'ayuda ayuda-numero';
    ayuda.id = input.id + '-vista';
    input.parentElement.appendChild(ayuda);
    input.setAttribute('aria-describedby', [input.getAttribute('aria-describedby'), ayuda.id].filter(Boolean).join(' '));
  }
  const pintar = () => {
    const v = leerDecimal(input.value);
    if (v === null) { ayuda.textContent = ''; input.removeAttribute('aria-invalid'); return; }
    if (Number.isNaN(v)) { ayuda.textContent = 'No es un número válido.'; input.setAttribute('aria-invalid', 'true'); return; }
    input.removeAttribute('aria-invalid');
    const d = decimales ?? Math.min((v.split('.')[1] ?? '').length, 8);
    ayuda.textContent = `Se guardará como ${fmtNum(v, d)}${sufijo ? ' ' + sufijo : ''}`;
  };
  input.addEventListener('input', pintar);
  pintar();
}

// ------------------------------------------------------------
// Formularios
// ------------------------------------------------------------
/** Marca un campo con error y devuelve un Error listo para lanzar. */
export function errorCampo(form, nombre, mensaje) {
  const el = form.elements[nombre];
  if (el) { el.setAttribute('aria-invalid', 'true'); el.focus(); }
  return new Error(mensaje);
}
export function limpiarErrores(form) {
  form.querySelectorAll('[aria-invalid="true"]').forEach(e => e.removeAttribute('aria-invalid'));
}
/** Texto recortado o null */
export const texto = (form, nombre) => { const v = form.elements[nombre]?.value?.trim(); return v ? v : null; };

/** Opciones de <select> */
export const opciones = (lista, actual, vacio = null) =>
  (vacio !== null ? `<option value="">${esc(vacio)}</option>` : '') +
  lista.map(([v, t]) => `<option value="${esc(v)}"${String(v) === String(actual ?? '') ? ' selected' : ''}>${esc(t)}</option>`).join('');

/** Campo de formulario estándar */
export function campo({ nombre, etiqueta, valor = '', tipo = 'text', ayuda = '', requerido = false, attrs = '', ancho = '' }) {
  const id = 'f-' + nombre;
  return `<div class="campo ${ancho}">
    <label for="${id}">${esc(etiqueta)}${requerido ? ' <span class="req" aria-hidden="true">*</span>' : ''}</label>
    <input id="${id}" name="${nombre}" type="${tipo}" value="${esc(valor ?? '')}"${requerido ? ' required aria-required="true"' : ''} ${attrs}>
    ${ayuda ? `<span class="ayuda">${ayuda}</span>` : ''}
  </div>`;
}
