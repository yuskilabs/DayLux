import base64,math
D='''<defs>
<linearGradient id="ga" gradientUnits="userSpaceOnUse" x1="-300" y1="0" x2="300" y2="0"><stop offset="0" stop-color="#FF5A3C"/><stop offset=".5" stop-color="#FF9A1A"/><stop offset="1" stop-color="#FFC92E"/></linearGradient>
<radialGradient id="gs" cx=".4" cy=".35" r=".7"><stop offset="0" stop-color="#FFE27A"/><stop offset="1" stop-color="#FFB000"/></radialGradient>
<linearGradient id="sq" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#FFFFFF"/><stop offset="1" stop-color="#ECECF0"/></linearGradient>
</defs>'''
def P(R,a): a=math.radians(a); return (R*math.cos(a), -R*math.sin(a))
def band(R,w0,w1,a0,a1,steps=60,taper=False):
    # tapered band along circle radius R from angle a0 to a1 (degrees, 180=left), width w0->w1
    out=[];inn=[]
    for i in range(steps+1):
        t=i/steps; a=a0+(a1-a0)*t; w=(w0+(w1-w0)*math.sin(math.pi*t)) if taper else w0+(w1-w0)*t
        out.append(P(R+w/2,a)); inn.append(P(R-w/2,a))
    pts=out+inn[::-1]
    return 'M '+' L '.join(f'{x:.1f} {y:.1f}' for x,y in pts)+' Z'
def rays(cx,cy,r1,r2,w,dirs):
    s=''
    for d in dirs:
        a=math.radians(d)
        s+=f'<line x1="{cx+r1*math.cos(a):.1f}" y1="{cy-r1*math.sin(a):.1f}" x2="{cx+r2*math.cos(a):.1f}" y2="{cy-r2*math.sin(a):.1f}" stroke="#FFB300" stroke-width="{w}" stroke-linecap="round"/>'
    return s
R=250; cy=120
def at(a,off=0): x,y=P(R+off,a); return x,y+cy
V=[]
# A: banda uniforme, sol con rayos encima del arco pasado mediodía (con hueco)
sx,sy=at(60)
mask=f'<mask id="mA" maskUnits="userSpaceOnUse" x="-600" y="-600" width="1200" height="1200"><rect x="-600" y="-600" width="1200" height="1200" fill="#fff"/><circle cx="{sx:.1f}" cy="{sy-cy:.1f}" r="110" fill="#000"/></mask>'
V.append(('A · Arco uniforme, sol sobre él', mask+f'<g mask="url(#mA)" transform="translate(0 {cy})"><path d="{band(R,80,80,180,0)}" fill="url(#ga)"/></g>'+rays(sx,sy,112,146,24,[60-60,60-30,60,60+30,60+60])+f'<circle cx="{sx:.1f}" cy="{sy:.1f}" r="76" fill="url(#gs)"/>'))
# B: arco que se va engordando hasta el sol (estela)
sx,sy=at(45)
V.append(('B · Estela que crece hasta el sol', f'<g transform="translate(0 {cy})"><path d="{band(R,14,96,180,58)}" fill="url(#ga)"/></g>'+rays(sx,sy,100,136,24,[45-60,45-30,45,45+30,45+60])+f'<circle cx="{sx:.1f}" cy="{sy:.1f}" r="74" fill="url(#gs)"/>'))
# C: arco afilado en los extremos (como el de Gemini), sol encima en el centro-derecha separado
sx,sy=at(62,150)
V.append(('C · Arco afilado, sol por encima', f'<g transform="translate(0 {cy})"><path d="{band(R,16,112,180,0,90,True)}" fill="url(#ga)"/></g>'+rays(sx,sy,78,108,20,[0,45,90,135,180,225,270,315])+f'<circle cx="{sx:.1f}" cy="{sy:.1f}" r="56" fill="url(#gs)"/>'))
# D: arco afilado + sol en el arco (hueco), rayos hacia fuera
sx,sy=at(58)
mask=f'<mask id="mD" maskUnits="userSpaceOnUse" x="-600" y="-600" width="1200" height="1200"><rect x="-600" y="-600" width="1200" height="1200" fill="#fff"/><circle cx="{sx:.1f}" cy="{sy-cy:.1f}" r="108" fill="#000"/></mask>'
V.append(('D · Arco afilado, sol en el arco', mask+f'<g mask="url(#mD)" transform="translate(0 {cy})"><path d="{band(R,16,112,180,0,90,True)}" fill="url(#ga)"/></g>'+rays(sx,sy,110,144,24,[58-60,58-30,58,58+30,58+60])+f'<circle cx="{sx:.1f}" cy="{sy:.1f}" r="74" fill="url(#gs)"/>'))
F=base64.b64encode(open('outfit.woff2','rb').read()).decode()
def mark(c): return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="-330 -300 680 500">{D}{c}</svg>'
def icon(c): return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024">{D}<rect x="100" y="100" width="824" height="824" rx="185" fill="url(#sq)" stroke="#D9D9DE" stroke-width="4"/><g transform="translate(500 545)">{c}</g></svg>'
cards=''
for n,c in V:
    cards+=f'''<div class="card"><div class="t">{n}</div><div class="row"><div class="ic">{icon(c)}</div><div class="locks">
<div class="lock light"><div class="mk">{mark(c)}</div><div><span class="d">Day</span><span class="l">Lux</span></div></div>
<div class="lock dark"><div class="mk">{mark(c)}</div><div><span class="d">Day</span><span class="l">Lux</span></div></div>
<div class="small"><div class="s16">{icon(c)}</div><div class="s32">{icon(c)}</div><div class="s64">{icon(c)}</div></div></div></div></div>'''
html=f'''<html><head><meta charset="utf-8"><style>@font-face{{font-family:O;src:url(data:font/woff2;base64,{F});font-weight:700}}
body{{margin:0;background:#F4F4F6;font-family:O;font-weight:700;width:1400px}}.grid{{display:grid;grid-template-columns:1fr 1fr;gap:24px;padding:28px}}
.card{{background:#fff;border-radius:18px;padding:20px;box-shadow:0 2px 10px #0001}}.t{{font-size:22px;color:#333;margin-bottom:10px}}
.row{{display:flex;gap:18px;align-items:center}}.ic svg{{width:250px;height:250px}}.locks{{display:flex;flex-direction:column;gap:10px;flex:1}}
.lock{{display:flex;align-items:center;gap:14px;border-radius:12px;padding:12px 18px;font-size:52px;line-height:1}}
.lock.light{{background:#fff;border:1px solid #eee;color:#141418}}.lock.dark{{background:#1C1F26;color:#F2F2F4}}
.mk svg{{width:92px;height:68px;display:block}}.l{{background:linear-gradient(180deg,#FF9A1F,#F2484A);-webkit-background-clip:text;color:transparent}}
.small{{display:flex;gap:14px;align-items:flex-end;padding-left:6px}}.s16 svg{{width:16px;height:16px}}.s32 svg{{width:32px;height:32px}}.s64 svg{{width:64px;height:64px}}
</style></head><body><div class="grid">{cards}</div></body></html>'''
open('one.html','w').write(html)
