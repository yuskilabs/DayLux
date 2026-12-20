import base64,sys
exec(open('one.py').read().split("F=base64")[0])
MARK=V[3][1]
K={w:base64.b64encode(open(f'kanit{w}.woff2','rb').read()).decode() for w in (300,400,500,700)}
FF=''.join(f"@font-face{{font-family:K;font-weight:{w};src:url(data:font/woff2;base64,{K[w]})}}" for w in K)
TG='<linearGradient id="tg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#FF9A1F"/><stop offset="1" stop-color="#F2484A"/></linearGradient>'
def lockup(textcol, fs=300, gap=60):
    # coordenadas del logo: pies del arco en y=120; el texto comparte esa línea base
    return f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="-340 -300 1900 500" width="1900" height="500">{D.replace("</defs>",TG+"</defs>")}{MARK}
<text x="{300+gap}" y="120" font-family="K" font-size="{fs}" fill="{textcol}"><tspan font-weight="500">Day</tspan><tspan font-weight="700" fill="url(#tg)">Lux</tspan></text></svg>'''
def page(body,bg='transparent',w=1900,h=500): return f'<html><head><meta charset="utf-8"><style>{FF} html,body{{margin:0;background:{bg};width:{w}px;height:{h}px;overflow:hidden}}</style></head><body>{body}</body></html>'
open('b_claro.html','w').write(page(lockup('#141418')))
open('b_oscuro.html','w').write(page(lockup('#F2F2F4')))
icon=f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024">{D}
<defs><filter id="sh" x="-10%" y="-10%" width="120%" height="125%"><feDropShadow dx="0" dy="10" stdDeviation="12" flood-color="#000" flood-opacity=".22"/></filter></defs>
<rect x="100" y="100" width="824" height="824" rx="185" fill="url(#sq)" filter="url(#sh)"/>
<rect x="100" y="100" width="824" height="824" rx="185" fill="none" stroke="#D9D9DE" stroke-width="3"/>
<g transform="translate(500 578)">{MARK}</g></svg>'''
open('icon.html','w').write(page(icon,w=1024,h=1024))
dark=icon.replace('fill="url(#sq)" filter','fill="url(#sqd)" filter').replace('stroke="#D9D9DE"','stroke="#3A3D45"').replace('<defs><filter','<defs><linearGradient id="sqd" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#2E3038"/><stop offset="1" stop-color="#17181D"/></linearGradient><filter')
open('icon_dark.html','w').write(page(dark,w=1024,h=1024))
# banner del LÉEME 1280x400, como el de Sweeep
hero=f'''<div style="position:relative;width:1280px;height:400px;background:radial-gradient(ellipse 700px 380px at 30% 35%,#3A2A1C 0%,#1B1E25 60%,#141519 100%);font-family:K">
<div style="position:absolute;left:0;right:0;top:78px;text-align:center"><img src="b_oscuro_crop.png" style="height:150px"></div>
<div style="position:absolute;left:0;right:0;top:288px;text-align:center;color:#F1F1F3;font-weight:400;font-size:33px">Ajusta el brillo de tu monitor según el sol</div></div>'''
open('hero.html','w').write(page(hero,w=1280,h=400))
layer=f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024">{D}<g transform="translate(497 594) scale(1.243)">{MARK}</g></svg>'''
open('layer.html','w').write(page(layer,w=1024,h=1024))
