"""walls.py X Z RADIUS: facades near a point, from data/cooked/torino.world (section 8), with their bodies (section 5)."""
import struct,sys,collections
b=open('data/cooked/torino.world','rb').read()
n,size,_=struct.unpack_from('<IQQ',b,12); table=b[size:]
S={}
for i in range(n):
    k,rs,c,at,h=struct.unpack_from('<IIQQQ',table,i*32); S[k]=(rs,c,at)
x,z,r=map(float,sys.argv[1:4]); K=dict(enumerate(['STREET','COURT','PARTY','ARCADE','BACK','GATE']))
rs,c,at=S[8]; rows=[]
for i in range(c):
    ax,az,bx,bz,ya,yb,low,high,sof,vol,other,seed,kind,kit=struct.unpack_from('<9fIIIBB',b,at+i*rs)
    bays=struct.unpack_from('<H',b,at+i*rs+52)[0]
    d=((ax+bx)/2-x)**2+((az+bz)/2-z)**2
    if d<r*r: rows.append((vol,K.get(kind,kind),i,ax,az,bx,bz,ya,low,high,sof,other,kit,bays))
rb=S[5]
for v,g in __import__('itertools').groupby(sorted(rows),key=lambda q:q[0]):
    raw=b[rb[2]+v*rb[0]:rb[2]+v*rb[0]+rb[0]]
    print('VOL',v,'raw',struct.unpack('<%dI'%(rb[0]//4),raw)[:4],'f',[round(q,1) for q in struct.unpack('<%df'%(rb[0]//4),raw)],'h',struct.unpack('<%dH'%(rb[0]//2),raw))
    for q in g:
        L=((q[3]-q[5])**2+(q[4]-q[6])**2)**.5
        print('   %-6s #%d (%.1f,%.1f)-(%.1f,%.1f) L%.1f ya%.1f low%.1f high%.1f sof%.1f other%d kit%d bays%d'%(q[1],q[2],*q[3:7],L,*q[7:11],q[11] if q[11]<2**32-1 else -1,*q[12:]))
