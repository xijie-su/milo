"""元音 → 口型：log-mel 特征上的一个线性分类器。样本全是自己的语音合成念的。输出 mouth.json，电脑手机共用同一组数。"""
import numpy as np, glob, os, json
os.chdir(os.path.dirname(os.path.abspath(__file__))); K=["a","o","e","i","u","v","ei","n"]; SR=16000; N=512; HOP=320; NB=18
def mel(f): return 1127*np.log(1+f/700)
edge=700*(np.exp(np.linspace(mel(120),mel(7000),NB+2)/1127)-1); fq=np.arange(N//2+1)*SR/N; FB=np.stack([np.clip(np.minimum((fq-edge[i])/(edge[i+1]-edge[i]),(edge[i+2]-fq)/(edge[i+2]-edge[i+1])),0,None) for i in range(NB)]); win=.5-.5*np.cos(2*np.pi*np.arange(N)/N)
def feats(x):
    x=x[:len(x)//3*3].reshape(-1,3).mean(1); n=(len(x)-N)//HOP+1; fr=np.stack([x[i*HOP:i*HOP+N] for i in range(n)]); p=np.abs(np.fft.rfft(fr*win))**2; e=np.log(p@FB.T+1e-6); rms=np.sqrt((fr**2).mean(1)); return e-e.mean(1,keepdims=True),rms
X,Y,G=[],[],[]
for f in sorted(glob.glob("*.pcm")):
    v,k=f[:-4].split("_"); x=np.frombuffer(open(f,"rb").read(),np.int16).astype(np.float32)/32768
    if len(x)<9600: continue
    e,r=feats(x); ok=r>.35*np.percentile(r,95)  # 只要响的那一段：元音
    # 清辅音高频多、低频少，去掉
    ok&=(e[:,:4].mean(1)>e[:,-4:].mean(1)-1)
    X.append(e[ok]); Y+= [K.index(k)]*ok.sum(); G+=[v]*ok.sum()
X=np.concatenate(X); Y=np.array(Y); G=np.array(G); print("帧数",len(X),np.bincount(Y)); mu,sd=X.mean(0),X.std(0)
def fit(X,Y,it=500,l=1e-3):
    X=np.c_[(X-mu)/sd,np.ones(len(X))]; W=np.zeros((X.shape[1],len(K))); T=np.eye(len(K))[Y]; w=1/np.bincount(Y,minlength=len(K))[Y]; w=w/w.sum(); m=np.zeros_like(W)
    for _ in range(it): p=X@W; p=np.exp(p-p.max(1,keepdims=True)); p/=p.sum(1,keepdims=True); g=X.T@((p-T)*w[:,None])+l*W; m=.9*m+g; W-=.6*m
    return W
def pred(W,X): return (np.c_[(X-mu)/sd,np.ones(len(X))]@W).argmax(1)
# 留一个声音不参加训练，看换个人说话还准不准
SH=np.array([[.8,0,.05],[.18,.7,0],[.3,.05,.3],[.06,0,.75],[.05,.95,0],[.04,.8,.1],[.28,0,.5],[.1,0,.1]])
acc=[];err=[]
for v in sorted(set(G)):
    W=fit(X[G!=v],Y[G!=v],250); q=pred(W,X[G==v]); acc.append((q==Y[G==v]).mean()); p=np.c_[(X[G==v]-mu)/sd,np.ones((G==v).sum())]@W; p=np.exp(p-p.max(1,keepdims=True)); p/=p.sum(1,keepdims=True); err.append(np.abs(p@SH-SH[Y[G==v]]).mean())
print("没听过的声音：元音判对",round(np.mean(acc)*100),"%，口型平均差",round(np.mean(err),3),"（不看声音只猜平均的话差",round(np.abs(SH[Y].mean(0)-SH[Y]).mean(),3),"）")
W=fit(X,Y,600); w=W[:-1]/sd[:,None]; b=W[-1]-(mu/sd)@W[:-1]
json.dump(dict(edges=[round(float(x),2) for x in edge],w=[[round(float(x),4) for x in r] for r in w],b=[round(float(x),4) for x in b],shape=SH.tolist(),names=K),open("mouth.json","w")); print("存好",os.path.getsize("mouth.json"),"字节")
