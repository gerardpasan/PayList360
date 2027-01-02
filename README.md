# PayList360

App para controlar quién ha pagado un evento: torneo, fiesta, viaje de grupo, regalo… Está en [paylist360.appsis360.com](https://paylist360.appsis360.com/) · [Manual](https://appsis360.com/apps/paylist360/manual/)

Quien organiza crea el evento con su lista de personas, conceptos y plazos. Cada participante recibe un enlace personal, apunta sus pagos con justificante y quien organiza los confirma o los rechaza. La app no mueve dinero.

## Archivos

- `index.html`, `app.css`, `app.js`: pantallas, sincronización y vista del participante.
- `core.js`: importes en céntimos, plazos y estados. `export.js`: PDF y Excel, sin librerías.
- `sw.js`: funcionamiento sin conexión. `aviso360.js` y `uso360.js`: comunes a las apps 360.
- `servidor/`: tablas y funciones de Supabase (`pl360_`), tareas programadas función de justificantes y función de avisos (`pl360-aviso.ts` con `webpush.ts`).

Al publicar, sube a la vez `VERSION` y `FECHA` en `app.js`, `VERSION` en `sw.js`, los `?v=` y `data-version` de `index.html` y `novedades.json`.

## Seguridad y datos

- Ninguna tabla se puede leer directamente. La app llama a funciones que comprueban la clave del evento o la del participante. Las claves se guardan solo como huella.
- El enlace de cada persona se calcula a partir de la clave del evento y va detrás de `#`, así que no viaja al servidor de la web. Con él solo se ven los datos de esa persona.
- Los móviles se quedan en el dispositivo de quien organiza. Si comparte la gestión, se suben cifrados (AES-GCM) junto con los enlaces personales; la llave va en la invitación, detrás de `#`, y no llega al servidor.
- **Mis dispositivos:** la lista de eventos con sus llaves se guarda cifrada (AES-GCM) en el dispositivo; la llave común viaja envuelta con el código del QR (80 bits, un uso, 10 minutos), que nunca llega al servidor. Al quitar un dispositivo se cambian las llaves de todos los eventos. Quien tenga acceso a un dispositivo unido y desbloqueado ve todos los eventos.
- Cada gestor tiene su propia clave, que se puede retirar. El permiso se comprueba en el servidor en cada función.
- Los justificantes están en un espacio privado. Se comprueba en el servidor que sean JPG, PNG, WebP o PDF y que no pasen de 5 MB. Las fotos se reducen en el móvil y pierden la ubicación.
- Todo se borra 90 días después de cerrar la lista. Si no se cierra, se cierra sola 60 días después del evento.
- Límites diarios por conexión con huella y sal que cambia cada día, sin guardar la IP, y topes por enlace, por evento y generales.

Lo que no queda protegido: quien tenga un enlace personal puede ver y apuntar pagos como esa persona (se puede anular y crear otro), y quien tenga la copia de seguridad puede gestionar los eventos. Los datos no van cifrados de extremo a extremo: están en Supabase, protegidos por sus permisos. Cada evento admite hasta 150 personas, para evitar abusos.

## Historial de versiones

- **v22 · 02/01/2027:** quien organiza, los gestores y los ayudantes también pueden añadir justificantes. Base de datos: `servidor/pl360-v22.sql`, después de `pl360-v21.sql`.
- **v21 · 30/12/2026:** revisión de seguridad: enlaces aleatorios en los eventos compartidos, renovarlos todos a la vez, aviso si un gestor cambia los datos para el ingreso, topes de escritura y de espacio, y la app no se deja incrustar en otra web. Base de datos: `servidor/pl360-v21.sql`, después de `pl360-v20.sql`.
- **v20 · 28/12/2026:** «Mis dispositivos»: unir varios dispositivos con un QR de un solo uso. Base de datos: `servidor/pl360-v20.sql`, después de `pl360-v8.sql`.
- **v19 · 28/12/2026:** textos del saludo del inicio.
- **v18 · 27/12/2026:** nombre y móvil se cambian tocándolos en la ficha de cada persona.
- **v17 · 27/12/2026:** plazos como casillas en la ficha y pantalla «Marcar pagos»; quitar a varias personas a la vez; corregido un fallo de la v9: «Solo el plazo» apuntaba el total.
- **v16 · 27/12/2026:** las ideas del inicio son un carrusel: avanza solo una vuelta, se para al tocarlo y respeta «reducir movimiento».
- **v15 · 27/12/2026:** saludo del inicio que cambia según la hora y el día (`saludo360.js`, `saludos.js`).
- **v14 · 27/12/2026:** el enlace a ShopList360 lleva el nombre y la fecha del viaje detrás de `#` (no llega a ningún servidor), y `#nuevo=Nombre&f=AAAA-MM-DD` abre aquí un evento con el nombre puesto.
- **v13 · 27/12/2026:** se retira «Letra grande»; pie más corto.
- **v12 · 27/12/2026:** con el viaje pagado, la propuesta de ShopList360 queda fija hasta 14 días después de la fecha; antes, «Ahora no» la esconde solo mientras falten pagos.
- **v11 · 27/12/2026:** tamaño de letra en la ventana 🎨 y enlace «Letra grande» en el pie.
- **v10 · 27/12/2026:** en los viajes, enlace a ShopList360 para repartir los gastos del camino (sin pasarle ningún dato).
- **v9 · 26/12/2026:** botón «Volver» en la cabecera de todas las pantallas; el evento enseña primero lo que toca hacer y recoge lo demás en «Más opciones»; filtros en un botón; formulario de evento más corto; letra más grande y palabras más claras; ideas según la época del año en el inicio.
- **v8 · 26/12/2026:** gestión compartida con permisos (solo ver, ayudante, gestor), invitaciones de un solo uso, cambios simultáneos que se juntan, historial y móviles compartidos cifrados. Base de datos: `servidor/pl360-v8.sql`, después de `pl360.sql`.
- **v7 · 26/12/2026:** se elige el número de pagos, todos los importes se pueden cambiar y se avisa de lo que falta por repartir.
- **v6 · 25/12/2026:** paletas de colores para elegir con el botón 🎨 de la cabecera (Original, Banco, Menta y Noche), con el componente común `colores360.js`.
- **v5 · 25/12/2026:** avisos al móvil de quien organiza, contestaciones de los participantes con comentario, datos para el ingreso, dar por pagado, pagos a la vista en la lista y filtros para sacar solo una parte.
- **v4 · 25/12/2026:** resumen en PDF para compartir por WhatsApp, plazos en % o en euros, información del evento para los participantes y notas en personas y pagos.
- **v3 · 25/12/2026:** textos: eventos, torneos, fiestas, viajes de grupo y regalos.
- **v2 · 25/12/2026:** plantillas guardadas en el dispositivo (sin fechas, pagos ni justificantes) para crear el próximo evento; enlace «Privacidad» en el pie con el compromiso común de las apps 360.
- **v1 · 25/12/2026:** primera versión.
