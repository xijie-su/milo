import sys, os, numpy as np, cv2
from contours import load
R=os.path.dirname(os.path.dirname(os.path.abspath(__file__))); w=sys.argv[1]; z=np.load(f"{R}/build/{w}/fields.npz"); x0,y0,x1,y1=z["box"]
rows=[]
for n in ["base","A","O","E","smile","surprise","worry","blink"]:
    im,_=load(f"{R}/ref/{w}/{n}.png"); k=3; c=cv2.resize(np.clip(im[y0:y1,x0:x1],0,255).astype(np.uint8),None,fx=k,fy=k,interpolation=3)
    for q,cols in (("mouth",[(0,255,0),(255,255,0),(255,0,0),(255,0,255)]),("le",[(0,255,0),(255,255,0)]),("re",[(0,255,0),(255,255,0)])):
        for i,cl in enumerate(cols): cv2.polylines(c,[np.int32((z[f"{n}_{q}{i}"]-[x0,y0])*k*16)],False,cl,1,cv2.LINE_AA,4)
    h=c.shape[0]; rows.append(np.vstack([c[int(h*.2):int(h*.36)],c[int(h*.5):int(h*.78)]])[:, int(c.shape[1]*.12):int(c.shape[1]*.88)])
cv2.imwrite(sys.argv[2],np.vstack([np.hstack(rows[:4]),np.hstack(rows[4:])]))
