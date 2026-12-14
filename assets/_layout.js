// ============================================================
// HedgeDesk Lite · Barra superior compartida (logo, píldoras, TRM, tema, usuario)
// Uso en cada pantalla:
//   <script src="assets/_tema.js"></script> en <head>
//   <body class="cargando"><main id="contenido" class="contenido">…</main>
//   import { iniciarPagina } from './assets/_layout.js';
//   const ctx = await iniciarPagina({ pagina: 'dashboard', titulo: 'Dashboard' });
//   if (!ctx) return;   // sin sesión o sin acceso: ya se redirigió
// ============================================================
import {
  supabase, leerAcceso, cerrarSesion, rutaApp, ROLES, puedeEscribir,
  fmtFecha, fmtCOP, hoyBogota, esc, mensajeError,
} from './_supabase.js';
import { leerAlertas, cuentaUrgentes } from './_alertas.js';

// lista: true cuando la pantalla ya existe; si no, aparece atenuada con su fase.
// principal: va en las píldoras; el resto va en "Más".
const MENU = [
  { id: 'dashboard',  texto: 'Dashboard',  icono: 'ti-layout-dashboard', archivo: 'dashboard.html',  lista: true, principal: true },
  { id: 'precios',    texto: 'Precios',    icono: 'ti-chart-line',       archivo: 'precios.html',    lista: true, principal: true, pendientes: 'precio_mercado' },
  { id: 'coberturas', texto: 'Coberturas', icono: 'ti-shield-check',     archivo: 'coberturas.html', lista: true, principal: true, pendientes: 'cobertura' },
  { id: 'mtm',        texto: 'MTM',        icono: 'ti-calculator',       archivo: 'mtm.html',        lista: true, principal: true },
  { id: 'facturas',   texto: 'Facturas',   icono: 'ti-file-invoice',     archivo: 'facturas.html',   lista: true, principal: true, pendientes: 'factura' },
  { id: 'novedades',  texto: 'Novedades',  icono: 'ti-git-pull-request', archivo: 'novedades.html',  lista: true, principal: true, pendientes: 'novedad' },
  { id: 'alertas',    texto: 'Alertas',    icono: 'ti-bell',             archivo: 'alertas.html',    lista: true },
  { id: 'informes',   texto: 'Informes',   icono: 'ti-printer',          archivo: 'informes.html',   lista: true },
  { id: 'maestros',   texto: 'Maestros',   icono: 'ti-database',         archivo: 'maestros.html',   lista: true },
  { id: 'usuarios',   texto: 'Usuarios',   icono: 'ti-users',            archivo: 'usuarios.html',   lista: true, soloSuperadmin: true },
];

/**
 * Verifica sesión y acceso, pinta la barra superior y devuelve el contexto.
 * @param {{pagina: string, titulo: string, roles?: string[]}} opciones
 *        roles: si se da, solo esos roles ven el contenido (la BD igual lo impone).
 */
export async function iniciarPagina({ pagina, titulo, roles = null }) {
  let acceso;
  try {
    acceso = await leerAcceso();
  } catch (e) {
    pintarErrorFatal(mensajeError(e));
    return null;
  }
  if (acceso.estado === 'sin_sesion') {
    location.replace(rutaApp('index.html'));
    return null;
  }
  if (acceso.estado !== 'ok') {
    location.replace(rutaApp('index.html?motivo=' + acceso.estado));
    return null;
  }

  const ctx = { ...acceso, hoy: hoyBogota(), supabase };
  pintarLayout(ctx, pagina, titulo);

  if (roles && !roles.includes(ctx.rol)) {
    document.getElementById('contenido').innerHTML = `
      <div class="aviso aviso-info" role="alert"><i class="ti ti-lock" aria-hidden="true"></i>
        <div>Tu rol (${esc(ROLES[ctx.rol] ?? ctx.rol)}) no tiene acceso a esta pantalla.
        <a href="${rutaApp('dashboard.html')}">Volver al dashboard</a>.</div></div>`;
    document.body.classList.remove('cargando');
    return null;
  }

  document.body.classList.remove('cargando');
  cargarTRM(ctx);
  if (puedeEscribir(ctx.rol)) cargarPendientes(ctx);
  cargarCampana(ctx);

  supabase.auth.onAuthStateChange((evento) => {
    if (evento === 'SIGNED_OUT') location.replace(rutaApp('index.html'));
  });
  return ctx;
}

