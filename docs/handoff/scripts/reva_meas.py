import sys,numpy as np
from PIL import Image
for f in sys.argv[1:]:
    a=np.asarray(Image.open(f).convert('RGB')).astype(int); l=(a@[.2126,.7152,.0722])/255
    mx=a.max(2);mn=a.min(2); s=np.where(mx>0,(mx-mn)/np.maximum(mx,1),0).mean()
    print(f"{f.split('captures/')[1]:42} mean {l.mean():.2f} p1 {np.percentile(l,1):.2f} p99 {np.percentile(l,99):.2f} sat {s:.2f} clip {100*(mn>=253).mean():.1f}% black {100*(mx<=2).mean():.1f}%")
