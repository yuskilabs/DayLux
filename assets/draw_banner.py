import math
from PIL import Image, ImageDraw, ImageFont, ImageFilter
OUT='/mnt/project-files/BrilloSolar-diseno/'
S=4  # supersampling

def lerp(a,b,t): return tuple(int(a[i]+(b[i]-a[i])*t) for i in range(len(a)))

# ---------- Icono de barra (misma geometría que en Swift: 22x18 pt) ----------
def bar_icon(scale, color, filled=True):
    W,H=22,18; k=scale*S
    im=Image.new('RGBA',(W*k,H*k),(0,0,0,0)); d=ImageDraw.Draw(im)
    cx,cy,r=11,2.6,7.2
    def P(x,y): return (x*k,(H-y)*k)
    lw=1.9*k; sa=62; gap=84
    box=[P(cx-r,cy+r),P(cx+r,cy-r)]
    for a0,a1 in ((180,sa+gap/2),(sa-gap/2,0)):
        d.arc(box,360-a0,360-a1,fill=color,width=int(lw))
        for a in (a0,a1):
            p=P(cx+(r-0.95)*math.cos(math.radians(a)),cy+(r-0.95)*math.sin(math.radians(a)))
            d.ellipse([p[0]-lw/2,p[1]-lw/2,p[0]+lw/2,p[1]+lw/2],fill=color)
    sx,sy=cx+(r-0.95)*math.cos(math.radians(sa)),cy+(r-0.95)*math.sin(math.radians(sa))
    sr=3.0
    a_,b_=P(sx-sr,sy+sr),P(sx+sr,sy-sr)
    if filled: d.ellipse([a_,b_],fill=color)
    else: d.ellipse([a_,b_],outline=color,width=int(1.5*k))
    for i in range(5):
        ang=math.radians(sa-72+36*i)
        p0=P(sx+4.6*math.cos(ang),sy+4.6*math.sin(ang)); p1=P(sx+6.2*math.cos(ang),sy+6.2*math.sin(ang))
        d.line([p0,p1],fill=color,width=int(1.5*k))
        for p in (p0,p1): d.ellipse([p[0]-0.75*k,p[1]-0.75*k,p[0]+0.75*k,p[1]+0.75*k],fill=color)
    return im.resize((W*scale,H*scale),Image.LANCZOS)

