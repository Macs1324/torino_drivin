"""match.py MIX THEME...: how well the last 5 s of a mix match each theme at its best offset (1 = the same)."""
import sys, wave, numpy as np
def rd(p):
    w=wave.open(p); x=np.frombuffer(w.readframes(w.getnframes()),'<i2').reshape(-1,w.getnchannels()).mean(1); return x[::4]-x.mean(), w.getframerate()
m,r=rd(sys.argv[1]); q=m[-5*r//4:]
print('mix',round(len(m)*4/r,1),'s, rms',round(20*np.log10(q.std()/32768+1e-9),1),'dBFS, peak',abs(m).max()/32768)
for p in sys.argv[2:]:
    t,_=rd(p); n=1<<int(np.ceil(np.log2(len(t)+len(q))))
    c=np.fft.irfft(np.fft.rfft(t,n)*np.conj(np.fft.rfft(q,n)),n)[:len(t)-len(q)]
    e=np.concatenate([[0],np.cumsum(t.astype(float)**2)]); e=np.sqrt(e[len(q):len(q)+len(c)]-e[:len(c)])*np.sqrt((q**2).sum())
    k=np.argmax(abs(c)/(e+1)); print(f'  {p.split("/")[-1]:22} match {abs(c[k])/(e[k]+1):.2f} at {k*4/r:.1f} s')
