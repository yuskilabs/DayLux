import cairocffi as cairo, math, random
S=1024
surf=cairo.ImageSurface(cairo.FORMAT_ARGB32,S,S); c=cairo.Context(surf)
def rrect(x,y,w,h,r):
    c.new_sub_path()
    c.arc(x+w-r,y+r,r,-math.pi/2,0); c.arc(x+w-r,y+h-r,r,0,math.pi/2)
    c.arc(x+r,y+h-r,r,math.pi/2,math.pi); c.arc(x+r,y+r,r,math.pi,1.5*math.pi); c.close_path()
def hx(h,a=1):
    h=h.lstrip('#'); return tuple(int(h[i:i+2],16)/255 for i in (0,2,4))+(a,)

# sombra y fondo
for i in range(24,0,-1):
    rrect(100,100+12,824,824,185+i); c.set_source_rgba(0,0,0,0.012); c.fill()
rrect(100,100,824,824,185)
g=cairo.LinearGradient(0,100,0,924)
for o,col in [(0,'#10163D'),(0.5,'#3B2A7A'),(0.8,'#C2506E'),(1,'#FF9A4D')]: g.add_color_stop_rgba(o,*hx(col))
c.set_source(g); c.fill_preserve(); c.save(); c.clip()
random.seed(7)
for _ in range(22):
    x=random.uniform(140,890); y=random.uniform(130,330); r=random.uniform(2,4)
    c.arc(x,y,r,0,2*math.pi); c.set_source_rgba(1,1,1,random.uniform(0.3,0.7)); c.fill()
hl=cairo.LinearGradient(0,100,0,520); hl.add_color_stop_rgba(0,1,1,1,0.10); hl.add_color_stop_rgba(1,1,1,1,0)
c.rectangle(100,100,824,420); c.set_source(hl); c.fill()
c.restore()

# monitor
MX,MY,MW,MH=262,430,500,330
for i in range(18,0,-1):
    rrect(MX-i/2,MY-i/2+14,MW+i,MH+i,40+i/2); c.set_source_rgba(0,0,0,0.02); c.fill()
c.move_to(472,MY+MH-6); c.line_to(552,MY+MH-6); c.line_to(570,840); c.line_to(454,840); c.close_path()
pg=cairo.LinearGradient(0,MY+MH,0,840); pg.add_color_stop_rgba(0,*hx('#B4B6C2')); pg.add_color_stop_rgba(1,*hx('#E6E7EE'))
c.set_source(pg); c.fill()
rrect(392,834,240,24,12); c.set_source_rgba(*hx('#F1F2F6')); c.fill()
rrect(MX,MY,MW,MH,40)
fg=cairo.LinearGradient(0,MY,0,MY+MH); fg.add_color_stop_rgba(0,*hx('#FFFFFF')); fg.add_color_stop_rgba(1,*hx('#DADBE4'))
c.set_source(fg); c.fill()
X,Y,W,H=MX+22,MY+22,MW-44,MH-44
rrect(X,Y,W,H,20)
sg=cairo.LinearGradient(0,Y,0,Y+H)
for o,col in [(0,'#2A3683'),(0.6,'#8150A6'),(1,'#FFA25A')]: sg.add_color_stop_rgba(o,*hx(col))
c.set_source(sg); c.fill_preserve(); c.save(); c.clip()
c.move_to(X,Y+H); c.curve_to(X+110,Y+H-60,X+200,Y+H-35,X+260,Y+H-28)
c.curve_to(X+330,Y+H-20,X+400,Y+H-70,X+W,Y+H-45); c.line_to(X+W,Y+H); c.close_path()
c.set_source_rgba(*hx('#3A1F5C',0.9)); c.fill()
# barras de brillo en pantalla
for k in range(8):
    bx=X+70+k*36; bh=20+k*14
    rrect(bx,Y+H-80-bh,22,bh,6); c.set_source_rgba(1,1,1,0.18+0.08*k); c.fill()
c.restore()

# curva solar: arco grande que sale de la pantalla
cx,cy,rx,ry=512,690,345,445
def arcpath():
    c.save(); c.translate(cx,cy); c.scale(rx,ry); c.arc(0,0,1,math.pi,2*math.pi); c.restore()
ag=cairo.LinearGradient(cx-rx,0,cx+rx,0)
ag.add_color_stop_rgba(0,*hx('#7C83FF')); ag.add_color_stop_rgba(0.45,*hx('#FFB547')); ag.add_color_stop_rgba(0.72,*hx('#FFE27A')); ag.add_color_stop_rgba(1,*hx('#FF7A45'))
c.set_line_cap(cairo.LINE_CAP_ROUND)
for w,a in [(70,0.06),(50,0.10),(36,0.16)]:
    arcpath(); c.set_line_width(w); c.set_source_rgba(1,0.8,0.4,a); c.stroke()
arcpath(); c.set_line_width(24); c.set_source(ag); c.stroke()
# marcas de horizonte en los extremos
for ex in (cx-rx,cx+rx):
    c.arc(ex,cy,16,0,2*math.pi); c.set_source_rgba(1,1,1,0.95); c.fill()
# sol sobre el arco
ang=math.radians(58)
sx=cx+rx*math.cos(ang); sy=cy-ry*math.sin(ang)
rg=cairo.RadialGradient(sx,sy,20,sx,sy,190)
rg.add_color_stop_rgba(0,1,0.9,0.5,0.85); rg.add_color_stop_rgba(1,1,0.7,0.3,0)
c.arc(sx,sy,190,0,2*math.pi); c.set_source(rg); c.fill()
c.set_line_width(13)
for k in range(12):
    a=k*math.pi/6
    c.move_to(sx+math.cos(a)*86,sy+math.sin(a)*86); c.line_to(sx+math.cos(a)*112,sy+math.sin(a)*112)
c.set_source_rgba(*hx('#FFE38C')); c.stroke()
sun=cairo.RadialGradient(sx-18,sy-18,6,sx,sy,66)
sun.add_color_stop_rgba(0,*hx('#FFF8D2')); sun.add_color_stop_rgba(1,*hx('#FFBE2E'))
c.arc(sx,sy,64,0,2*math.pi); c.set_source(sun); c.fill()
surf.write_to_png('/home/claude/icon/icon2.png')