// Campana: alertas urgentes y de atención de la vista SQL hedge.v_alerta.
// Si la vista aún no existe (migración 009 sin correr), la campana queda sin número.
async function cargarCampana(ctx) {
  try { marcarAlertas(cuentaUrgentes(await leerAlertas(ctx.rol))); }
  catch (e) { console.warn('Alertas no disponibles:', e?.message ?? e); }
}

/** Número en la campana de alertas. */
export function marcarAlertas(n) {
  const p = document.getElementById('alertas-punto');
  if (!p) return;
  p.textContent = n;
  p.hidden = !(n > 0);
  document.getElementById('btn-alertas')?.setAttribute('aria-label', n > 0 ? `Alertas: ${n} activas` : 'Alertas: ninguna activa');
}

function itemMenu(m, pagina, clase = '') {
  if (!m.lista) {
    return `<li><span class="pildora-inactiva ${clase}" title="Disponible en la fase ${m.fase}">
      <i class="ti ${m.icono}" aria-hidden="true"></i>${m.texto}<small>Fase ${m.fase}</small></span></li>`;
  }
  const actual = m.id === pagina ? ' aria-current="page"' : '';
  const badge = m.pendientes ? `<span class="badge" data-pendientes="${m.pendientes}" hidden></span>` : '';
  return `<li><a href="${rutaApp(m.archivo)}"${actual}><i class="ti ${m.icono}" aria-hidden="true"></i>${m.texto}${badge}</a></li>`;
}

function iniciales(texto) {
  const partes = String(texto).replace(/@.*/, '').split(/[\s._+-]+/).filter(Boolean);
  return ((partes[0]?.[0] ?? '?') + (partes[1]?.[0] ?? '')).toUpperCase();
}

