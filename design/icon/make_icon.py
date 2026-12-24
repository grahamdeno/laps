RUNPTS=[]
import numpy as np, cv2, math, cairocffi as cairo
S=1024; rng=np.random.default_rng(5)
def blur(a,s): k=int(s*3)|1; return cv2.GaussianBlur(a,(k,k),s)
def hx(h): h=h.lstrip('#'); return np.array([int(h[i:i+2],16)/255 for i in (0,2,4)])
def layer(draw):
    surf=cairo.ImageSurface(cairo.FORMAT_A8,S,S); c=cairo.Context(surf)
    c.set_line_cap(cairo.LINE_CAP_ROUND); c.set_line_join(cairo.LINE_JOIN_ROUND); draw(c)
    return np.frombuffer(surf.get_data(),np.uint8).reshape(S,surf.get_stride())[:, :S].astype(np.float32)/255
TOP=None;BOT=None
def bg():
    y=np.linspace(0,1,S)[:,None]; x=np.linspace(0,1,S)[None,:]
    top,bot=TOP,BOT
    b=top*(1-y)[...,None]+bot*y[...,None]; b=np.broadcast_to(b,(S,S,3)).copy()
    n=cv2.blur(rng.random((S,S)).astype(np.float32),(1,90)); b*=(1+0.04*(n-n.mean())*3)[...,None]
    d=np.sqrt((x-0.3)**2+(y-0.15)**2); b*=np.clip(1.3-0.75*d,0.7,1.3)[...,None]
    return b
VIO,VIO2,CY,WH=hx('#8B5CF6'),hx('#C4B5FD'),hx('#5EEAD4'),hx('#FFFFFF')
def paint(b,m,col,a=1.0): return b*(1-m[...,None]*a)+col[None,None,:]*m[...,None]*a
def glow(b,m,col,s=30,k=0.8): return b
def _oldglow(b,m,col,s=30,k=0.8): return b+col[None,None,:]*(blur(m,s)*k+blur(m,s/3)*k*0.6)[...,None]
STOPS=None
def foil(b,m):
    # Brushed metal: dark, mid, bright and near-white bands across the diagonal, plus a fine brushed grain.
    y=np.linspace(0,1,S)[:,None]; x=np.linspace(0,1,S)[None,:]
    t=(0.62*y+0.38*x)
    stops=STOPS
    xs=np.array([p for p,_ in stops]); cs=np.array([hx(c) for _,c in stops])
    col=np.stack([np.interp(t,xs,cs[:,k]) for k in range(3)],-1)
    grain=cv2.blur(rng.random((S,S)).astype(np.float32),(41,1))
    col=col*(1+0.06*(grain-grain.mean())*4)[...,None]
    # thin dark edge so the metal reads as raised foil
    edge=np.clip(m-cv2.erode(m,np.ones((7,7),np.uint8)),0,1)
    col=col*(1-0.35*edge[...,None])
    return b*(1-m[...,None])+np.clip(col,0,1)*m[...,None]
def save(b,n): cv2.imwrite(n,cv2.cvtColor(np.clip(b*255,0,255).astype(np.uint8),cv2.COLOR_RGB2BGR))
def wave(c,cx,cy,w,amp,cycles,lw):
    c.set_line_width(lw); x0=cx-w/2
    for i in range(0,int(w)+1,2):
        k=i/w; a=amp*math.sin(k*math.pi) # swell in the middle
        yy=cy-a*math.sin(k*math.pi*2*cycles)
        (c.move_to if i==0 else c.line_to)(x0+i,yy)
    c.stroke()

