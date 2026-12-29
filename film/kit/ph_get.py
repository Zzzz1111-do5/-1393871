# Poly Haven 下载（CC0）：python3 ph_get.py <目录> tex:名字:分辨率 hdri:名字:分辨率 model:名字:分辨率 …
import json,sys,os,urllib.request,concurrent.futures as cf
D=sys.argv[1]; UA={"User-Agent":"asset-fetch/1.0"}
def get(u,p,tries=4):
    if os.path.exists(p) and os.path.getsize(p)>0: return
    os.makedirs(os.path.dirname(p),exist_ok=True)
    for i in range(tries):
        try:
            d=urllib.request.urlopen(urllib.request.Request(u,headers=UA),timeout=300).read()
            open(p+".part","wb").write(d); os.replace(p+".part",p); return
        except Exception as e: err=e
    print("ERR",u,err)
jobs=[]
for a in sys.argv[2:]:
    k,n,r=a.split(":")
    j=json.loads(urllib.request.urlopen(urllib.request.Request("https://api.polyhaven.com/files/"+n,headers=UA),timeout=60).read())
    if k=="hdri":
        jobs.append((j["hdri"][r]["hdr"]["url"],f"{D}/hdri/{n}_{r}.hdr"))
    elif k=="tex":
        for m in ("Diffuse","nor_gl","Rough","Displacement","AO","arm"):
            if m in j:
                q=j[m].get(r) or j[m][sorted(j[m])[0]]
                f=q.get("jpg") or q.get("png")
                if m=="Displacement" and "png" in q: f=q["png"]
                jobs.append((f["url"],f"{D}/tex/{n}/{n}_{m}_{r}{os.path.splitext(f['url'])[1]}"))
    elif k=="model":
        b=j["blend"][r]["blend"]
        jobs.append((b["url"],f"{D}/model/{n}/{n}.blend"))
        for rel,q in b.get("include",{}).items(): jobs.append((q["url"],f"{D}/model/{n}/{rel}"))
with cf.ThreadPoolExecutor(12) as ex: list(ex.map(lambda t:get(*t),jobs))
print(len(jobs),"files")