function pintarLayout(ctx, pagina, titulo) {
  const main = document.getElementById('contenido');
  const nombre = ctx.perfil?.nombre || ctx.user.email;
  const rolTexto = (ROLES[ctx.rol] ?? ctx.rol) + (ctx.esSuperadmin ? ' · administrador general' : '');
  const visibles = MENU.filter(m => !m.soloSuperadmin || ctx.esSuperadmin);
  // Píldoras: solo las pantallas principales. En pantallas angostas, todo va al panel.
  const pildoras = visibles.filter(m => m.principal).map(m => itemMenu(m, pagina)).join('');
  const resto = visibles.filter(m => !m.principal).map(m => itemMenu(m, pagina)).join('');
  const todas = visibles.map(m => itemMenu(m, pagina)).join('');

  // Manual (ayuda.html): el ancla de cada pantalla es su id en MENU. Aquí solo se enlaza.
  const ayuda = rutaApp('ayuda.html') + (MENU.some(m => m.id === pagina) ? '#' + pagina : '');

  const app = document.createElement('div');
  app.className = 'app';
  app.innerHTML = `
    <div class="marco">
      <header class="topbar">
        <div style="display:flex;align-items:center;gap:10px">
          <button type="button" class="btn-redondo btn-menu" id="btn-menu" aria-controls="panel-movil" aria-expanded="false" aria-label="Abrir menú">
            <i class="ti ti-menu-2" aria-hidden="true"></i></button>
          <a class="logo" href="${rutaApp('dashboard.html')}">
            <i class="ti ti-shield-half" aria-hidden="true"></i>
            <div><strong>HedgeDesk</strong><small>${esc(ctx.empresa?.nombre ?? 'Lite')}</small></div>
          </a>
        </div>
        <nav aria-label="Navegación principal" style="justify-self:center;display:flex">
          <ul class="pildoras">
            ${pildoras}
            <li class="mas">
              <button type="button" id="btn-mas" aria-haspopup="true" aria-expanded="false" aria-controls="menu-mas">
                Más <i class="ti ti-chevron-down" aria-hidden="true"></i></button>
              <ul class="menu-flotante" id="menu-mas" hidden>${resto}</ul>
            </li>
          </ul>
        </nav>
        <div class="acciones">
          <div class="chip-trm" id="chip-trm" aria-live="polite">
            <span class="etq" id="trm-fecha">TRM</span>
            <span class="val" id="trm-valor">…</span>
          </div>
          <button type="button" class="btn-redondo" id="btn-tema" aria-label="Cambiar a tema oscuro">
            <i class="ti ti-moon" aria-hidden="true"></i></button>
          <a class="btn-redondo" id="btn-alertas" href="${rutaApp('alertas.html')}" aria-label="Alertas">
            <i class="ti ti-bell" aria-hidden="true"></i><span class="punto" id="alertas-punto" hidden></span></a>
          <a class="btn-redondo" id="btn-ayuda" href="${ayuda}" aria-label="Ayuda" title="Ayuda">
            <i class="ti ti-help" aria-hidden="true"></i></a>
          <div class="mas">
            <button type="button" class="avatar" id="btn-usuario" aria-haspopup="true" aria-expanded="false" aria-controls="menu-usuario"
              aria-label="Menú de ${esc(nombre)}">${esc(iniciales(nombre))}</button>
            <ul class="menu-flotante" id="menu-usuario" hidden>
              <li class="info-usuario"><strong>${esc(nombre)}</strong><span>${esc(rolTexto)}</span></li>
              <li class="info-usuario" style="padding-top:0"><span>${esc(ctx.user.email)}</span></li>
              <li class="separador" role="separator"></li>
              <li><a href="${ayuda}"><i class="ti ti-help" aria-hidden="true"></i>Ayuda</a></li>
              <li><button type="button" id="btn-salir"><i class="ti ti-logout" aria-hidden="true"></i>Salir</button></li>
            </ul>
          </div>
        </div>
      </header>
      <nav class="panel-movil" id="panel-movil" aria-label="Navegación"><ul>${todas}</ul></nav>
      <div class="cabecera-pagina">
        <div class="titulo-ayuda"><h1>${esc(titulo)}</h1>
          ${pagina === 'ayuda' ? '' : `<a class="enlace-ayuda no-imprimir" href="${ayuda}"><i class="ti ti-help" aria-hidden="true"></i>¿Cómo se usa esta pantalla?</a>`}</div>
        <div class="fecha-hoy">Hoy ${fmtFecha(ctx.hoy)} · ${esc(rolTexto)}</div>
      </div>
    </div>`;
  main.replaceWith(app);
  app.querySelector('.marco').appendChild(main);
  document.title = `${titulo} · HedgeDesk Lite`;

  // Menús desplegables (Más, usuario): uno abierto a la vez, Escape y clic afuera cierran
  const desplegables = [['btn-mas', 'menu-mas'], ['btn-usuario', 'menu-usuario']]
    .map(([b, m]) => [app.querySelector('#' + b), app.querySelector('#' + m)]);
  const cerrarTodos = (excepto) => desplegables.forEach(([b, m]) => {
    if (m !== excepto) { m.hidden = true; b.setAttribute('aria-expanded', 'false'); }
  });
  desplegables.forEach(([b, m]) => b.addEventListener('click', (e) => {
    e.stopPropagation();
    cerrarTodos(m);
    m.hidden = !m.hidden;
    b.setAttribute('aria-expanded', String(!m.hidden));
    if (!m.hidden) m.querySelector('a, button')?.focus();
  }));
  document.addEventListener('click', (e) => { if (!e.target.closest('.mas')) cerrarTodos(null); });

  const btnMenu = app.querySelector('#btn-menu');
  btnMenu.addEventListener('click', () => {
    const abierto = app.classList.toggle('menu-abierto');
    btnMenu.setAttribute('aria-expanded', String(abierto));
  });
  document.addEventListener('keydown', (e) => {
    if (e.key !== 'Escape') return;
    const abierto = desplegables.find(([, m]) => !m.hidden);
    cerrarTodos(null);
    if (abierto) abierto[0].focus();
    if (app.classList.contains('menu-abierto')) {
      app.classList.remove('menu-abierto');
      btnMenu.setAttribute('aria-expanded', 'false');
      btnMenu.focus();
    }
  });

  // Tema
  const btnTema = app.querySelector('#btn-tema');
  const pintarBotonTema = () => {
    const oscuro = document.documentElement.dataset.tema === 'oscuro';
    btnTema.innerHTML = `<i class="ti ${oscuro ? 'ti-sun' : 'ti-moon'}" aria-hidden="true"></i>`;
    btnTema.setAttribute('aria-label', oscuro ? 'Cambiar a tema claro' : 'Cambiar a tema oscuro');
  };
  pintarBotonTema();
  btnTema.addEventListener('click', () => { window.hdCambiarTema?.(); pintarBotonTema(); });

  app.querySelector('#btn-salir').addEventListener('click', cerrarSesion);
}

