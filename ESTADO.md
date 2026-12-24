# DayLux (antes BrilloSolar): estado del proyecto

Última actualización: 24/12/2026 · última versión: **2.10.0**

## Qué es

App de barra de menús para macOS (Swift + SwiftUI, sin Xcode). Ajusta por **DDC/CI** el brillo del monitor **ASUS ProArt PA32QCV** siguiendo una curva según la posición del sol, al estilo del modo Location de Lunar. Además, F1/F2 del teclado controlan el brillo del monitor.

- Repositorio: `yuskilabs/DayLux` (público; antes `yuskilabs/brillosolar`, GitHub redirige). Identificador: `com.yuskilabs.daylux` desde la 2.0 (antes `com.yuskilabs.brillosolar`; la 2.0 trae sus ajustes la primera vez).
- Mac: Apple Silicon, **macOS 27.3**, Magic Keyboard con Touch ID y teclado numérico, ratón Logitech G502 X.
- Monitor por Thunderbolt/USB-C. **Escala DDC de brillo 0–400** (el monitor informa 400). VCP 0x10.

## Cómo se compila y se entrega (flujo actual, desde el 20/12/2026)

1. Se sube el cambio a `main`. GitHub Actions (`.github/workflows/compilar.yml`, runner `macos-26-intel` desde el 23/12/2026, que genera la app para Apple Silicon; los `macos-latest` se quedaban sin máquinas y fallaban tras 15-20 min en cola) compila con `build.sh`, firma con el certificado estable y publica el zip en la rama **`app`** (`DayLux_vX.Y.Z.zip` + `VERSION.txt`).
2. Desde la sesión de Claude: `git clone --depth 1 -b app https://github.com/yuskilabs/DayLux` y **enviar el zip a Alejandro por el chat**, con la versión en el nombre (`DayLux_vX.Y.Z.zip`).
3. Alejandro lo descomprime y sustituye la app en Aplicaciones él mismo. Desde la 2.5.0 también puede pulsar «Actualizar» en el panel: la app lee `VERSION.txt` y el zip de la rama `app` (raw.githubusercontent.com, con caché de 5 min). Todo lo que se sube a `main` y compila llega así a la app: no subir versiones a medias.
4. **No se escribe nada en el Mac de Alejandro**: ni la carpeta `~/Downloads/Apps/BrilloSolar-build` ni los `.command` (Instalar, Gatekeeper, Diagnostico) se usan ya.
5. Si tras instalar una versión desde el zip dejan de funcionar F1/F2, Alejandro lo dirá y se revisa. Recordatorio: en macOS 27.3 la app tuvo que abrirse una vez con «Abrir igualmente» (Ajustes › Privacidad y seguridad) para que macOS respetara el permiso de Monitorización de entrada; un zip descargado lleva cuarentena y puede volver a pedirlo.
6. Registro de la app: `~/Library/Logs/DayLux.log` (si hace falta, se le pide a Alejandro).

Historia: hasta la 1.5 se copiaba el zip a `~/Downloads/Apps/BrilloSolar-build` y se instalaba con `Instalar.command` o con la autoinstalación de la app (1.4-1.5). Alejandro pidió dejarlo y recibir el zip por el chat.

## Firma

- Certificado autofirmado «Yuskilabs» (válido hasta 2046) desde la 2.4.0; antes era «BrilloSolar Yuskilabs». El workflow toma el nombre y el certificado del propio secreto. SHA-1: `0d1a0be04c433dde423baefa114a8ea7f9d6cfbd`. Secretos del repositorio: `SIGN_P12` y `SIGN_P12_PASSWORD`. La clave nunca va en el código.
- Requisito designado estable: `identifier "com.yuskilabs.daylux" and certificate root = H"0d1a0be0…cfbd"`. Así macOS **conserva los permisos entre versiones**.
- El Mac **no** necesita confiar en el certificado (probado: con y sin confianza funciona igual).

## Teclas de brillo en macOS 27.3: lo que funciona y lo que no

**Funciona (1.2.3):** lectura del teclado a nivel **HID** (IOHIDManager: F1 = uso 0x3A, F2 = 0x3B de la página 0x07; también brillo del bloque de consumo 0x6F/0x70) con el permiso **Monitorización de los dispositivos de entrada**. El Magic Keyboard aparece como dos dispositivos HID; hay antirrebote de 60 ms.

