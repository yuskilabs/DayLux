import math
from PIL import Image, ImageDraw, ImageFont, ImageFilter
OUT='/mnt/project-files/BrilloSolar-diseno/'
S=4  # supersampling

def lerp(a,b,t): return tuple(int(a[i]+(b[i]-a[i])*t) for i in range(len(a)))

# ---------- Icono de barra (misma geometría que en Swift: 22x18 pt) ----------
def bar_icon(scale, color, filled=True):
    W,H=22,18; k=scale*S
    im=Image.new('RGBA',(W*k,H*k),(0,0,0,0)); d=ImageDraw.Draw(im)
    cx,cy,r=11,2.2,8.6
    def P(x,y): return (x*k,(H-y)*k)
    lw=1.5*k; sa=60; gap=56
    box=[P(cx-r,cy+r),P(cx+r,cy-r)]
    for a0,a1 in ((180,sa+gap/2),(sa-gap/2,0)):
        d.arc(box,360-a0,360-a1,fill=color,width=int(lw))
        for a in (a0,a1):
            p=P(cx+(r-0.75)*math.cos(math.radians(a)),cy+(r-0.75)*math.sin(math.radians(a)))
            d.ellipse([p[0]-lw/2,p[1]-lw/2,p[0]+lw/2,p[1]+lw/2],fill=color)
    sx,sy=cx+(r-0.75)*math.cos(math.radians(sa)),cy+(r-0.75)*math.sin(math.radians(sa))
    sr=2.3
    a_,b_=P(sx-sr,sy+sr),P(sx+sr,sy-sr)
    if filled: d.ellipse([a_,b_],fill=color)
    else: d.ellipse([a_,b_],outline=color,width=int(1.2*k))
    for i in range(5):
        ang=math.radians(sa-72+36*i)
        p0=P(sx+3.7*math.cos(ang),sy+3.7*math.sin(ang)); p1=P(sx+5.1*math.cos(ang),sy+5.1*math.sin(ang))
        d.line([p0,p1],fill=color,width=int(1.15*k))
        for p in (p0,p1): d.ellipse([p[0]-0.57*k,p[1]-0.57*k,p[0]+0.57*k,p[1]+0.57*k],fill=color)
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
    return im.resize((im.width//S,im.height//S),Image.LANCZOS)

def banner(dark, transparent=False):
    H=300; bg=(0,0,0,0) if transparent else ((14,16,24,255) if dark else (255,255,255,255))
    text=(245,246,250) if dark else (24,26,34)
    mon=(242,243,247) if dark else (34,38,50)
    lg=mark(330,mon); lg=lg.resize((int(lg.width*230/lg.height),230),Image.LANCZOS)
    fB=ImageFont.truetype('/usr/share/fonts/opentype/inter/InterDisplay-Bold.otf',150)
    fS=ImageFont.truetype('/usr/share/fonts/opentype/inter/InterDisplay-Medium.otf',150)
    tmp=ImageDraw.Draw(Image.new('RGB',(10,10)))
    wB=tmp.textlength('Brillo',font=fB); wS=tmp.textlength('Solar',font=fS)
    W=int(60+lg.width+50+wB+wS+70)
    im=Image.new('RGBA',(W,H),bg)
    im.alpha_composite(lg,(60,(H-lg.height)//2))
    d=ImageDraw.Draw(im)
    x=60+lg.width+50
    asc,desc=fB.getmetrics(); y=(H-(asc+desc))//2-6
    d.text((x,y),'Brillo',font=fB,fill=text)
    # «Solar» con degradado ámbar-naranja
    mask=Image.new('L',(int(wS)+10,asc+desc+10),0); ImageDraw.Draw(mask).text((0,0),'Solar',font=fS,fill=255)
    grad=Image.new('RGBA',mask.size)
    for i in range(mask.width):
        c=lerp((255,190,50),(255,128,30),i/mask.width)
        ImageDraw.Draw(grad).line([(i,0),(i,mask.height)],fill=c+(255,))
    im.paste(grad,(int(x+wB),y),mask)
    return im

for dark,name in ((False,'claro'),(True,'oscuro')):
    b=banner(dark); b.save(OUT+f'BrilloSolar-banner-fondo-{name}.png')
    # versión transparente
    t=banner(dark); px=t.load()
    bgc=(14,16,24,255) if dark else (255,255,255,255)
# transparentes: regenerar sin fondo
def banner_transp(dark):
    b=banner(dark); data=b.getdata(); bgc=(14,16,24) if dark else (255,255,255)
    return b
mark(512,(242,243,247)).save(OUT+'BrilloSolar-logo-oscuro.png')
mark(512,(34,38,50)).save(OUT+'BrilloSolar-logo-claro.png')
print('ok')

for dark,name in ((False,'claro'),(True,'oscuro')):
    banner(dark,True).save(OUT+f'BrilloSolar-banner-fondo-{name}-transparente.png')
