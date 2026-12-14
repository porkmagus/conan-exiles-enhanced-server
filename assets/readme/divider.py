"""Draws divider.svg: a thorn bramble with a snout sigil and two crescents.

Run from the repository root: python assets/readme/divider.py
"""
import math,random
random.seed(9); W,H,CY=900,64,32
f=lambda v:('%.1f'%v).rstrip('0').rstrip('.')
poly=lambda p:'M'+'L'.join(f(x)+' '+f(y) for x,y in p)+'Z'
def strand(x0,x1,ph,amp,wm,thorn):   # tapered vine from centre outwards, with hooked thorns
    n=64; c=[]
    for i in range(n+1):
        t=i/n; x=x0+(x1-x0)*t; y=CY+math.sin(t*15+ph)*amp*(1-t*.55)+random.uniform(-.5,.5); c.append((x,y,wm*(1-t)**.8*min(1,t*14+.15)+.35))
    out=[poly([(x,y-w) for x,y,w in c]+[(x,y+w) for x,y,w in c[::-1]])]
    s=1 if x1>x0 else -1
    if thorn:
        for i in range(3,n-3,3):
            x,y,w=c[i]; k=random.choice([-1,1]); L=(11+random.uniform(0,7))*(1-i/n*.6); b=2.4*(1-i/n*.5)
            out.append(f"M{f(x-b)} {f(y)}Q{f(x+s*1)} {f(y+k*L*.6)} {f(x+s*L*.75)} {f(y+k*(L+w))}Q{f(x+s*L*.35)} {f(y+k*L*.5)} {f(x+b)} {f(y)}Z")
    return ''.join(out[:1]),''.join(out[1:])
def cres(x,s): return f'M{x-s*6} {CY-13}A13.5 13.5 0 0 {1 if s>0 else 0} {x-s*6} {CY+13}A18 18 0 0 {0 if s>0 else 1} {x-s*6} {CY-13}Z'
star=[(450+28*math.sin(i*4*math.pi/5),CY-28*math.cos(i*4*math.pi/5)) for i in range(5)]
hatch=''.join(f"M{f(450-12+i*3)} {f(CY+9-abs(i-4)*.8)}l2.6-{f(3.2-abs(i-4)*.35)}" for i in range(9))
a,b=strand(512,896,0,8,3.2,True),strand(388,4,.6,8,3.2,True)
A0,A1=a[0]+b[0],a[1]+b[1]
B0=strand(514,870,2.6,9,2.5,False)[0]+strand(386,52,2.2,9,2.5,False)[0]
svg=f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {H}" width="{W}" height="{H}">
<path fill="#8C2454" d="{B0}"/>
<path fill="#D63C77" d="{A0}"/>
<path fill="#D63C77" d="{A1}"/>
<path fill="none" stroke="#8C2454" stroke-width="1.6" d="{poly(star)}M480 32A30 30 0 1 1 420 32A30 30 0 1 1 480 32Z"/>
<path fill="#D63C77" d="{cres(499,1)}{cres(401,-1)}"/>
<ellipse cx="450" cy="32" rx="18" ry="14" fill="#361020" stroke="#E34C86" stroke-width="2.4"/>
<path stroke="#8C2454" stroke-width="1" d="{hatch}"/>
<g fill="#FF91BE"><ellipse cx="443" cy="31" rx="3.2" ry="5.4" transform="rotate(10 443 31)"/><ellipse cx="457" cy="31" rx="3.2" ry="5.4" transform="rotate(-10 457 31)"/></g>
</svg>
'''
open('assets/readme/divider.svg','w',newline='\n').write(svg)
