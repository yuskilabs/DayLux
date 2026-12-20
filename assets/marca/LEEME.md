# Marca DayLux

Scripts con los que se generaron el logo, el icono y los banners (fuente Kanit, de Google Fonts).

- `one.py`: geometría del logo (variante D: arco afilado y sol con rayos pasado el mediodía).
- `brand.py`: crea las páginas HTML del icono (claro y oscuro), la capa del icono de Icon Composer, los banners del panel y el del LÉEME. Necesita `kanit300/400/500/700.woff2` y `outfit.woff2` en la misma carpeta.
- `shot3.js`: las renderiza con Playwright (Chromium) en PNG con fondo transparente.

El icono de la barra de menús está dibujado en código (`Sources/MenuBarIcon.swift`) con la misma geometría.