**Requisito clave:** la app tuvo que abrirse **una vez con «Abrir igualmente»** (Gatekeeper) para que macOS respetara sus permisos. Si algún día deja de funcionar, abrir la app desde Aplicaciones con la marca de cuarentena (la trae el zip descargado) y pulsar Ajustes › Privacidad y seguridad › Abrir igualmente.

**No funciona / descartado:**
- Accesibilidad: en 27.3 esa sección solo admite apps de accesibilidad (lectores de pantalla…).
- **Anulación de las protecciones del sistema y las apps**: aunque se añada con «Controlar todo el Mac», `CGPreflightPostEventAccess` sigue en false y no se puede crear un event tap que intercepte. Solo lo consiguen apps con Developer ID (Lunar, BetterTouchTool…). No hace falta añadir DayLux ahí.
- Event tap de sesión (NX_SYSDEFINED subtipo 8): en un Mac sin pantalla integrada, macOS se queda las teclas de brillo y **nunca llegan** a la sesión (solo llegan eventos de ratón, subtipo 7).
- Firma ad hoc: el permiso se pierde en cada compilación.
- Confiar en el certificado en el llavero: no era necesario.

**Alternativa sin permisos (también funciona):** marcar «Usar F1, F2… como teclas de función estándar» en Ajustes › Teclado y activar en la app «Usar F1/F2 como teclas de función» (atajos globales de Carbon). Inconveniente: el resto de teclas especiales necesitan fn.

**Detalles:**
- El indicador de la barra de estado («Está accediendo al teclado y al ratón») es normal. Su botón abre «Anulación de las protecciones», aunque el permiso real está en Monitorización.
- En Monitorización, BrilloSolar puede salir con icono genérico (caché de Ajustes).
- Lunar está instalado: si se abre, puede pelearse por el brillo.
- Compilar en el Mac del usuario con las Command Line Tools: `@State` de SwiftUI falla (falta el plugin de macros), por eso no se usa.
- Los servidores de artefactos de GitHub Actions están bloqueados desde la sesión de Claude y desde el Mac; por eso se publica en la rama `app`. Los secretos del repositorio no se pueden crear desde la sesión: los pone el usuario a mano.

## Funciones actuales

- Curva solar (NOAA): mínimo con el sol por debajo de −6°, máximo al mediodía solar de cada día, factor de curva ajustable, transiciones suaves.
- Ajuste manual aprendido como corrección sobre la curva, sin bajar la noche del mínimo si se hizo de día (2.6.1).
- Ubicación del Mac o coordenadas manuales (Málaga por defecto).
- F1/F2 con indicador en pantalla. Tamaño del paso elegible en el panel (1, 2, 3, 4, 5, 6,25 o 10 %; por defecto 6,25 % = 16 pasos). Mayúsculas + Opción: paso fino (la cuarta parte, mínimo 1 %). Al mantener la tecla, se repite (2.4.1).
- Panel con el cielo real, arco del día y módulos (2.8.0), con nubes en 3D (2.9.0). Ventana de ajustes con barra lateral (2.3.0).
- Brillo por app mientras está delante (2.4.0). Abrir al iniciar sesión. Redetección al despertar o reconectar.
- Icono: logo DayLux (arco afilado con sol), versión clara y oscura.
- Aviso de DDC en el panel y copia de seguridad de ajustes en un .json (2.1.0).
- Opciones para días nublados: cielo según Open-Meteo, con cuatro formas de medirlo (2.7.0), y borrado del ajuste manual cada mañana (2.2.0).

## Historial

