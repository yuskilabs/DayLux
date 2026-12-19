# Icono de BrilloSolar (minimalista). Genera assets/icon.png (1024 px).
import cairocffi as cairo, math, os
S=1024
surf=cairo.ImageSurface(cairo.FORMAT_ARGB32,S,S); c=cairo.Context(surf)
def rrect(x,y,w,h,r):
    c.new_sub_path()
    c.arc(x+w-r,y+r,r,-math.pi/2,0); c.arc(x+w-r,y+h-r,r,0,math.pi/2)
    c.arc(x+r,y+h-r,r,math.pi/2,math.pi); c.arc(x+r,y+r,r,math.pi,1.5*math.pi); c.close_path()
def hx(h,a=1):
    h=h.lstrip('#'); return tuple(int(h[i:i+2],16)/255 for i in (0,2,4))+(a,)
AMBAR=hx('#F6B44A'); BLANCO=hx('#F2F3F5')

# sombra suave y fondo grafito
for i in range(20,0,-1):
    rrect(100,100+10,824,824,185+i); c.set_source_rgba(0,0,0,0.012); c.fill()
rrect(100,100,824,824,185)
g=cairo.LinearGradient(0,100,0,924); g.add_color_stop_rgba(0,*hx('#2B2F3A')); g.add_color_stop_rgba(1,*hx('#16181E'))
c.set_source(g); c.fill()

# monitor centrado
MX,MY,MW,MH=242,290,540,380
rrect(MX,MY,MW,MH,44); c.set_source_rgba(*hx('#1A1D24')); c.fill()

# arco solar: atraviesa el monitor de lado a lado
cx,cy,rx,ry=512,600,390,250
c.save(); c.translate(cx,cy); c.scale(rx,ry); c.arc(0,0,1,math.pi,2*math.pi); c.restore()
c.set_line_width(20); c.set_line_cap(cairo.LINE_CAP_ROUND); c.set_source_rgba(*AMBAR); c.stroke()

# horizonte dentro de la pantalla
c.move_to(MX+40,cy); c.line_to(MX+MW-40,cy); c.set_line_width(6); c.set_source_rgba(1,1,1,0.18); c.stroke()

# sol dentro de la pantalla, sobre el arco
a=math.radians(70); sx=cx+rx*math.cos(a); sy=cy-ry*math.sin(a)
halo=cairo.RadialGradient(sx,sy,40,sx,sy,120); halo.add_color_stop_rgba(0,*hx('#F6B44A',0.28)); halo.add_color_stop_rgba(1,*hx('#F6B44A',0))
c.save(); rrect(MX,MY,MW,MH,44); c.clip()
c.arc(sx,sy,120,0,2*math.pi); c.set_source(halo); c.fill(); c.restore()
c.arc(sx,sy,54,0,2*math.pi); c.set_source_rgba(*AMBAR); c.fill()

# marco del monitor por encima (el arco pasa "a través")
rrect(MX,MY,MW,MH,44); c.set_line_width(26); c.set_source_rgba(*BLANCO); c.stroke()
# pie y base
c.move_to(512,MY+MH+13); c.line_to(512,768); c.set_line_width(26); c.set_line_cap(cairo.LINE_CAP_BUTT); c.stroke()
c.move_to(412,774); c.line_to(612,774); c.set_line_width(26); c.set_line_cap(cairo.LINE_CAP_ROUND); c.stroke()

surf.write_to_png(os.path.join(os.path.dirname(os.path.abspath(__file__)),'icon.png'))