// TRM: precio_spot aprobado de USDCOP; si no hay de hoy, el último aprobado con su fecha
async function cargarTRM(ctx) {
  const chip = document.getElementById('chip-trm');
  const valor = document.getElementById('trm-valor');
  const fecha = document.getElementById('trm-fecha');
  const { data, error } = await supabase.from('precio_mercado')
    .select('fecha, precio_spot, commodity!inner(codigo)')
    .eq('commodity.codigo', 'USDCOP').eq('status', 'aprobada')
    .order('fecha', { ascending: false }).limit(1);
  if (error) {
    valor.textContent = '—';
    fecha.textContent = 'TRM no disponible';
    console.error('TRM:', error);
    return;
  }
  if (!data.length) {
    valor.textContent = '—';
    fecha.textContent = 'Sin TRM aprobada';
    chip.classList.add('vieja');
    return;
  }
  const t = data[0];
  valor.textContent = fmtCOP(t.precio_spot, 2);
  if (t.fecha === ctx.hoy) {
    fecha.textContent = 'TRM de hoy';
  } else {
    fecha.textContent = `TRM del ${fmtFecha(t.fecha)}`;
    chip.classList.add('vieja');
    chip.title = 'No hay TRM aprobada para hoy: se muestra la última aprobada.';
  }
}

// Badges: pendientes que este usuario puede aprobar (creados por otros)
async function cargarPendientes(ctx) {
  const badges = document.querySelectorAll('[data-pendientes]');
  await Promise.all([...badges].map(async (b) => {
    const { count, error } = await supabase.from(b.dataset.pendientes)
      .select('id', { count: 'exact', head: true })
      .eq('status', 'pendiente').or(`created_by.is.null,created_by.neq.${ctx.user.id}`);
    if (error) { console.error('Pendientes', b.dataset.pendientes, error); return; }
    if (count > 0) {
      b.textContent = count;
      b.setAttribute('aria-label', `${count} pendientes por aprobar`);
      b.hidden = false;
    }
  }));
}

function pintarErrorFatal(texto) {
  document.body.classList.remove('cargando');
  document.body.innerHTML = `
    <div class="login-fondo"><div class="login-caja">
      <div class="aviso aviso-error" role="alert"><i class="ti ti-alert-triangle" aria-hidden="true"></i><div>${esc(texto)}</div></div>
      <button type="button" class="btn btn-primario btn-bloque" onclick="location.reload()">Reintentar</button>
    </div></div>`;
}
