"""Draws hero.webp: an engraved night scene with scripts/hamcult.png, unmodified, on top.

Run from the repository root: uv run --with pillow --with numpy python assets/readme/hero.py
"""
import numpy as np, random, math
from PIL import Image, ImageDraw, ImageFilter
S=2; W,H=1600,600; w,h=W*S,H*S
rng=np.random.default_rng(666); random.seed(13)
Y,X=np.mgrid[0:h,0:w].astype(np.float32)/S
def fbm(cell,oct=5,ax=1):
    a=np.zeros((h,w),np.float32); amp=1;tot=0
    for o in range(oct):
        c=max(cell/2**o,2); g=rng.random((int(H/c)+3,int(W/c/ax)+3)).astype(np.float32)
        a+=amp*np.asarray(Image.fromarray(g).resize((w,h),Image.BICUBIC)); tot+=amp; amp*=.55
    a/=tot; return (a-a.min())/(a.max()-a.min())
def ss(a,b,x): t=np.clip((x-a)/(b-a),0,1); return t*t*(3-2*t)
def screen(phase,lum,soft=.09):   # engraved line: thickness follows light
    t=np.abs((phase%1)-.5)*2; return np.clip((lum-t)/soft+.5,0,1)*(lum>.03)
n1=fbm(220); n2=fbm(60); n3=fbm(14,3)
# --- moon and rays
mx,my,R=352,262,238
dx,dy=X-mx,Y-my; d=np.hypot(dx,dy); th=np.arctan2(dy,dx)
z=np.sqrt(np.clip(1-(d/R)**2,0,1)); ml=np.clip(.30+.75*(.75*z-.45*dx/R-.35*dy/R),0,1)
for i in range(16):
    a=random.random()*6.28; r=math.sqrt(random.random())*R*.9; cx,cy,cr=mx+r*math.cos(a),my+r*math.sin(a),random.uniform(6,20)
    q=np.hypot(X-cx,(Y-cy)*1.1)/cr; ml-=.20*(q<1)*(1-q*.4); ml+=.22*np.exp(-((q-1.08)/.12)**2)
ml=np.clip(ml*(.62+.5*n2),.30,.86)
moon=screen((dy+26*z*np.sign(1)+3*n2*4)/5.2,ml)*(d<R)
moon=np.maximum(moon,np.clip(1-np.abs(d-R)/1.6,0,1))
ring=np.clip(1-np.abs(d-R-13)/.8,0,1)*.8
ray=.5+.5*np.cos(th*36); lr=np.clip(np.exp(-(d-R)/430)*(.50+.42*ray)*(.35+1.1*n1)-.10,0,.8)
sky=screen(th*460/(2*np.pi)+.25*n2,lr)*(d>R+20)
# second, finer screen where rays spread wide
sky2=screen(th*920/(2*np.pi)+.25*n2,lr*.8)*(d>R+20)
sky=np.where(d<640,sky,np.maximum(sky2*.9,0))
ink=np.maximum(np.maximum(moon,ring),sky)
mist=np.exp(-((X-1495)/170)**2-((Y-330)/120)**2); ms=screen((Y+9*n1)/5.2,.62*mist*(.6+.7*n2)); ink=np.maximum(ink,ms)
col=np.maximum(np.exp(-np.clip(d-R,0,None)/420),.62*mist)          # 1 = hot, 0 = burgundy
ink*= .30+.70*col
# stars
for _ in range(95):
    x,y=random.uniform(620,1560),random.uniform(25,300); r=random.choice([1,1,1.4,2])
    ink=np.maximum(ink,np.clip(1.6-np.hypot(X-x,Y-y)/r,0,1)*random.uniform(.5,1)) if r<2 else np.maximum(ink,np.clip(1-(np.sqrt(np.abs(X-x))+np.sqrt(np.abs(Y-y)))/3.0,0,1))
