# BrilloSolar

App de barra de menús para macOS que ajusta el brillo de un monitor externo por **DDC/CI**. Sigue una curva que depende de la **posición del sol** en tu ubicación, al estilo del modo «Location» de Lunar. Pensada para el ASUS ProArt PA32QCV, aunque debería funcionar con cualquier monitor que acepte DDC/CI.

<p align="center"><img src="assets/icon.png" width="160" alt="Icono de BrilloSolar"></p>

## Qué hace

- **Curva solar.** Calcula la altura del sol cada 15 segundos (algoritmo de la NOAA) y ajusta el brillo con toda la resolución DDC del monitor (en el PA32QCV, pasos de un cuarto de punto). Usa el brillo mínimo cuando el sol está por debajo de la elevación de «noche» (−6° por defecto) y el máximo al mediodía solar de cada día, también en invierno. Entre medias sigue una curva ajustable (factor de 0,05 a 5).
- **Ajuste manual aprendido.** Si mueves el brillo con la curva activa, ese cambio se guarda como corrección sobre toda la curva.
- **Teclas de brillo** del teclado (F1/F2 en teclados Apple), con un indicador en pantalla. El tamaño de cada paso se elige en el panel (de 1 a 10 %; por defecto 16 pasos). Con Mayúsculas + Opción, los pasos son finos.
- **Panel en la barra de menús** con la gráfica del día, la elevación del sol, el amanecer y el ocaso.
- Vuelve a detectar el monitor al despertar el Mac o al reconectarlo. Opción de abrirse al iniciar sesión.

## Requisitos

- Mac con Apple Silicon y macOS 13 o posterior.
- Monitor conectado por Thunderbolt, USB-C o DisplayPort. El puerto HDMI de los Mac con chip M no admite DDC.
- DDC/CI activado en el menú del monitor. En el PA32QCV la escala DDC de brillo es 0–400 (se ajusta en la app).

## Permisos

- **Ubicación** (opcional): para calcular el sol. Sin ella se usan las coordenadas escritas a mano.
- **Primera apertura**: en macOS 27.3, hay que abrirla una vez con «Abrir igualmente» (Ajustes › Privacidad y seguridad) para que macOS respete sus permisos.
- **Teclas de brillo**: activar la app en *Ajustes del Sistema › Privacidad y seguridad › Monitorización de los dispositivos de entrada* (la app escucha las teclas). Si además está en *Anulación de las protecciones del sistema y las apps*, las intercepta para que macOS no las procese. Alternativa sin permisos: activar «Usar F1, F2, etc. como teclas de función estándar» en Ajustes › Teclado y la opción equivalente de la app.

## Compilación

Cada cambio en `main` se compila en GitHub Actions (macOS), y el resultado queda como artefacto `BrilloSolar`. Para compilar en local hacen falta las Command Line Tools de Xcode:

```bash
./build.sh                      # crea build/BrilloSolar.app
build/BrilloSolar.app/Contents/MacOS/BrilloSolar --probe   # comprueba el DDC
```

La app se firma con un certificado propio y estable (secretos `SIGN_P12` y `SIGN_P12_PASSWORD`), para que macOS conserve los permisos entre versiones. Sin esos secretos se firma ad hoc.

## Instalación

Con «Instalar versiones nuevas automáticamente» activado en el panel, la app vigila esa carpeta e instala sola cualquier versión mayor firmada con el mismo certificado (pide permiso para Descargas la primera vez).

El zip de cada versión se publica en la rama `app`. En el Mac se deja en `~/Downloads/Apps/BrilloSolar-build/` junto a `Instalar.command` (instalación normal), `Gatekeeper.command` (instalación con «Abrir igualmente») y `Diagnostico.command` (copia el registro).

## Diagnóstico

La app escribe un registro en `~/Library/Logs/BrilloSolar.log`.

---

yuskilabs
