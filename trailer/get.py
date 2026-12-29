import json,sys,os,urllib.request,io,zipfile,concurrent.futures as cf
S=os.environ['S']; UA={"User-Agent":"asset-fetch/1.0"}
def raw(u,t=240): return urllib.request.urlopen(urllib.request.Request(u,headers=UA),timeout=t).read()
def acg(n,r='2K'):
    d=f"{S}/tex/{n}"
    if os.path.isdir(d): return
    z=zipfile.ZipFile(io.BytesIO(raw(f"https://ambientcg.com/get?file={n}_{r}-JPG.zip"))); os.makedirs(d); [open(f"{d}/{os.path.basename(k)}","wb").write(z.read(k)) for k in z.namelist() if k.endswith('.jpg')]; print(n,sorted(os.listdir(d)))
def ph(n,r='2k'):
    d=f"{S}/tex/{n}"
    if os.path.isdir(d): return
    j=json.loads(raw("https://api.polyhaven.com/files/"+n)); os.makedirs(d)
    for m in ("Diffuse","nor_gl","Rough","Displacement","AO"):
        if m in j: q=j[m].get(r) or j[m][sorted(j[m])[0]]; f=q.get('jpg') or q.get('png'); open(f"{d}/{m}{os.path.splitext(f['url'])[1]}","wb").write(raw(f['url']))
    print(n,sorted(os.listdir(d)))
def hd(n,r='4k'):
    p=f"{S}/hdri/{n}_{r}.hdr"
    if os.path.exists(p): return
    j=json.loads(raw("https://api.polyhaven.com/files/"+n)); open(p,"wb").write(raw(j['hdri'][r]['hdr']['url'])); print(n)
def mdl(n,r='2k'):
    d=f"{S}/mdl/{n}"
    if os.path.isdir(d): return
    b=json.loads(raw("https://api.polyhaven.com/files/"+n))['blend'][r]['blend']; os.makedirs(d); open(f"{d}/{n}.blend","wb").write(raw(b['url']))
    for rel,q in b.get('include',{}).items(): os.makedirs(os.path.dirname(f"{d}/{rel}"),exist_ok=True); open(f"{d}/{rel}","wb").write(raw(q['url']))
    print(n)
jobs=[]
for a in sys.argv[1:]: k,n,*r=a.split(':'); jobs.append(({'acg':acg,'ph':ph,'hd':hd,'mdl':mdl}[k],n,r))
def go(t):
    try: t[0](t[1],*t[2])
    except Exception as e: print('没下来',t[1],str(e)[:120])
with cf.ThreadPoolExecutor(8) as ex: list(ex.map(go,jobs))
