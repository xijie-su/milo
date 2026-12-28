import sys,numpy as np,cv2
from preview import Head
w=sys.argv[1]; h=Head(w); S=640; b=(400,330,520)
z=[h.render(e,size=S,box=b,only=o,clay=c,**k) for e,o,c,k in [({},[1],False,{}),({"A":1},[1],False,{}),({},[1],True,dict(yaw=20)),({"blink":1},[1],True,{}),({},[0],False,{}),({"surprise":1},[1],True,{}),({},None,True,{}),({},None,True,dict(yaw=-30))]]
D=h.z["D"]; f=h.face[...,:3].copy(); f[~D]*=.4; cv2.imwrite(f"build/{w}/mask.jpg",f[330:850,400:920])
cv2.imwrite(f"build/{w}/d.jpg",np.vstack([np.hstack(z[:4]),np.hstack(z[4:])]))
