import math
from PIL import Image, ImageDraw, ImageFont, ImageFilter
W,H=1280,400
# fondo: gris azulado oscuro con un resplandor cálido detrás del texto
bg=Image.new('RGB',(W,H))
px=bg.load()
for y in range(H):
    for x in range(W):
        t=x/W
        base=(int(30-14*t),int(33-14*t),int(42-16*t))
        px[x,y]=base
glow=Image.new('L',(W,H),0); ImageDraw.Draw(glow).ellipse([W*0.42,H*0.05,W*0.82,H*0.85],fill=120)
glow=glow.filter(ImageFilter.GaussianBlur(110))
warm=Image.new('RGB',(W,H),(70,48,22))
bg=Image.composite(warm,bg,glow).convert('RGBA')
ban=Image.open('/home/user/brillosolar/assets/banner-oscuro.png')
bw=640; ban=ban.resize((bw,int(ban.height*bw/ban.width)),Image.LANCZOS)
bx=(W-bw)//2; by=78
bg.alpha_composite(ban,(bx,by))
f=ImageFont.truetype('/home/user/fonts/nunito500full.ttf',30)
d=ImageDraw.Draw(bg)
txt='Ajusta el brillo de tu monitor según el sol'
tw=d.textlength(txt,font=f)
d.text(((W-tw)/2,292),txt,font=f,fill=(205,208,216))
bg.convert('RGB').save('/home/user/brillosolar/assets/banner-readme.png')
bg.convert('RGB').save('/mnt/project-files/BrilloSolar-diseno/BrilloSolar-banner-readme.png')
print('ok')
