<p align="center">
  <img src="assets/banner-readme.png" alt="DayLux: ajusta el brillo de tu monitor según el sol" width="100%">
</p>

# DayLux

> Antes se llamaba **BrilloSolar**. La 2.0 trae sola tus ajustes, la curva y los atajos. Como el identificador es nuevo (`com.yuskilabs.daylux`), hay que abrirla una vez con «Abrir igualmente», volver a activar el permiso de las teclas y, si la usabas, la opción «Abrir al iniciar sesión». Después puedes borrar BrilloSolar de Aplicaciones y de *Ajustes › General › Ítems de inicio*.

App de barra de menús para macOS que ajusta el brillo de un monitor externo por **DDC/CI**. Sigue una curva que depende de la **posición del sol** en tu ubicación, al estilo del modo «Location» de Lunar. Pensada para el ASUS ProArt PA32QCV, aunque debería funcionar con cualquier monitor que acepte DDC/CI.


## Qué hace

- **Curva solar.** Calcula la altura del sol cada 15 segundos (algoritmo de la NOAA) y ajusta el brillo con toda la resolución DDC del monitor (en el PA32QCV, pasos de un cuarto de punto).
- **El cielo de ahora.** El panel se abre con el cielo de tu ubicación: los colores cambian con la altura del sol y el tiempo que hace, y las nubes, con volumen, luz y sombras, son las que haya según su tipo (altas, medias o bajas) y cantidad. También hay lluvia, tormenta, niebla y nieve. Lo calcula la tarjeta gráfica como una imagen fija, sin animación, solo cuando cambia el cielo. El sol recorre el arco del logo desde el amanecer hasta el ocaso; de noche lo hace la luna, con su fase real. Debajo del porcentaje se lee el momento del día, el tiempo y la temperatura, y al dejar el ratón sobre el arco, cuánto sol queda.
- **Curva con puntos editables.** En *Ajustes › Curva*, los sliders de brillo mínimo (noche) y máximo (mediodía) suben o bajan toda la curva conservando su forma. La gráfica muestra solo las horas en que cambia el brillo, con una hora de margen a cada lado: clic para añadir un punto, arrastrar para moverlo y doble clic para borrarlo. La mañana y la tarde son independientes. Los puntos se guardan por altura del sol (entre la elevación de «noche», −6° por defecto, y el mediodía solar), así que la curva se adapta sola a cada estación.
- **Ajuste manual.** Si mueves el brillo con la curva activa, el cambio se aplica como corrección sobre toda la curva. Un ajuste hecho de día no baja la noche por debajo del brillo mínimo; si de noche eliges menos, se respeta. Con «Añadir este brillo a la curva» se convierte en un punto fijo a esa altura del sol. Con «Aprender de mis ajustes» (desactivado por defecto) se hace solo cuando el ajuste se mantiene 2 minutos.
- **Días nublados** (dos opciones, en *Ajustes › Días nublados* y *Ajustes › Curva*, desactivadas por defecto):
  - *Bajar el brillo si está nublado*: consulta cada 30 minutos la previsión por horas de [Open-Meteo](https://open-meteo.com) (gratis, sin clave) y baja el brillo por encima del mínimo de noche. Con el cielo del todo gris aplica la reducción elegida (25 % por defecto, hasta 60 %). La gráfica del panel muestra la curva con esa bajada y el editor, la de cielo despejado. Sin datos durante 3 horas, se usa la curva normal. Se elige cómo se mide el cielo:
    - *Combinado* (por defecto): 70 % radiación solar y 30 % nubes por capas; con el sol muy bajo, solo las capas.
    - *Radiación solar*: luz prevista en el suelo comparada con la de un cielo despejado a la misma hora (modelo de Haurwitz). Con el 90 % o más no baja nada; con el 25 % baja del todo. Con el sol muy bajo se pasa a las capas.
    - *Nubes por capas*: las bajas cuentan del todo, las medias un 60 % y las altas un 15 %.
    - *Nubosidad total*: todas las nubes cuentan igual, a partir del 20 % (como hasta la 2.6).
  - *Borrar el ajuste manual cada mañana*: al amanecer se quita la corrección manual sobre la curva. Con «Aprender de mis ajustes», un ajuste mantenido 2 minutos ya se ha guardado como punto y no se borra; con nubes, ese punto se guarda como brillo de cielo despejado.
- **Atajos de brillo.** Tres atajos con nombre y porcentaje a tu gusto (por defecto Series 10 %, Normal 50 % y Fotos 100 %). Se activan con su tecla, por URL o desde el panel si se marca *Ajustes › Atajos › Mostrar los atajos en el panel* (desactivado por defecto). Después de usar uno, la curva vuelve sola al amanecer siguiente o al cabo del tiempo elegido en *Ajustes › Atajos* (30 minutos, 1, 2 o 4 horas, o nunca); el panel indica cuándo. A cada atajo se le puede asignar una tecla global: una de F3 a F20 o una combinación con ⌘ o ⌃. No necesita permisos.
- **Botones del monitor.** Si cambias el brillo en el propio monitor, DayLux lo detecta en unos 15 segundos (o al abrir el panel) y lo toma como un ajuste manual. Se puede desactivar en *Ajustes › Monitor*.
- **Pantalla de bloqueo visible al encender.** El monitor recuerda el último brillo y DayLux no arranca hasta iniciar sesión, así que al apagar, reiniciar o cerrar sesión deja el monitor al 50 % (se cambia o se desactiva en *Ajustes › Monitor*). No actúa si se va la luz o se fuerza el apagado.
- **Actualización desde GitHub.** DayLux busca versiones nuevas en la rama `app` de este repositorio al abrirse y cada 6 horas. Si hay una, el panel muestra «Actualizar»: la descarga, comprueba que lleva la misma firma que la instalada, la sustituye y se reinicia. La búsqueda se puede desactivar en *Ajustes › General*.
- **Brillo por app.** En *Ajustes › Apps* se añade una app y se elige su brillo. Mientras está delante se usa ese brillo, también en modo manual; al cambiar de app vuelve la curva o el brillo que hubiera. Si se mueve con F1/F2 o el panel, el cambio dura hasta salir de la app y no afecta a la curva ni a «Aprender de mis ajustes».
- **Teclas de brillo** del teclado (F1/F2 en teclados Apple), con un indicador en pantalla. El tamaño de cada paso se elige en *Ajustes › Teclado* (de 1 a 10 %; por defecto 16 pasos). Si se mantiene la tecla, el brillo sigue cambiando. Con Mayúsculas + Opción, los pasos son finos.
- **Icono** con versión clara y oscura (formato Icon Composer de macOS 26) e icono de la barra con el mismo logo en monocromo.
- **Panel en la barra de menús** con módulos: brillo, automático, nubes y tu curva de hoy sobre el cielo, igual que en Ajustes (al pasar el ratón muestra la hora y el brillo exacto). Abajo, el aviso de versión nueva con «Actualizar», los ajustes y salir. Opción de mostrar el % junto al icono.
- **Ventana de ajustes** con barra lateral y ocho secciones: Curva, Días nublados, Apps, Atajos, Teclado, Monitor, General y Acerca de.
- **Control por URL** para BetterTouchTool, Atajos o Terminal (`open "daylux://…"`):

  | URL | Acción |
  |---|---|
  | `daylux://auto` | Activa la curva solar |
  | `daylux://manual` | Modo manual |
  | `daylux://toggle` | Alterna entre curva y manual |
  | `daylux://set?brightness=70` | Fija el brillo (0–100) |
  | `daylux://up` · `daylux://down` | Sube o baja un paso |
  | `daylux://preset/1` | Aplica el atajo 1, 2 o 3 |
- **Aviso si el monitor no responde.** Cada minuto comprueba que el monitor sigue contestando por DDC/CI. Si no lo encuentra, no contesta o no acepta los cambios de brillo, muestra un aviso en el panel con un botón «Reintentar» y vuelve a buscarlo solo cada minuto. Con las pantallas en reposo no se comprueba.
- **Copia de seguridad de los ajustes.** En *Ajustes › General*, «Exportar…» guarda en un archivo `.json` la curva, los atajos y el resto de ajustes; «Importar…» los carga desde uno.
- Vuelve a detectar el monitor al despertar el Mac o al reconectarlo. Opción de abrirse al iniciar sesión.

## Requisitos

- Mac con Apple Silicon y macOS 13 o posterior.
- Monitor conectado por Thunderbolt, USB-C o DisplayPort. El puerto HDMI de los Mac con chip M no admite DDC.
- DDC/CI activado en el menú del monitor. En el PA32QCV la escala DDC de brillo es 0–400 (se ajusta en la app).

## Privacidad

Para dibujar el cielo y ajustar el brillo en días nublados, DayLux consulta [Open-Meteo](https://open-meteo.com) cada 30 minutos con las coordenadas redondeadas a dos decimales, aunque la opción de nubes esté desactivada. Sin internet, el cielo se dibuja despejado y se usa la curva normal.

## Permisos

- **Ubicación** (opcional): para calcular el sol. Sin ella se usan las coordenadas escritas a mano.
- **Primera apertura**: en macOS 27.3, hay que abrirla una vez con «Abrir igualmente» (Ajustes › Privacidad y seguridad) para que macOS respete sus permisos.
- **Teclas de brillo**: activar la app en *Ajustes del Sistema › Privacidad y seguridad › Monitorización de los dispositivos de entrada* (la app escucha las teclas). Si además está en *Anulación de las protecciones del sistema y las apps*, las intercepta para que macOS no las procese. Alternativa sin permisos: activar «Usar F1, F2, etc. como teclas de función estándar» en Ajustes › Teclado y la opción equivalente de la app.

## Compilación

Cada cambio en `main` se compila en GitHub Actions (macOS), y el resultado queda como artefacto `DayLux`. Para compilar en local hacen falta las Command Line Tools de Xcode:

```bash
./build.sh                      # crea build/DayLux.app
build/DayLux.app/Contents/MacOS/DayLux --probe   # comprueba el DDC
```

La app se firma con un certificado propio y estable (secretos `SIGN_P12` y `SIGN_P12_PASSWORD`), para que macOS conserve los permisos entre versiones. Sin esos secretos se firma ad hoc.

## Instalación

El zip de cada versión (`DayLux_vX.Y.Z.zip`) se publica en la rama `app`. Desde la 2.5.0, la propia app avisa de las versiones nuevas y las instala con «Actualizar». Para instalarla a mano, se descomprime y se sustituye `DayLux.app` en Aplicaciones. En macOS 27.3, una app sin notarizar tiene que abrirse una vez con «Abrir igualmente» (Ajustes › Privacidad y seguridad) para que macOS respete el permiso de las teclas.

## Diagnóstico

La app escribe un registro breve en `~/Library/Logs/DayLux.log`: arranque, permisos, monitor detectado, avisos de DDC, brillo cambiado en el monitor, actualizaciones, URL recibidas e importación o exportación de ajustes. Las pulsaciones de teclas ya no se registran.

---

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/yuskilabs-oscuro.svg">
    <img src="assets/yuskilabs-claro.svg" alt="Yuski Labs" width="160">
  </picture>
</p>