- 1.0: primera versión compilada en el Mac (ad hoc).
- 1.1: GitHub + firma estable + registro de diagnóstico + identificador com.yuskilabs.
- 1.2: escucha por Monitorización de entrada + icono del usuario.
- 1.2.1: lectura HID del teclado.
- 1.2.2: igual, instalada con Gatekeeper («Abrir igualmente»): aquí empezó a funcionar.
- 1.2.3: arreglo de la doble pulsación.
- 1.3: ajuste en el panel para el tamaño del paso de F1/F2.
- 1.4: autoinstalación desde la carpeta de Descargas, con interruptor en el panel (desactivada por defecto).
- 1.4.1: botón grande de Ajustes en el panel (antes era un triángulo pequeño).
- 1.4.2: los ajustes no se veían al desplegarlos (ScrollView sin altura fija en MenuBarExtra); ahora tienen altura fija de 440.
- 1.5: brillo con resolución DDC completa (pasos de 1/4 de punto en el PA32QCV, recálculo cada 15 s, transición suave a 50 ms por escritura); curva con escala logarítmica de 0,05 a 5; la autoinstalación borra los zips antiguos y deja la versión actual y la anterior.
- 1.6: quitada la autoinstalación (y el permiso de Descargas). Entrega por el chat.
- 1.7: icono de barra propio (arco solar con el sol pasado el mediodía; relleno en automático, hueco en manual), cabecera con icono y nombre en el panel, ajustes sin desplazamiento. Banners en `assets/banner-claro.png` y `assets/banner-oscuro.png` (script `assets/draw_banner.py`).
- 1.7.1: icono de barra con arco más pequeño, sol más grande y trazo más grueso. Banner con letra redondeada tipo Helvetica Rounded Bold (M PLUS Rounded 1c ExtraBold, libre) y texto centrado con el logo.
- 1.7.2: banner definitivo (Nunito: «Brillo» 600, «Solar» 900 con degradado ámbar; altura de la B = pantalla del monitor del logo, línea base en su borde inferior). El panel muestra el banner arriba, versión clara u oscura según el modo del sistema.
- 1.8.0: curva con puntos editables (ventana «Editar curva…», por altura del sol, mañana y tarde independientes; sustituye a mínimo/máximo/factor, con migración automática). «Añadir este brillo a la curva» y opción «Aprender de mis ajustes» (2 min, desactivada por defecto). Tres atajos de brillo editables (Series 10, Normal 50, Fotos 100) y botón «Curva solar». URL brillosolar:// (auto, manual, toggle, set?brightness=N, up, down, preset/N). Tooltip en la gráfica. % opcional junto al icono. Logo de Yuskilabs al final del LÉEME.
- 2.0.0: la app pasa a llamarse **DayLux** (identificador `com.yuskilabs.daylux`, zip `DayLux_vX.Y.Z.zip`). Traspaso automático de ajustes, curva y atajos desde BrilloSolar. Logo nuevo: arco afilado con degradado y sol con rayos pasado el mediodía; letra Kanit («Day» 500, «Lux» 700 con degradado). Icono con versión clara y oscura (AppIcon.icon de Icon Composer compilado con actool; AppIcon.icns de reserva). Icono de la barra con el mismo logo en monocromo, y el % dibujado dentro de la imagen para que quede centrado. URL `daylux://`. Scripts de la marca en assets/marca/.
- 2.0.1: vuelven los sliders «Brillo mínimo (noche)» y «Brillo máximo (mediodía)» en Ajustes, conectados a la curva (mueven sus puntos de noche y mediodía y escalan los intermedios en proporción). «Sol a partir del cual es noche» pasa a llamarse «Altura del sol para el brillo de noche», con explicación.
- 2.0.2: se quitan las URL antiguas brillosolar:// (Alejandro no las usa); solo queda daylux://.
- 2.10.0 (24/12/2026): la gráfica de la curva, en el panel y en Ajustes, muestra solo las horas en que cambia el brillo (idea de Alejandro: la noche es siempre igual), desde una hora antes hasta una hora después (`DayWindow` en `Sources/CurveView.swift`); se ajusta sola a cada época del año. De noche, el punto de ahora se queda en el borde. En el panel es más alta y tiene el aspecto del editor: cielo, línea blanca y tus puntos (allí no se arrastran).
- 2.9.0 (24/12/2026): nubes realistas (las de la 2.8.0, hechas con formas simples, le parecieron «muy cutres»; aprobó la maqueta de DayLux-diseno/nubes de los archivos del proyecto). `Sources/Clouds.swift` las calcula con Metal recorriendo la capa en 3D, con luz y sombras; el shader se compila en marcha (`makeLibrary(source:)`), así que no hace falta Xcode. Sale una imagen fija de 680×428 que se guarda y solo se rehace si cambian el sol, las nubes o el tiempo (valores redondeados en `CloudRequest`). Cada día usa una de cuatro formaciones. Si Metal fallara, se ve el cielo sin nubes y queda en el registro. Rayo con ramas y sombra fina en el tramo claro del arco. Medido en GitHub: la preparación al abrir la app, 1,2 s una vez; cada imagen, 40-80 ms de tarjeta gráfica y 1 ms de procesador.
- 2.8.0 (24/12/2026): rediseño del panel y de los Ajustes (Alejandro eligió el «11» tras varias rondas de maquetas, en DayLux-diseno/rediseno-3 de los archivos del proyecto). Cabecera con el cielo real (`Sources/SkyView.swift`, dibujado con Canvas y fijo, sin animación): colores por altura del sol, distintos al amanecer y al atardecer, y según el tiempo; cirros, altocúmulos, cúmulos o cielo cubierto según las capas de Open-Meteo; lluvia, tormenta, niebla y nieve. Arco del logo como avance del día, con la luna y su fase de noche (`Sources/DayArc.swift`). Tiempo y temperatura bajo el porcentaje; sol que queda, en la ayuda del arco. Módulos (`Sources/PanelParts.swift`): slider grueso, Automático, Nubes, curva con hora y % al pasar el ratón, y aviso de actualización abajo. Los atajos salen del panel (no los usa) y se pueden mostrar con una opción en Ajustes › Atajos. Ajustes con barra lateral flotante de cristal, cielo en el editor de la curva y mínimo y máximo con la cifra en grande. Letra Kanit incluida en la app (licencia OFL). Open-Meteo se consulta siempre, aunque no se baje el brillo por nubes, porque hace falta para dibujar el cielo. Comprobado con capturas en GitHub Actions; ahí «Acerca de» se queda parada al pedir el icono al servicio de iconos de macOS (es del servidor, no de la app).
- 2.7.0 (24/12/2026): «Cómo se mide» en Días nublados (idea de Alejandro): Combinado (por defecto), Radiación solar, Nubes por capas o Nubosidad total (`Sources/Sky.swift`). Fórmulas ajustadas con un año de datos por horas de Open-Meteo en Málaga (20/12/2025-20/12/2026, 4174 horas de luz): radiación / cielo despejado de Haurwitz, gris = (0,9 − índice) / 0,65; capas = 1 − (1 − baja^2,5)(1 − 0,6·media^2,5)(1 − 0,15·alta^2,5), con correlación 0,90 con la radiación frente a 0,71 de la nubosidad total, que de media bajaba más del doble de lo que correspondía. Combinado = 70 % radiación + 30 % capas. La radiación es la media de la hora anterior: se sitúa en el centro de esa hora. Ajustes compara lo que bajaría ahora cada método.
- 2.6.1 (23/12/2026): arreglos de la auditoría de la 2.6.0. Los botones del monitor se leen antes de aplicar la curva (antes la curva podía pisar el cambio). Cada brillo escrito se comprueba leyéndolo y se repite hasta dos veces; si no se confirma, no se toma por un ajuste del usuario y se reenvía cada 15 s; tras despertar o reconectar no se leen los botones durante 10 s. Los sliders de mínimo y máximo ya no aplanan la curva al juntarse. Escala DDC limitada a 1-65535 (un valor enorme cerraba la app) y aplicada también en manual. Coordenadas a mano con coma o punto y con límites. Transición suave de unas 25 escrituras de verdad (antes casi 100). El aviso de DDC solo cuenta transiciones completas fallidas. El aviso de ubicación se quita al recuperarla y se reintenta a los 5 min. Un ajuste manual de día no baja la noche del mínimo configurado (decisión de Alejandro); si de noche se elige menos, se respeta.
- 2.6.0 (23/12/2026): al apagar, reiniciar o cerrar sesión (willPowerOff y evento de cierre con motivo) deja el monitor al 50 % para que se vea la pantalla de bloqueo al encender (Alejandro se la encontraba al 20 %). Ajustes › Monitor. Si el apagado se cancela, a los 60 s vuelve el brillo de antes; en manual, al arrancar se recupera el brillo que había.
- 2.5.0 (23/12/2026): actualización desde GitHub (`Sources/Updater.swift`): busca al abrir, cada 6 h y al abrir el panel si ha pasado 1 h; instala solo al pulsar «Actualizar»; exige el requisito de firma de la app en marcha y una versión mayor; si cambia el certificado, la actualización se rechaza y hay que instalar a mano. Vuelta automática a la curva tras un atajo (por defecto al amanecer). Teclas globales para los tres atajos (`Sources/PresetKeys.swift`, Carbon, sin permisos). Los cambios hechos con los botones del monitor se leen cada 15 s y cuentan como ajuste manual; solo si antes el monitor devolvía lo escrito, para no confundirse con modos que ignoran el brillo.
- 2.4.1 (23/12/2026): arreglos de teclado y de brillo por app. El paso fino (Mayúsculas + Opción) no funcionaba con la lectura HID, que es la que usa el Mac de Alejandro. Al mantener F1/F2 el brillo sigue cambiando (el HID solo avisa al pulsar y soltar; la app repite cada 80 ms tras 0,4 s, con tope de 10 s). Si DayLux arrancaba en manual con una app con brillo propio delante, al salir de ella se ponía al 50 %; ahora vuelve al brillo que tenía el monitor.
- 2.4.0 (23/12/2026): brillo por app (Ajustes › Apps): cada app tiene su propio % mientras está delante; al salir vuelve la curva o el brillo manual anterior. DayLux no cuenta como app activa (así se ajusta viendo el resultado). Los cambios con F1/F2 dentro de esa app son pasajeros y no se aprenden. Firma nueva a nombre de «Yuskilabs»: hay que volver a dar una vez el permiso de Monitorización de entrada. Sección «Acerca de» con el logo de Yuskilabs, versión y atribución a Open-Meteo. Menos naranja a petición de Alejandro: textos en negro (blanco en oscuro) y selección de la barra lateral en gris; el naranja queda en interruptores, sliders y curva.
- 2.3.0 (22/12/2026): ventana de ajustes aparte (`Sources/SettingsWindow.swift`) con barra lateral y seis secciones (Curva con el editor integrado, Días nublados, Atajos, Teclado, Monitor y General); se crea al abrirla y se libera al cerrarla. El panel queda con lo esencial y un botón «Ajustes…»; se quitan de él los ajustes desplegables, la elevación, «Curva solar» (equivale al automático) y «Volver a buscar monitor» (pasa a Monitor). Desaparece la ventana «Curva de brillo». Gráfica con el degradado de la marca; en el panel solo se marca el momento actual (antes los puntos quedaban fuera de la curva con nubes). Alejandro eligió la barra lateral frente a pestañas.
- 2.2.0 (22/12/2026): opción «Bajar el brillo si está nublado» (Open-Meteo, nubosidad por horas cada 30 min, interpolada; reducción sobre lo que queda por encima del mínimo de noche, lineal del 20 al 100 % de nubes, 25 % por defecto; sin datos en 3 h no se aplica; aprender o «Añadir a la curva» guarda el valor de cielo despejado). Opción «Borrar el ajuste manual cada mañana» (al amanecer, una vez al día). Nubosidad en el panel junto a amanecer/ocaso. Alejandro la pidió tras un día nublado aunque antes la había descartado; la probará y se ajusta si no va bien.
- 2.1.0: se quita el registro detallado de teclas (cada pulsación HID, event tap, atajo y el monitor pasivo de diagnóstico); quedan solo líneas de arranque y permisos. Aviso en el panel si el monitor no responde por DDC (no detectado, sin lectura, deja de responder en 2 comprobaciones seguidas de cada minuto o 3 escrituras fallidas), con botón «Reintentar» y nueva búsqueda automática cada minuto; no se comprueba con las pantallas en reposo. «Exportar ajustes…» e «Importar ajustes…» en Ajustes › Copia de seguridad (archivo .json con curva, atajos y ajustes; todos los campos opcionales).

## Ideas pendientes

- Versión simplificada del icono para tamaños pequeños.

En espera (22/12/2026, ideas sacadas de Lunar, Dimly, Crisp y MonitorControl). Alejandro las deja aparcadas para no complicar la app; no proponerlas de nuevo salvo que él las pida:
- Apagar el monitor con un atajo (negro con capa + brillo 0, o reposo de pantalla de macOS; F13-F19; daylux://off).
- Contraste por DDC (slider en el panel y valor opcional en los atajos).
- Perfil ICC en los atajos (solo el perfil de macOS, no el modo del monitor).
- También ofrecidas y no elegidas: bajar de 0 % por software, cambio de entrada por DDC, atajo para alternar auto/manual y tope nocturno de F2.
