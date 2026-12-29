import urllib.request,urllib.parse,re,os,sys,concurrent.futures as cf
S=os.environ['S']; D=S+'/aud/src/iowa'; os.makedirs(D,exist_ok=True); B='https://theremin.music.uiowa.edu/'; UA={"User-Agent":"sfx-search/1.0"}
def raw(u,t=120): return urllib.request.urlopen(urllib.request.Request(u,headers=UA),timeout=t).read()
P={'cello':('MIScello2012.html',r'arco.*ff'),'bass':('MISdoublebass2012.html',r'arco.*ff'),'violin':('MISviolin2012.html',r'arco.*ff'),'btbn':('MIS-Pitches-2012/MISBassTrombone2012.html',r'ff'),'tbn':('MIS-Pitches-2012/MISTenorTrombone2012.html',r'ff'),'tuba':('MIS-Pitches-2012/MISTuba2012.html',r'ff'),'horn':('MIS-Pitches-2012/MISFrenchHorn2012.html',r'ff'),'gong':('MISgongtamtams.html',r'.'),'cym':('MIScymbals.html',r'.'),'cellop':('MIScello2012.html',r'pizz.*ff')}
J=[]
for k,(p,rx) in P.items():
    try: h=raw(B+p).decode('utf8','ignore')
    except Exception as e: print(k,e); continue
    L=sorted(set(re.findall(r'href="([^"]*\.(?:aif|aiff|wav|zip))"',h))); L=[l for l in L if re.search(rx,os.path.basename(l))]; print(k,len(L),[os.path.basename(x) for x in L[:4]]); base=B+os.path.dirname(p)+('/' if os.path.dirname(p) else '')
    for l in L: J.append((k,urllib.parse.urljoin(base,l)))
print(len(J))
def go(j):
    k,u=j; o=f"{D}/{k}__"+re.sub(r'[^A-Za-z0-9._#-]+','_',urllib.parse.unquote(os.path.basename(u)))
    if os.path.exists(o): return
    try: open(o,'wb').write(raw(urllib.parse.quote(u,safe=':/%')))
    except Exception as e: print('没下来',u[-60:],e)
if len(sys.argv)>1:
    with cf.ThreadPoolExecutor(10) as ex: list(ex.map(go,J)); print('完')
