import json,urllib.request,concurrent.futures as C,os
V=["calm","deep","warm","young","anchor","story","butler","bright","gentle"]
T={"a":"啊——，妈，拉，他，沙，八。","o":"哦——，我，说，多，坡，果。","e":"鹅——，歌，和，这，乐，可。","i":"衣——，你，里，西，七，米。","u":"乌——，不，路，书，图，五。","v":"鱼——，女，绿，去，许，雨。","ei":"诶——，黑，飞，雷，北，给。","n":"嗯——，嗯，嗯。"}
def g(a):
    v,k=a; f=f"{v}_{k}.pcm"
    if os.path.exists(f): return 0
    r=urllib.request.Request("http://127.0.0.1:8179/v1/audio/speech",json.dumps(dict(model="voxcpm2",input=T[k],voice=v,response_format="pcm")).encode(),{"Content-Type":"application/json"})
    d=urllib.request.build_opener(urllib.request.ProxyHandler({})).open(r,timeout=60).read(); open(f,"wb").write(d); return len(d)
import time; t=time.time()
with C.ThreadPoolExecutor(2) as p: n=list(p.map(g,[(v,k) for k in T for v in V]))
print(len(n),"段",round(sum(n)/96000,1),"秒音频，用时",round(time.time()-t,1))