def make_b(top,bot,trackc,lanec,runc,dotc,wavec,name,mono=False,runw=40,dotr=34,ww=300,wa=90,wl=30,lanew=6,start=None):
    global TOP,BOT
    TOP,BOT=hx(top),hx(bot)
    # B: running track, glowing runner lap with a speech line
    b=bg()
    def stadium(c,inset,lw):
        x0,y0,x1,y1=150+inset,300+inset,874-inset,780-inset; rr=(y1-y0)/2
        c.set_line_width(lw); c.new_sub_path()
        c.arc(x0+rr,y0+rr,rr,math.pi/2,1.5*math.pi); c.arc(x1-rr,y0+rr,rr,-math.pi/2,math.pi/2); c.close_path(); c.stroke()
    track=layer(lambda c:stadium(c,0,120))
    lanes=layer(lambda c:(stadium(c,-30,lanew),stadium(c,30,lanew)))
    def runner(c):
        x0,y0,x1,y1=150,300,874,780; rr=(y1-y0)/2; lc=(x0+rr,540); rc=(x1-rr,540)
        if start is None:
            c.set_line_width(runw)
            c.move_to(x0+rr,y1); c.line_to(x1-rr,y1); c.arc_negative(x1-rr,y0+rr,rr,math.pi/2,0); c.stroke(); return
        pts=[]
        a=start
        while a>math.pi/2:   # down the left bend toward the bottom straight
            pts.append((lc[0]+rr*math.cos(a),lc[1]+rr*math.sin(a))); a-=0.01
        x=lc[0]
        while x<rc[0]:
            pts.append((x,y1)); x+=2.5
        a=math.pi/2
        while a>0:
            pts.append((rc[0]+rr*math.cos(a),rc[1]+rr*math.sin(a))); a-=0.01
        pts.append((x1,540))
        seg=[0.0]
        for i in range(1,len(pts)): seg.append(seg[-1]+math.dist(pts[i-1],pts[i]))
        RUNPTS.clear(); RUNPTS.extend(zip(pts,[q/seg[-1] for q in seg]))
        c.set_line_width(runw); c.move_to(*pts[0])
        for p in pts[1:]: c.line_to(*p)
        c.stroke()
    run=layer(runner)
    if start is not None:
        # fade field: each pixel takes the trail position of the nearest centreline point
        par=np.zeros((S,S),np.float32); hit=np.zeros((S,S),np.uint8)
        for (x,y),t in RUNPTS:
            cv2.circle(par,(int(x),int(y)),int(runw*0.7),float(t),-1)
        par=blur(par,6)
        fade=np.clip(par/0.6,0,1)**1.7
        run=run*fade
    dot=layer(lambda c:(c.arc(874,540,dotr,0,2*math.pi),c.fill()))
    wv=layer(lambda c:wave(c,512,540,ww,wa,2.5,wl))
    b=paint(b,track,hx(trackc)); b=paint(b,lanes,hx(lanec),0.9)
    b=foil(b,run) if not mono else paint(b,run,hx(runc))
    b=foil(b,dot) if not mono else paint(b,dot,hx(dotc))
    b=foil(b,wv) if not mono else paint(b,wv,hx(wavec))
    save(b,name)
    


PLAT=[(0.00,'#FFFFFF'),(0.14,'#E4E6EA'),(0.30,'#8E9298'),(0.44,'#D9DCE1'),(0.52,'#FFFFFF'),(0.60,'#C2C6CC'),(0.76,'#7C8086'),(0.90,'#CDD0D5'),(1.00,'#F2F3F5')]
STOPS=PLAT

# The shipped icon: enhancement 2 with the longest fading trail and a larger dot.
if __name__ == "__main__":
    args = dict(runw=62, dotr=54, ww=400, wa=125, wl=44, lanew=10, start=math.pi * 1.5)
    make_b('#7E1D5E', '#4C0135', '#5E0A44', '#9A3A7C', '#E4E6EA', '#E4E6EA', '#E4E6EA', 'AppIcon.png', **args)
    make_b('#62124A', '#360025', '#4A0535', '#741F5C', '#E4E6EA', '#E4E6EA', '#E4E6EA', 'AppIconDark.png', **args)
    make_b('#111111', '#000000', '#2A2A2A', '#3A3A3A', '#FFFFFF', '#FFFFFF', '#FFFFFF', 'AppIconTinted.png', mono=True, **args)
