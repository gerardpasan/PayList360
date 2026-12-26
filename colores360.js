/* Paletas de colores de las apps 360 (Appsis360 · GpM1978). Mismo archivo en todas las apps.
   Se carga en el <head>, SIN defer, para aplicar la paleta antes de pintar la pantalla:
   <script src="colores360.js" data-app="paylist360" data-paletas='[["original","Original",["#5B2C6F","#FFCC00","#F1EEF3"],"#ffffff"], …]'></script>
   Cada paleta: [clave, nombre, [3 colores de muestra], color de la barra del navegador].
   La primera es la de siempre de la app. Las demás se definen en el CSS de la app con html[data-pal=clave]{…}.
   Botón para elegir (en la cabecera): cualquier elemento con data-colores360.
   También elige el tamaño de letra (Normal, Grande, Muy grande). Sin paletas (data-paletas vacío), solo ofrece el tamaño.
   Sin código ni estilos en línea: cumple la CSP estricta de las apps. */
(function () {
  'use strict';
  var s = document.currentScript || {}, d = s.dataset || {};
  var app = /^[a-z0-9]+$/.test(d.app || '') ? d.app : 'app';
  var CLAVE = 'colores360:' + app;
  var lista = [];
  try { lista = JSON.parse(d.paletas || '[]'); } catch (e) {}
  lista = lista.filter(function (p) { return Array.isArray(p) && /^[a-z0-9]+$/.test(p[0]) && typeof p[1] === 'string'; });
  var html = document.documentElement, panel = null;
  var LETRAS = [['normal', 'Normal', 1], ['grande', 'Grande', 1.12], ['enorme', 'Muy grande', 1.24]];
  var CLAVE_L = CLAVE + ':letra';
  function letraGuardada() { try { return localStorage.getItem(CLAVE_L); } catch (e) { return null; } }
  function aplicarLetra(k, guardar) {
    var l = LETRAS.filter(function (x) { return x[0] === k; })[0] || LETRAS[0];
    if (l[2] === 1) { html.style.removeProperty('zoom'); html.style.removeProperty('overflow-x'); html.removeAttribute('data-letra'); }
    else { html.style.setProperty('zoom', String(l[2])); html.style.setProperty('overflow-x', 'clip'); html.setAttribute('data-letra', l[0]); }
    if (guardar) { try { localStorage.setItem(CLAVE_L, l[0]); } catch (e) {} }
  }
  aplicarLetra(letraGuardada(), false);

  function guardada() { try { return localStorage.getItem(CLAVE); } catch (e) { return null; } }
  function aplicar(k, guardar) {
    if (!lista.length) return '';
    var p = lista.filter(function (x) { return x[0] === k; })[0] || lista[0];
    if (p === lista[0]) html.removeAttribute('data-pal'); else html.setAttribute('data-pal', p[0]);
    var m = document.querySelector('meta[name="theme-color"]');
    if (m && p[3]) m.setAttribute('content', p[3]);
    if (guardar) { try { localStorage.setItem(CLAVE, p[0]); } catch (e) {} }
    return p[0];
  }
  aplicar(guardada(), false);

  function el(tag, css, txt) {
    var e = document.createElement(tag);
    if (css) for (var k in css) e.style.setProperty(k, css[k], 'important');
    if (txt != null) e.textContent = txt;
    return e;
  }
  function esc(e) { if (e.key === 'Escape') cerrar(); }
  function cerrar() { if (panel) { panel.remove(); panel = null; document.removeEventListener('keydown', esc); } }

  function abrir() {
    cerrar();
    var actual = html.getAttribute('data-pal') || (lista[0] && lista[0][0]);
    var fondo = el('div', {
      position: 'fixed', inset: '0', 'z-index': '2147483001', background: 'rgba(0,0,0,.45)', display: 'flex',
      'align-items': 'flex-start', 'justify-content': 'center', padding: 'calc(64px + env(safe-area-inset-top, 0px)) 12px 12px',
      'box-sizing': 'border-box'
    });
    var dlg = el('div', {
      background: '#fff', color: '#1a1a1a', 'border-radius': '16px', 'max-width': '420px', width: '100%',
      padding: '16px', 'box-sizing': 'border-box', 'box-shadow': '0 12px 40px rgba(0,0,0,.35)',
      font: '15px/1.4 system-ui,-apple-system,"Segoe UI",Roboto,sans-serif', 'text-align': 'left'
    });
    dlg.setAttribute('role', 'dialog');
    dlg.setAttribute('aria-modal', 'true');
    dlg.setAttribute('aria-label', lista.length ? 'Elegir colores' : 'Tamaño de letra');
    var cab = el('div', { display: 'flex', 'align-items': 'center', 'justify-content': 'space-between', margin: '0 0 12px' });
    cab.appendChild(el('div', { 'font-size': '18px', 'font-weight': '800' }, lista.length ? '🎨 Colores y letra' : '🔠 Tamaño de letra'));
    var x = el('button', { all: 'unset', cursor: 'pointer', 'font-size': '20px', padding: '4px 8px', 'border-radius': '8px' }, '✕');
    x.type = 'button'; x.setAttribute('aria-label', 'Cerrar'); x.addEventListener('click', cerrar);
    cab.appendChild(x);
    dlg.appendChild(cab);
    var rej = el('div', { display: 'grid', 'grid-template-columns': 'repeat(2,minmax(0,1fr))', gap: '10px' });
    lista.forEach(function (p) {
      var on = p[0] === actual;
      var b = el('button', {
        all: 'unset', cursor: 'pointer', 'box-sizing': 'border-box', padding: '10px', 'border-radius': '12px',
        border: (on ? '3px solid #1a1a1a' : '1px solid #d6d6d6'), background: '#fff', 'min-height': '64px',
        display: 'flex', 'flex-direction': 'column', gap: '6px'
      });
      b.type = 'button';
      b.setAttribute('aria-pressed', on ? 'true' : 'false');
      var m = el('span', { display: 'flex', gap: '4px' });
      (p[2] || []).slice(0, 4).forEach(function (c) {
        if (!/^#[0-9a-fA-F]{3,8}$/.test(c)) return;
        m.appendChild(el('span', { width: '22px', height: '22px', 'border-radius': '11px', background: c, border: '1px solid rgba(0,0,0,.15)' }));
      });
      b.appendChild(m);
      b.appendChild(el('span', { 'font-weight': '700', 'font-size': '14px' }, p[1] + (p === lista[0] ? ' · de siempre' : '')));
      b.addEventListener('click', function () { aplicar(p[0], true); abrir(); });
      rej.appendChild(b);
    });
    if (lista.length) dlg.appendChild(rej);
    var actualL = html.getAttribute('data-letra') || 'normal';
    dlg.appendChild(el('div', { 'font-weight': '700', margin: lista.length ? '16px 0 8px' : '0 0 8px' }, 'Tamaño de letra'));
    var fila = el('div', { display: 'grid', 'grid-template-columns': 'repeat(3,minmax(0,1fr))', gap: '8px' });
    LETRAS.forEach(function (l, i) {
      var on = l[0] === actualL;
      var b = el('button', {
        all: 'unset', cursor: 'pointer', 'box-sizing': 'border-box', padding: '10px 6px', 'border-radius': '12px', 'text-align': 'center',
        border: (on ? '3px solid #1a1a1a' : '1px solid #d6d6d6'), background: '#fff', display: 'flex', 'flex-direction': 'column', gap: '2px', 'align-items': 'center'
      });
      b.type = 'button';
      b.setAttribute('aria-pressed', on ? 'true' : 'false');
      b.appendChild(el('span', { 'font-size': (18 + i * 5) + 'px', 'font-weight': '800', 'line-height': '1.1' }, 'Aa'));
      b.appendChild(el('span', { 'font-size': '13px', 'font-weight': '600' }, l[1]));
      b.addEventListener('click', function () { aplicarLetra(l[0], true); abrir(); });
      fila.appendChild(b);
    });
    dlg.appendChild(fila);
    dlg.appendChild(el('p', { margin: '12px 0 0', color: '#555', 'font-size': '13px' }, 'Se guarda en este dispositivo.'));
    fondo.appendChild(dlg);
    fondo.addEventListener('click', function (e) { if (e.target === fondo) cerrar(); });
    document.addEventListener('keydown', esc);
    panel = fondo;
    var modal = null;
    try { modal = document.querySelector('dialog:modal'); } catch (e) {}
    (modal || document.body || html).appendChild(fondo);
    var sel = dlg.querySelector('[aria-pressed="true"]');
    if (sel) try { sel.focus({ preventScroll: true }); } catch (e) {}
  }

  document.addEventListener('click', function (e) {
    var t = e.target && e.target.closest ? e.target.closest('[data-colores360]') : null;
    if (!t) return;
    e.preventDefault();
    abrir();
  }, true);
  window.verColores360 = abrir;
})();
