/* Frases del saludo del inicio de PayList360 (las usa saludo360.js). Las ideas por época del año siguen en la propia app. */
window.SALUDOS360 = {
  boton: 'b s',
  frases: [
    { cuando: { franja: ['madrugada'] }, e: '🦉', t: 'Cuentas claras, sueño tranquilo', s: 'Mañana miras quién falta por pagar. Ahora, a dormir.' },
    { cuando: { franja: ['manana'] }, e: '☕', t: 'Buen momento para mirar quién falta por pagar', s: 'Un vistazo con el café y listo.' },
    { cuando: { franja: ['mediodia'] }, e: '🏆', t: '¿Torneo o fiesta a la vista?', s: 'Crea el evento y que cada uno pague su parte sin líos.' },
    { cuando: { franja: ['tarde'] }, e: '🎈', t: '¿Organizamos algo para el sábado?', s: 'Tú pones el plan; la app lleva la cuenta de quién ha pagado.' },
    { cuando: { franja: ['noche'] }, e: '🌙', t: '¿Todo pagado?', s: 'Revisa tus eventos antes de dormir y manda un recordatorio si hace falta.' },
    { cuando: { dias: [5, 6], franja: ['tarde', 'noche'] }, e: '🎉', t: 'Plan de finde', s: 'Escapada, fiesta o regalo de grupo: que nadie tenga que perseguir a nadie.' }
  ]
};
