import sys,numpy as np,cv2
from preview import Head
h=Head(sys.argv[1]); S=640
L=[({},{}),({"A":1},{}),({"surprise":1},{}),({"blink":1},{}),({"O":1},{"yaw":15}),({"smile":1,"A":.35},{"yaw":-24}),({},{"yaw":26}),({"E":.8},{"pitch":-10})]
z=[h.render(w,size=S,box=(400,330,520),**k) for w,k in L]
cv2.imwrite(sys.argv[2],np.vstack([np.hstack(z[:4]),np.hstack(z[4:])]),[1,88])
