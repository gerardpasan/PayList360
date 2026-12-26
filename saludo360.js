/* Saludo del inicio de las apps 360 (Appsis360 · GpM1978). Mismo archivo en todas las apps.
   Cambia según la hora (madrugada, mañana, mediodía, tarde, noche), el día de la semana y las fechas señaladas.
   Cada app define sus frases en saludos.js (window.SALUDOS360), que se carga antes que este archivo:
   window.SALUDOS360 = {
     boton: 'clase de botón de la app',
     frases: [ { cuando: { franja: ['manana'], dias: [1,2,3,4,5], desde: '12-15', hasta: '01-06' },
                 e: '☕', t: 'Título', s: 'Frase. {n} se cambia por los días que faltan a «cuenta»', cuenta: '01-06',
                 b: { txt: 'Empezar', click: '#go' } | { txt: 'Ver', href: '#proyectos' } } ]
   }
   Uso: un hueco <div data-saludo360></div> (se rellena solo) o window.saludo360() dentro de una plantilla.
   La frase se mantiene durante la franja del día y rota cada día. Sin internet, sin datos, sin código en línea. */
(function () {
  'use strict';
  var HOLA = { madrugada: '¡Buena madrugada!', manana: '¡Buenos días!', mediodia: '¡Buenas!', tarde: '¡Buenas tardes!', noche: '¡Buenas noches!' };
  function franja(h) { return h < 6 ? 'madrugada' : h < 12 ? 'manana' : h < 16 ? 'mediodia' : h < 21 ? 'tarde' : 'noche'; }
  function mmdd(d) { return ('0' + (d.getMonth() + 1)).slice(-2) + '-' + ('0' + d.getDate()).slice(-2); }
  function enRango(x, a, b) { return a <= b ? (x >= a && x <= b) : (x >= a || x <= b); } // admite rangos que cruzan el año
  function faltan(md, hoy) {
    var y = hoy.getFullYear(), p = md.split('-');
    var obj = new Date(y, +p[0] - 1, +p[1]); var h0 = new Date(y, hoy.getMonth(), hoy.getDate());
    if (obj < h0) obj = new Date(y + 1, +p[0] - 1, +p[1]);
    return Math.round((obj - h0) / 86400000);
  }
  function esc(s) { return String(s).replace(/[&<>"']/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]; }); }
  function semilla(str) { var h = 2166136261; for (var i = 0; i < str.length; i++) { h ^= str.charCodeAt(i); h = Math.imul(h, 16777619); } return h >>> 0; }

  function elegir(ahora) {
    var C = window.SALUDOS360 || {}, L = Array.isArray(C.frases) ? C.frases : [];
    var f = franja(ahora.getHours()), md = mmdd(ahora), dow = ahora.getDay();
    // Frases de temporada (con fechas) y frases del día. Para que cambie durante el día, la de temporada
    // sale por la mañana y por la tarde; al mediodía, por la noche y de madrugada sale la de la hora.
    var grupos = { temp: { max: -1, l: [] }, dia: { max: -1, l: [] } };
    L.forEach(function (x) {
      var c = x.cuando || {}, p = 0;
      if (c.franja) { if (c.franja.indexOf(f) < 0) return; p += 1; }
      if (c.dias) { if (c.dias.indexOf(dow) < 0) return; p += 2; }
      if (c.desde && c.hasta) { if (!enRango(md, c.desde, c.hasta)) return; p += 4; }
      if (x.cuenta && faltan(x.cuenta, ahora) === 0) return;          // el día señalado ya no es cuenta atrás
      var g = c.desde ? grupos.temp : grupos.dia;
      if (p > g.max) { g.max = p; g.l = [x]; } else if (p === g.max) g.l.push(x);
    });
    var usarTemp = grupos.temp.l.length && (f === 'manana' || f === 'tarde' || !grupos.dia.l.length);
    var mejor = usarTemp ? grupos.temp.l : grupos.dia.l;
    if (!mejor.length) return null;
    var dia = ahora.getFullYear() + '-' + md;
    return { f: f, x: mejor[semilla(dia + f) % mejor.length], n: null };
  }

  function html() {
    var ahora = new Date(), r = elegir(ahora);
    if (!r) return '';
    var x = r.x, C = window.SALUDOS360 || {};
    var n = x.cuenta ? faltan(x.cuenta, ahora) : null;
    var txt = function (s) { return esc(String(s || '').replace('{n}', n === null ? '' : n).replace('{dias}', n === 1 ? 'día' : 'días')); };
    var boton = '';
    if (x.b && x.b.txt) {
      var cls = esc(C.boton || '');
      if (x.b.href) boton = '<a class="s360-b ' + cls + '" href="' + esc(x.b.href) + '">' + txt(x.b.txt) + '</a>';
      else if (x.b.click) boton = '<button type="button" class="s360-b ' + cls + '" data-s360-click="' + esc(x.b.click) + '">' + txt(x.b.txt) + '</button>';
    }
    return '<div class="s360" data-franja="' + r.f + '">' +
      '<span class="s360-e" aria-hidden="true">' + esc(x.e || '👋') + '</span>' +
      '<div class="s360-c"><div class="s360-h">' + HOLA[r.f] + '</div>' +
      '<div class="s360-t">' + txt(x.t) + '</div>' +
      (x.s ? '<div class="s360-s">' + txt(x.s) + '</div>' : '') + boton + '</div></div>';
  }
  window.saludo360 = html;

  function rellenar() {
    var hs = document.querySelectorAll('[data-saludo360]');
    for (var i = 0; i < hs.length; i++) hs[i].innerHTML = html();
  }
  document.addEventListener('click', function (e) {
    var b = e.target && e.target.closest ? e.target.closest('[data-s360-click]') : null;
    if (!b) return;
    var t = document.querySelector(b.getAttribute('data-s360-click'));
    if (t) { e.preventDefault(); e.stopPropagation(); setTimeout(function () { t.click(); }, 0); }
  });
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', rellenar); else rellenar();
  setInterval(rellenar, 10 * 60 * 1000);
  document.addEventListener('visibilitychange', function () { if (document.visibilityState === 'visible') rellenar(); });
})();