# --- ridges with a ruined keep
def ridge(base,rough,seed):
    r=np.random.default_rng(seed); pts=np.array([0,0.]); s=rough
    for _ in range(9):
        m=(pts[:-1]+pts[1:])/2+r.normal(0,s,len(pts)-1); q=np.empty(len(pts)+len(m)); q[::2]=pts; q[1::2]=m; pts=q; s*=.56
    return base-np.interp(np.arange(w)/S,np.linspace(0,W,len(pts)),pts-pts.mean())
xs=np.arange(w)/S
def box(r,x0,x1,top,cren=0):
    m=(xs>=x0)&(xs<=x1); t=top+(((xs-x0)//7%2)*6 if cren else 0); r[m]=np.minimum(r,t if np.ndim(t) else np.full(w,t))[m]
def spire(r,xc,hw,top,base): m=np.abs(xs-xc)<=hw; r[m]=np.minimum(r,top+(base-top)*np.abs(xs-xc)/hw)[m]
layers=[]
a=ridge(432,70,5); layers.append((a,.30,.35))
b=ridge(470,52,21)
box(b,1452,1566,356,1); box(b,1462,1492,262,1); spire(b,1477,21,176,266); box(b,1512,1534,300,1); spire(b,1523,16,236,304); box(b,1546,1572,326,1); spire(b,1559,18,270,330); box(b,1436,1456,396,1)
layers.append((b,.5,.8)); c=ridge(520,34,44); layers.append((c,.42,.75))
for k,(r,amp,bright) in enumerate(layers):
    below=Y-r[None,:]; m=below>0
    g=np.gradient(np.convolve(np.pad(r,30,'edge'),np.ones(61)/61,'valid'))*S; lit=np.clip(.5+g*(-1.1)*-1,.12,1)[None,:]
    L=np.clip(lit*amp*np.exp(-below/(70+20*k))*(.5+n2),0,.8)
    hat=screen((X*.55+Y*1.0+10*n1)/5.0,L)*bright
    edge=np.clip(1-np.abs(below-1)/1.3,0,1)*bright
    fade=.35+.65*np.exp(-np.abs(X-mx)/900)
    ink=np.where(m,np.maximum(hat,edge)*fade,ink); col=np.where(m,.28+.3*np.exp(-np.abs(X-mx)/700),col)
win=np.zeros((h,w),np.float32)
for x,y in [(1477,290),(1477,314),(1523,326),(1559,350),(1500,384),(1538,392)]:
    win=np.maximum(win,((np.abs(X-x)<2.3)&(np.abs(Y-y)<5.5)).astype(np.float32))
# --- dead trees: black silhouettes with a thin moonlit rim
rim=Image.new('L',(w,h)); blk=Image.new('L',(w,h)); dr,db=ImageDraw.Draw(rim),ImageDraw.Draw(blk)
def seg(x,y,x2,y2,a,b,ox):
    n=math.hypot(x2-x,y2-y) or 1; nx,ny=-(y2-y)/n,(x2-x)/n
    P=lambda o:[((x+nx*a/2+o)*S,(y+ny*a/2)*S),((x2+nx*b/2+o)*S,(y2+ny*b/2)*S),((x2-nx*b/2+o)*S,(y2-ny*b/2)*S),((x-nx*a/2+o)*S,(y-ny*a/2)*S)]
    dr.polygon(P(ox),fill=255); db.polygon(P(0),fill=255)
    if b>1.5: db.ellipse([(x2-b/2)*S,(y2-b/2)*S,(x2+b/2)*S,(y2+b/2)*S],fill=255)
def tree(x,y,a,t,l,dep,ox,curl):
    if dep==0 or t<.5: return
    for _ in range(5):
        a+=random.uniform(-.24,.24)+curl*.05; s=l/5; x2,y2=x+math.cos(a)*s,y+math.sin(a)*s
        seg(x,y,x2,y2,t,t*.92,ox); x,y=x2,y2; t*=.92
        if random.random()<.42 and t>1: seg(x,y,x+math.cos(a+1.3*random.choice([-1,1]))*t*2.2,y+math.sin(a+1.3)*t*1.5,t*.5,.3,ox)
    for q in random.sample([-.75,-.35,.1,.45,.85],3 if dep>3 else 2): tree(x,y,a+q+random.uniform(-.2,.2),t*.70,l*random.uniform(.66,.84),dep-1,ox,random.choice([-1,1]))
tree(58,620,-1.50,30,150,8,2.0,.5); tree(1588,620,-1.75,17,66,7,-1.4,-.6); tree(135,610,-1.2,11,62,6,1.4,.4)
rim=np.asarray(rim)/255.; blk=np.asarray(blk)/255.
ink=np.where(rim>.5,.75,ink); col=np.where(rim>.5,.55,col); ink=ink*(1-blk)
# --- colour
C=lambda s:np.array([int(s[i:i+2],16) for i in(1,3,5)],np.float32)
bg=C('#100A10')*(1-.5*col[...,None]*.9)+C('#361020')*(.45*col[...,None]*(.6+.7*n1[...,None]))
hot=C('#8C2454')*(1-col[...,None])+C('#E34C86')*col[...,None]; hi=ss(.75,1,col)*ss(.55,.9,ml)*(d<R); hot=hot*(1-.55*hi[...,None])+C('#FF91BE')*.55*hi[...,None]
wear=np.clip(.62+.75*n3,0,1)                 # worn ink
img=bg+(hot-bg)*(ink*wear)[...,None]; img=img*(1-win[...,None])+C('#FF91BE')*win[...,None]
glow=np.asarray(Image.fromarray((ink*col*255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(26)))/255.
img+=C('#E34C86')*(glow*.16)[...,None]; img+=rng.normal(0,3.2,(h,w,1))
# --- ragged ink edge, drips and spatter
e=np.minimum(np.minimum(X,W-X),Y)/30; bot=H-70-Y
drip=np.zeros(w)
x=20
while x<W-20:
    L=random.choice([6,9,14,20,34,50])*random.uniform(.7,1.1); hw=random.uniform(4,9)+L*.05; q=np.abs(xs-x)/hw
    drip=np.maximum(drip,L*np.where(q<1,np.sqrt(np.clip(1-q**2,0,1))**.7,0)+10*np.exp(-(q/2.2)**2)); x+=random.uniform(15,58)
e=np.minimum(e,(bot+drip[None,:]+6*n2)/9)
A=ss(.62,.72,e+ (n2-.5)*.75+(n3-.5)*.45*(Y<H-90))
for _ in range(60):
    x,y=random.choice([(random.uniform(8,26),random.uniform(60,520)),(random.uniform(W-26,W-8),random.uniform(60,520)),(random.uniform(40,W-40),random.uniform(6,18))]); r=random.uniform(.8,3.2)
    A=np.maximum(A,np.clip((r-np.hypot(X-x,Y-y))*2,0,1))
sc=Image.fromarray(np.dstack([np.clip(img,0,255),A*255]).astype(np.uint8),'RGBA').resize((W,H),Image.LANCZOS)
# --- the owner's mark, unmodified, above it
logo=Image.open('scripts/hamcult.png').convert('RGBA'); LW=1250; LH=round(LW*275/823); logo=logo.resize((LW,LH),Image.LANCZOS)
lx,ly=(W-LW)//2+6,78
def halo(c,rad,k,grow=0):
    m=Image.new('L',(W,H)); m.paste(logo.getchannel('A'),(lx,ly))
    if grow: m=m.filter(ImageFilter.MaxFilter(grow))
    m=m.filter(ImageFilter.GaussianBlur(rad)); g=Image.new('RGBA',(W,H),c+(0,)); g.putalpha(Image.fromarray(np.minimum(np.asarray(m)*k,np.asarray(sc.getchannel('A'))).astype(np.uint8))); return g
sc=Image.alpha_composite(sc,halo((12,5,10),16,.92,17)); t=Image.new('RGBA',(W,H)); t.paste(logo,(lx,ly)); sc=Image.alpha_composite(sc,t)
sc.save('assets/readme/hero.webp',quality=86,method=6,alpha_quality=90)