def menubar(dark):
    sc=2
    bg=(40,40,48) if dark else (236,236,240)
    fg=(255,255,255,235) if dark else (20,20,24,235)
    im=Image.new('RGB',(520*sc,60*sc),bg)
    f=ImageFont.truetype('/usr/share/fonts/opentype/inter/Inter-Medium.otf',14*sc)
    d=ImageDraw.Draw(im)
    x=24*sc
    for filled,label in ((True,'automático'),(False,'manual')):
        ic=bar_icon(sc,fg,filled)
        im.paste(ic,(x,21*sc-ic.height//2+9*sc),ic)
        d.text((x+30*sc,22*sc),label,font=f,fill=fg)
        x+=150*sc
    # icono actual (aprox. sun.max) a la derecha para comparar
    d.text((340*sc,22*sc),'tamaño real de la barra',font=f,fill=fg)
    return im

prev=Image.new('RGB',(1040,240),(255,255,255))
prev.paste(menubar(True),(0,0)); prev.paste(menubar(False),(0,120))
prev.save(OUT+'icono-barra-prueba.png')
big=Image.new('RGBA',(22*12*2+60,18*12+40),(255,255,255,255))
big.paste(bar_icon(12,(20,20,24,255),True),(20,20),bar_icon(12,(20,20,24,255),True))
big.paste(bar_icon(12,(20,20,24,255),False),(22*12+40,20),bar_icon(12,(20,20,24,255),False))
big.save(OUT+'icono-barra-ampliado.png')

# ---------- Logo (marca sin fondo) ----------
BLUE=(58,128,246); SKY=(110,180,255); AMBER=(255,196,61); ORANGE=(255,140,30)
def mark(size, monitor):
    k=size*S/1024
    im=Image.new('RGBA',(int(1024*k),int(1024*k)),(0,0,0,0)); d=ImageDraw.Draw(im)
    def P(x,y): return (x*k,y*k)
    cx,cy,rx,ry=512,560,345,300
    sa=58; gap=16
    lw=30*k
    def col(a):  # 180 -> 0 : azul -> ámbar -> naranja
        t=(180-a)/180
        return lerp(BLUE,SKY,t/0.35) if t<0.35 else (lerp(SKY,AMBER,(t-0.35)/0.3) if t<0.65 else lerp(AMBER,ORANGE,(t-0.65)/0.35))
    def arc(a0,a1):
        n=240
        for i in range(n):
            a=a0+(a1-a0)*i/n; b=a0+(a1-a0)*(i+1)/n
            p=P(cx+rx*math.cos(math.radians(a)),cy-ry*math.sin(math.radians(a))); q=P(cx+rx*math.cos(math.radians(b)),cy-ry*math.sin(math.radians(b)))
            d.line([p,q],fill=col(a)+(255,),width=int(lw))
            d.ellipse([p[0]-lw/2,p[1]-lw/2,p[0]+lw/2,p[1]+lw/2],fill=col(a)+(255,))
        p=q; d.ellipse([p[0]-lw/2,p[1]-lw/2,p[0]+lw/2,p[1]+lw/2],fill=col(a1)+(255,))
    arc(180,sa+gap+6); arc(sa-gap-6,0)
    sx,sy=cx+rx*math.cos(math.radians(sa)),cy-ry*math.sin(math.radians(sa))
    # halo
    hm=Image.new('L',im.size,0); hd=ImageDraw.Draw(hm)
    hr=110*k; hd.ellipse([sx*k-hr,sy*k-hr,sx*k+hr,sy*k+hr],fill=90)
    hm=hm.filter(ImageFilter.GaussianBlur(45*k))
    halo=Image.new('RGBA',im.size,(255,190,60,0)); halo.putalpha(hm)
    im=Image.alpha_composite(halo,im); d=ImageDraw.Draw(im)
    sr=58*k; d.ellipse([sx*k-sr,sy*k-sr,sx*k+sr,sy*k+sr],fill=(255,205,70,255))
    for i in range(8):
        if i in (5,6,7): continue   # sin rayos hacia el arco y el monitor
        ang=math.radians(i*45-0)
        if i==4: continue
        p0=(sx*k+88*k*math.cos(ang),sy*k-88*k*math.sin(ang)); p1=(sx*k+118*k*math.cos(ang),sy*k-118*k*math.sin(ang))
        d.line([p0,p1],fill=(255,205,70,255),width=int(18*k))
        for p in (p0,p1): d.ellipse([p[0]-9*k,p[1]-9*k,p[0]+9*k,p[1]+9*k],fill=(255,205,70,255))
    # monitor
    m=monitor+(255,)
    d.rounded_rectangle([P(262,425),P(762,700)],radius=40*k,outline=m,width=int(26*k))
    bars=[(372,580),(437,560),(500,540),(565,515),(628,495)]
    for i,(x,top) in enumerate(bars):
        a=int(255*(0.35+0.65*i/4))
        d.rounded_rectangle([P(x,top),P(x+36,632)],radius=10*k,fill=monitor+(a,))
    d.polygon([P(475,700),P(549,700),P(565,770),P(459,770)],fill=m)
    d.rounded_rectangle([P(382,768),P(642,798)],radius=15*k,fill=m)
    bbox=im.getbbox(); im=im.crop(bbox)
    global MARK_TOP, MARK_K
    MARK_TOP=bbox[1]/k; MARK_K=k/S      # para alinear con el monitor
    return im.resize((im.width//S,im.height//S),Image.LANCZOS)

FONTS={'brillo':'/home/user/fonts/nunito600.ttf','solar':'/home/user/fonts/nunito900.ttf'}
SCREEN_TOP, SCREEN_BOTTOM = 425-13, 700+13      # borde exterior de la pantalla del monitor (unidades 1024)
def banner(dark, transparent=False, guides=False):
    H=300; bg=(0,0,0,0) if transparent else ((14,16,24,255) if dark else (255,255,255,255))
    text=(245,246,250) if dark else (24,26,34)
    mon=(242,243,247) if dark else (34,38,50)
    target_h=230
    lg=mark(1024,mon)
    f=target_h/lg.height
    lg=lg.resize((int(lg.width*f),target_h),Image.LANCZOS)
    unit=MARK_K*f                                   # px por unidad del diseño de 1024
    ly=(H-lg.height)//2
    top=ly+(SCREEN_TOP-MARK_TOP)*unit; base=ly+(SCREEN_BOTTOM-MARK_TOP)*unit
    cap=base-top
    # tamaño de letra para que la altura de la «B» sea igual a la pantalla del monitor
    probe=ImageFont.truetype(FONTS['solar'],200); l,t,r,b=probe.getbbox('B'); size=int(200*cap/(b-t))
    fB=ImageFont.truetype(FONTS['brillo'],size); fS=ImageFont.truetype(FONTS['solar'],size)
    tmp=ImageDraw.Draw(Image.new('RGB',(10,10)))
    wB=tmp.textlength('Brillo',font=fB); wS=tmp.textlength('Solar',font=fS)
    gapx=int(cap*0.42)
    W=int(60+lg.width+gapx+wB+wS+60)
    im=Image.new('RGBA',(W,H),bg)
    im.alpha_composite(lg,(60,ly))
    d=ImageDraw.Draw(im)
    x=60+lg.width+gapx
    _,tb,_,bb=fB.getbbox('B'); yB=round(base-bb)
    d.text((x,yB),'Brillo',font=fB,fill=text)
    _,ts,_,bs=fS.getbbox('B'); yS=round(base-bs)
    mask=Image.new('L',(int(wS)+10,H),0); ImageDraw.Draw(mask).text((0,yS),'Solar',font=fS,fill=255)
    grad=Image.new('RGBA',mask.size)
    for i in range(mask.width):
        c=lerp((255,190,50),(255,128,30),i/mask.width)
        ImageDraw.Draw(grad).line([(i,0),(i,mask.height)],fill=c+(255,))
    im.paste(grad,(int(x+wB),0),mask)
    if guides:
        for yy in (top,base): d.line([(0,yy),(W,yy)],fill=(255,60,140,255),width=2)
    return im

import os
for fn in os.listdir(OUT):
    if fn.startswith('BrilloSolar-banner'): os.remove(OUT+fn)
for dark,name in ((False,'claro'),(True,'oscuro')):
    banner(dark).save(OUT+f'BrilloSolar-banner-fondo-{name}.png')
    banner(dark,True).save(OUT+f'BrilloSolar-banner-fondo-{name}-transparente.png')
g=banner(False,False,True); g2=banner(True,False,True)
sheet=Image.new('RGBA',(g.width,g.height*2)); sheet.paste(g,(0,0)); sheet.paste(g2,(0,g.height)); sheet.save(OUT+'banner-guias-alineacion.png')
print('ok')
