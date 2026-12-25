/* Aviso de versión nueva de las apps 360 (Appsis360 · GpM1978). Mismo archivo en todas las apps.
   Se carga así, cambiando slug, nombre y versión:
   <script src="aviso360.js?v=1.14.2" data-app="pitchplan360" data-nombre="PitchPlan360" data-version="1.14.2" defer></script>
   Las novedades se escriben en novedades.json, junto a index.html (la más reciente, primero):
   [{"version":"1.14.2","fecha":"24/12/2026","titulo":"…","cambios":["…","…"]}, …]

   Qué hace:
   - Al entrar con una versión nueva: «✓ <App> se ha actualizado a la versión X» con el botón «Ver novedades».
   - Si la versión nueva llega justo al abrir la app (antes de tocar nada), recarga sola y da ese mismo aviso.
   - Si llega con la app en uso, no recarga (para no perder nada): «Hay una versión nueva» con el botón Actualizar.
   - Busca versiones nuevas al volver a la app y cada 30 minutos.
   Sin código ni estilos en línea: cumple la CSP estricta de las apps. */
(function () {
  'use strict';
  var s = document.currentScript || {}, d = s.dataset || {};
  var app = d.app || 'app', nombre = d.nombre || 'La app', ver = d.version || '';
  var verTxt = function (v) { return String(v).replace(/^v(?=\d)/, ''); };
  var manual = /^[a-z0-9]+$/.test(app) ? 'https://appsis360.com/apps/' + app + '/manual/' : '';
  var CLAVE = 'aviso360:' + app + ':version', PEND = 'aviso360:' + app + ':actualizando';
  var AZUL = '#002b66', AMARILLO = '#ffcc00', FUENTE = '15px/1.4 system-ui,-apple-system,"Segoe UI",Roboto,sans-serif';
  var caja = null, panel = null;

  function el(tag, css, txt) {
    var e = document.createElement(tag);
    if (css) for (var k in css) e.style.setProperty(k, css[k], 'important');
    if (txt != null) e.textContent = txt;
    return e;
  }
  function boton(txt, tipo) {
    var b = el('button', {
      all: 'unset', cursor: 'pointer', 'font-weight': '700', 'font-size': '14px', padding: '8px 12px',
      'border-radius': '8px', 'white-space': 'nowrap', 'box-sizing': 'border-box', 'text-align': 'center',
      background: tipo === 'p' ? AMARILLO : 'transparent', color: tipo === 'p' ? AZUL : 'inherit',
      border: tipo === 's' ? '1px solid currentColor' : '0'
    }, txt);
    b.type = 'button';
    return b;
  }
  function raiz() { return document.body || document.documentElement; }
  function cerrar() { if (caja) { caja.remove(); caja = null; } }
  function mostrar(texto, acciones, segundos) {
    cerrar();
    caja = el('div', {
      position: 'fixed', left: '50%', bottom: 'calc(16px + env(safe-area-inset-bottom, 0px))', transform: 'translateX(-50%)',
      'z-index': '2147483000', display: 'flex', 'align-items': 'center', gap: '8px 10px', 'flex-wrap': 'wrap',
      'justify-content': 'center', width: 'max-content', 'max-width': 'calc(100vw - 24px)', 'box-sizing': 'border-box',
      padding: '10px 10px 10px 16px', background: AZUL, color: '#fff', 'border-radius': '12px',
      'box-shadow': '0 8px 28px rgba(0,0,0,.35)', font: FUENTE, 'text-align': 'left'
    });
    caja.setAttribute('role', 'status');
    caja.setAttribute('aria-live', 'polite');
    caja.appendChild(el('span', { flex: '1 1 220px' }, texto));
    acciones.forEach(function (a) { caja.appendChild(a); });
    var x = boton('✕');
    x.setAttribute('aria-label', 'Cerrar aviso');
    x.addEventListener('click', cerrar);
    caja.appendChild(x);
    raiz().appendChild(caja);
    if (segundos) setTimeout(function () { if (caja && !caja.contains(document.activeElement)) cerrar(); }, segundos * 1000);
  }

  // ---------- Panel «Novedades» ----------
  function cerrarPanel() { if (panel) { panel.remove(); panel = null; document.removeEventListener('keydown', esc); } }
  function esc(e) { if (e.key === 'Escape') cerrarPanel(); }
  function bloque(n, abierto) {
    var w = el('div', { margin: '0 0 14px' });
    var h = el('div', { 'font-weight': '700', 'font-size': abierto ? '16px' : '15px', margin: '0 0 4px' },
      'Versión ' + verTxt(n.version) + (n.fecha ? ' · ' + n.fecha : ''));
    w.appendChild(h);
    if (n.titulo) w.appendChild(el('div', { 'font-weight': '600', margin: '0 0 4px' }, n.titulo));
    var ul = el('ul', { margin: '0', padding: '0 0 0 20px' });
    (n.cambios || []).slice(0, 12).forEach(function (c) { ul.appendChild(el('li', { margin: '3px 0' }, String(c))); });
    w.appendChild(ul);
    return w;
  }
  function verNovedades() {
    cerrar(); cerrarPanel();
    var fondo = el('div', {
      position: 'fixed', inset: '0', 'z-index': '2147483001', background: 'rgba(0,0,0,.5)', display: 'flex',
      'align-items': 'center', 'justify-content': 'center', padding: '16px', 'box-sizing': 'border-box'
    });
    var dlg = el('div', {
      background: '#fff', color: '#14213d', 'border-radius': '14px', 'max-width': '480px', width: '100%',
      'max-height': '85vh', overflow: 'auto', padding: '18px 18px 14px', 'box-sizing': 'border-box',
      font: FUENTE, 'text-align': 'left', 'box-shadow': '0 12px 40px rgba(0,0,0,.35)', 'border-top': '6px solid ' + AMARILLO
    });
    dlg.setAttribute('role', 'dialog');
    dlg.setAttribute('aria-modal', 'true');
    dlg.setAttribute('aria-label', 'Novedades de ' + nombre);
    dlg.appendChild(el('div', { 'font-size': '19px', 'font-weight': '800', color: AZUL, margin: '0 0 12px' }, '✨ Novedades de ' + nombre));
    var cuerpo = el('div', {}, 'Cargando…');
    dlg.appendChild(cuerpo);
    var pie = el('div', { display: 'flex', gap: '10px', 'align-items': 'center', 'justify-content': 'space-between', 'flex-wrap': 'wrap', margin: '6px 0 0' });
    if (manual) {
      var a = el('a', { color: AZUL, 'font-weight': '700' }, 'Manual de uso');
      a.href = manual; a.target = '_blank'; a.rel = 'noopener';
      pie.appendChild(a);
    } else pie.appendChild(el('span'));
    var ok = boton('Entendido', 'p');
    ok.style.setProperty('background', AZUL, 'important');
    ok.style.setProperty('color', '#fff', 'important');
    ok.addEventListener('click', cerrarPanel);
    pie.appendChild(ok);
    dlg.appendChild(pie);
    fondo.appendChild(dlg);
    fondo.addEventListener('click', function (e) { if (e.target === fondo) cerrarPanel(); });
    document.addEventListener('keydown', esc);
    panel = fondo;
    raiz().appendChild(fondo);
    ok.focus();

    fetch('novedades.json', { cache: 'no-cache' }).then(function (r) { return r.json(); }).then(function (lista) {
      if (!Array.isArray(lista) || !lista.length) throw 0;
      lista = lista.filter(function (n) { return n && n.version; });
      cuerpo.textContent = '';
      var i = 0;
      for (var k = 0; k < lista.length; k++) if (verTxt(lista[k].version) === verTxt(ver)) { i = k; break; }
      cuerpo.appendChild(bloque(lista[i], true));
      var previas = lista.slice(i + 1, i + 6);
      if (previas.length) {
        var det = el('details', { margin: '0 0 12px', color: '#3d4a5c' });
        det.appendChild(el('summary', { cursor: 'pointer', 'font-weight': '600', margin: '0 0 8px' }, 'Versiones anteriores'));
        previas.forEach(function (n) { det.appendChild(bloque(n, false)); });
        cuerpo.appendChild(det);
      }
    }).catch(function () {
      cuerpo.textContent = 'No se han podido cargar las novedades ahora mismo. Puedes verlas en el manual de uso.';
    });
  }
  function botonNovedades() {
    var b = boton('Ver novedades', 'p');
    b.addEventListener('click', verNovedades);
    return b;
  }

  // ---------- Avisos ----------
  // Si hay una ventana modal abierta (recorrido, diálogo de la app), espera a que se cierre: si no, el aviso no se podría tocar.
  function hayModal() { try { return !!document.querySelector(':modal'); } catch (e) { return false; } }
  function cuandoLibre(fn, intentos) {
    if (!hayModal() || intentos > 300) fn(); else setTimeout(function () { cuandoLibre(fn, (intentos || 0) + 1); }, 1000);
  }
  function avisarHecha() {
    if (hayModal()) return cuandoLibre(avisarHecha);
    mostrar('✓ ' + nombre + ' se ha actualizado' + (ver ? ' a la versión ' + verTxt(ver) : '') + '.', [botonNovedades()], 12);
  }
  function avisarNueva() {
    if (hayModal()) return cuandoLibre(avisarNueva);
    var b = boton('Actualizar', 'p');
    b.addEventListener('click', function () {
      try { sessionStorage.setItem(PEND, '1'); } catch (e) {}
      location.reload();
    });
    mostrar('🔄 Hay una versión nueva de ' + nombre + '. Actualiza cuando te vaya bien: no se pierde nada de lo guardado.', [b], 0);
  }

  // 1) Al abrir: ¿venimos de una actualización?
  var antes = null, pendiente = false;
  try {
    antes = localStorage.getItem(CLAVE);
    pendiente = sessionStorage.getItem(PEND) === '1';
    sessionStorage.removeItem(PEND);
    if (ver) localStorage.setItem(CLAVE, ver);
  } catch (e) {}
  // Primera vez con este aviso: si ya había app instalada (service worker activo), también se avisa.
  var yaUsada = !!(navigator.serviceWorker && navigator.serviceWorker.controller);
  if (pendiente || (ver && antes && antes !== ver) || (ver && !antes && yaUsada)) {
    var lanzar = function () { setTimeout(avisarHecha, 800); };
    if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', lanzar); else lanzar();
  }

  if (!('serviceWorker' in navigator)) return;

  // 2) Una versión nueva toma el control (nunca en la primera instalación).
  var inicio = Date.now(), tocado = false, habia = !!navigator.serviceWorker.controller, avisado = false;
  ['pointerdown', 'keydown'].forEach(function (t) { addEventListener(t, function () { tocado = true; }, { once: true, capture: true }); });
  navigator.serviceWorker.addEventListener('controllerchange', function () {
    if (!habia) { habia = true; return; }
    if (avisado) return;
    avisado = true;
    if (!tocado && Date.now() - inicio < 15000) {
      try { sessionStorage.setItem(PEND, '1'); } catch (e) {}
      location.reload();
    } else avisarNueva();
  });

  // 3) Buscar versiones nuevas al volver a la app y cada 30 minutos.
  var ultima = 0;
  function buscar() {
    if (Date.now() - ultima < 60000) return;
    ultima = Date.now();
    navigator.serviceWorker.getRegistration().then(function (r) { if (r) return r.update(); }).catch(function () {});
  }
  document.addEventListener('visibilitychange', function () { if (document.visibilityState === 'visible') buscar(); });
  setInterval(buscar, 30 * 60 * 1000);
})();
