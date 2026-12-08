// HedgeDesk Lite · Tema claro / oscuro.
// Script clásico (no módulo) cargado en <head> para aplicar el tema antes de pintar
// y evitar el destello. Sin preferencia guardada, sigue al sistema operativo.
(function () {
  var guardado = null;
  try { guardado = localStorage.getItem('hd-tema'); } catch (e) { /* modo privado */ }
  var sistema = window.matchMedia && window.matchMedia('(prefers-color-scheme: dark)').matches ? 'oscuro' : 'claro';
  document.documentElement.dataset.tema = guardado === 'claro' || guardado === 'oscuro' ? guardado : sistema;

  window.hdCambiarTema = function () {
    var nuevo = document.documentElement.dataset.tema === 'oscuro' ? 'claro' : 'oscuro';
    var raiz = document.documentElement;
    raiz.classList.add('cambiando-tema');
    raiz.dataset.tema = nuevo;
    clearTimeout(window.__hdTemaT);
    window.__hdTemaT = setTimeout(function () { raiz.classList.remove('cambiando-tema'); }, 450);
    try { localStorage.setItem('hd-tema', nuevo); } catch (e) { /* sin persistencia */ }
    document.dispatchEvent(new CustomEvent('hd-tema', { detail: nuevo }));
    return nuevo;
  };
})();
