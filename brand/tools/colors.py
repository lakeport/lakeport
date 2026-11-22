import math, json
def oklch_to_srgb(L,C,h):
    a=C*math.cos(math.radians(h)); b=C*math.sin(math.radians(h))
    l_=L+0.3963377774*a+0.2158037573*b; m_=L-0.1055613458*a-0.0638541728*b; s_=L-0.0894841775*a-1.2914855480*b
    l,m,s=l_**3,m_**3,s_**3
    r=4.0767416621*l-3.3077115913*m+0.2309699292*s
    g=-1.2684380046*l+2.6097574011*m-0.3413193965*s
    bb=-0.0041960863*l-0.7034186147*m+1.7076147010*s
    return [r,g,bb]
def ing(rgb): return all(-1e-4<=c<=1+1e-4 for c in rgb)
def enc(c):
    c=min(1,max(0,c)); return 12.92*c if c<=0.0031308 else 1.055*c**(1/2.4)-0.055
def hexc(L,C,h):
    # reduce chroma until in gamut
    while C>0 and not ing(oklch_to_srgb(L,C,h)): C-=0.002
    r,g,b=[round(enc(x)*255) for x in oklch_to_srgb(L,C,h)]
    return '#%02X%02X%02X'%(r,g,b)
def lum(hx):
    r,g,b=[int(hx[i:i+2],16)/255 for i in (1,3,5)]
    f=lambda c: c/12.92 if c<=0.04045 else ((c+0.055)/1.055)**2.4
    return 0.2126*f(r)+0.7152*f(g)+0.0722*f(b)
def contrast(a,b):
    la,lb=sorted([lum(a),lum(b)],reverse=True); return (la+0.05)/(lb+0.05)
STEPS=[50,100,200,300,400,500,600,700,800,900,950]
LS=[.975,.945,.89,.80,.70,.60,.50,.41,.32,.245,.19]
def ramp(hfun,cfun):
    return {s:hexc(L,cfun(i,L),hfun(i)) for i,(s,L) in enumerate(zip(STEPS,LS))}
R={}
# shore -> depth neutral: hue drifts sand(85) -> deep water(205), chroma low
R['stone']=ramp(lambda i:85+(205-85)*(i/10)**0.8, lambda i,L:0.0055*(1-i/10)**2+0.034*(i/10)**3)
R['lake']=ramp(lambda i:188-4*(i/10), lambda i,L:min(0.135,0.04+0.10*math.sin(math.pi*min(1,(1-L)/0.75))))
R['beacon']=ramp(lambda i:78-14*(i/10), lambda i,L:0.03+0.15*math.sin(math.pi*min(1,(1-L)/0.85)))
R['proved']=ramp(lambda i:155, lambda i,L:0.03+0.14*math.sin(math.pi*min(1,(1-L)/0.85)))
R['trusted']=ramp(lambda i:255, lambda i,L:0.02+0.13*math.sin(math.pi*min(1,(1-L)/0.85)))
R['unknown']=ramp(lambda i:295, lambda i,L:0.02+0.15*math.sin(math.pi*min(1,(1-L)/0.85)))
R['failed']=ramp(lambda i:25, lambda i,L:0.025+0.18*math.sin(math.pi*min(1,(1-L)/0.85)))
if __name__=='__main__':
    for k,v in R.items(): print(k.ljust(8),' '.join(f'{s}:{c}' for s,c in v.items()))
    paper=R['stone'][50]; abyss=R['stone'][950]
    for k in R:
        print(k.ljust(8),'600 on paper %.2f'%contrast(R[k][600],paper),'700 on paper %.2f'%contrast(R[k][700],paper),' 300 on abyss %.2f'%contrast(R[k][300],abyss),' 400 on abyss %.2f'%contrast(R[k][400],abyss))
    json.dump(R,open('ramps.json','w'),indent=1)
