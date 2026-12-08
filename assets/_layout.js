// ============================================================
// HedgeDesk Lite · Sidebar y encabezado compartidos
// Uso en cada pantalla:
//   import { iniciarPagina } from './assets/_layout.js';
//   const ctx = await iniciarPagina({ pagina: 'dashboard', titulo: 'Dashboard' });
//   if (!ctx) return;   // sin sesión o sin acceso: ya se redirigió
// La página trae <main id="contenido" class="contenido"> y el body con class="cargando".
// ============================================================
import {
  supabase, leerAcceso, cerrarSesion, rutaApp, ROLES, puedeEscribir,
  fmtFecha, fmtCOP, hoyBogota, esc, mensajeError,
} from './_supabase.js';

// lista: true cuando la pantalla ya existe; si no, aparece atenuada con su fase.
const MENU = [
  { id: 'dashboard',  texto: 'Dashboard',   icono: 'ti-layout-dashboard', archivo: 'dashboard.html',  lista: true },
  { id: 'precios',    texto: 'Precios',     icono: 'ti-chart-line',       archivo: 'precios.html',    fase: 2, pendientes: 'precio_mercado' },
  { id: 'coberturas', texto: 'Coberturas',  icono: 'ti-shield-check',     archivo: 'coberturas.html', fase: 3, pendientes: 'cobertura' },
  { id: 'mtm',        texto: 'MTM',         icono: 'ti-calculator',       archivo: 'mtm.html',        fase: 4 },
  { id: 'facturas',   texto: 'Facturas',    icono: 'ti-file-invoice',     archivo: 'facturas.html',   fase: 5, pendientes: 'factura' },
  { id: 'novedades',  texto: 'Novedades',   icono: 'ti-git-pull-request', archivo: 'novedades.html',  fase: 5, pendientes: 'novedad' },
  { id: 'alertas',    texto: 'Alertas',     icono: 'ti-bell',             archivo: 'alertas.html',    fase: 6 },
  { id: 'informes',   texto: 'Informes',    icono: 'ti-printer',          archivo: 'informes.html',   fase: 7 },
  { id: 'maestros',   texto: 'Maestros',    icono: 'ti-database',         archivo: 'maestros.html',   fase: 2 },
  { id: 'usuarios',   texto: 'Usuarios',    icono: 'ti-users',            archivo: 'usuarios.html',   fase: 7, soloSuperadmin: true },
];

/**
 * Verifica sesión y acceso, pinta el layout y devuelve el contexto.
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

  // Si la sesión se cierra en otra pestaña, volver al login
  supabase.auth.onAuthStateChange((evento) => {
    if (evento === 'SIGNED_OUT') location.replace(rutaApp('index.html'));
  });
  return ctx;
}

function pintarLayout(ctx, pagina, titulo) {
  const main = document.getElementById('contenido');
  const nombre = ctx.perfil?.nombre || ctx.user.email;
  const rolTexto = ROLES[ctx.rol] ?? ctx.rol;
  const extraRol = ctx.esSuperadmin ? ' · administrador general' : '';

  const items = MENU
    .filter(m => !m.soloSuperadmin || ctx.esSuperadmin)
    .map(m => {
      if (!m.lista) {
        return `<li><span class="menu-inactivo" title="Disponible en la fase ${m.fase}">
          <i class="ti ${m.icono}" aria-hidden="true"></i>${m.texto}<small>Fase ${m.fase}</small></span></li>`;
      }
      const actual = m.id === pagina ? ' aria-current="page"' : '';
      const badge = m.pendientes ? `<span class="badge" data-pendientes="${m.pendientes}" hidden></span>` : '';
      return `<li><a href="${rutaApp(m.archivo)}"${actual}>
        <i class="ti ${m.icono}" aria-hidden="true"></i>${m.texto}${badge}</a></li>`;
    }).join('');

  const app = document.createElement('div');
  app.className = 'app';
  app.innerHTML = `
    <aside class="sidebar" id="sidebar" aria-label="Navegación principal">
      <a class="sidebar-logo" href="${rutaApp('dashboard.html')}">
        <i class="ti ti-shield-half" aria-hidden="true"></i>
        <div><strong>HedgeDesk</strong><span>${esc(ctx.empresa?.nombre ?? 'Lite')}</span></div>
      </a>
      <nav><ul class="menu">${items}</ul></nav>
      <div class="sidebar-trm" aria-live="polite">
        <div class="kpi-titulo">TRM del día</div>
        <div class="valor" id="trm-valor">…</div>
        <div class="fecha" id="trm-fecha"></div>
      </div>
      <div class="sidebar-usuario">
        <div class="nombre">${esc(nombre)}</div>
        <div class="rol">${esc(rolTexto + extraRol)}</div>
        <button type="button" class="btn" id="btn-salir"><i class="ti ti-logout" aria-hidden="true"></i>Salir</button>
      </div>
    </aside>
    <div class="principal">
      <header class="topbar">
        <div style="display:flex;align-items:center;gap:10px">
          <button type="button" class="btn-menu" id="btn-menu" aria-controls="sidebar" aria-expanded="false" aria-label="Abrir menú">
            <i class="ti ti-menu-2" aria-hidden="true"></i></button>
          <h1>${esc(titulo)}</h1>
        </div>
        <div class="fecha-hoy">Hoy ${fmtFecha(ctx.hoy)}</div>
      </header>
    </div>`;
  main.replaceWith(app);
  app.querySelector('.principal').appendChild(main);
  document.title = `${titulo} · HedgeDesk Lite`;

  app.querySelector('#btn-salir').addEventListener('click', cerrarSesion);
  const btnMenu = app.querySelector('#btn-menu');
  btnMenu.addEventListener('click', () => {
    const abierto = app.classList.toggle('menu-abierto');
    btnMenu.setAttribute('aria-expanded', String(abierto));
  });
  document.addEventListener('keydown', (e) => {
    if (e.key === 'Escape' && app.classList.contains('menu-abierto')) {
      app.classList.remove('menu-abierto');
      btnMenu.setAttribute('aria-expanded', 'false');
      btnMenu.focus();
    }
  });
}

// TRM: precio_spot aprobado de USDCOP; si no hay de hoy, el último aprobado con su fecha
async function cargarTRM(ctx) {
  const valor = document.getElementById('trm-valor');
  const fecha = document.getElementById('trm-fecha');
  const { data, error } = await supabase.from('precio_mercado')
    .select('fecha, precio_spot, commodity!inner(codigo)')
    .eq('commodity.codigo', 'USDCOP').eq('status', 'aprobada')
    .order('fecha', { ascending: false }).limit(1);
  if (error) {
    valor.textContent = '—';
    fecha.textContent = 'No se pudo leer la TRM';
    console.error('TRM:', error);
    return;
  }
  if (!data.length) {
    valor.textContent = '—';
    fecha.textContent = 'Sin TRM aprobada';
    return;
  }
  const t = data[0];
  valor.textContent = fmtCOP(t.precio_spot, 2);
  fecha.textContent = t.fecha === ctx.hoy ? 'Aprobada hoy' : `Última aprobada: ${fmtFecha(t.fecha)}`;
  if (t.fecha !== ctx.hoy) fecha.style.color = 'var(--amber)';
}

// Badges: pendientes que este usuario puede aprobar (creados por otros)
async function cargarPendientes(ctx) {
  const badges = document.querySelectorAll('[data-pendientes]');
  await Promise.all([...badges].map(async (b) => {
    const { count, error } = await supabase.from(b.dataset.pendientes)
      .select('id', { count: 'exact', head: true })
      .eq('status', 'pendiente').neq('created_by', ctx.user.id);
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
