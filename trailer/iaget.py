import json,urllib.request,urllib.parse,os,re,concurrent.futures as cf
S=os.environ['S']; R=json.load(open(S+'/aud/ia.json')); D=S+'/aud/src/usc'; os.makedirs(D,exist_ok=True); UA={"User-Agent":"sfx-search/1.0"}
W={'GOLD_TAPE_15_Tanks_Bulldozers':r'G15-(21|22|23|24|25|26)|G15-18','GOLD_TAPE_33_Explosions_and_War':r'G33-(02|05|10|14|15|17|19|20|24|26|28|30|32)','Red_Library_Explosions':r'R09-(47|50|52|53)|R11-5[345]|R28-38|R29-(03|33|59)|R30-(01|06|07|12)','SSE_Library_EXPLOSIONS':r'Atom bomb explosion|Heavy|Large explosion|Napalm|Oil well explosion|Nitrate|heavy explosions|Violent|Incoming','SSE_Library_METAL':r'girders|crushed|Large hard metal|scrapes|anvil|good tone|Heavy metal|barrel|crank|sweetener','SSE_Library_GUNS':r'CANNON|ARTILLERY.*(shell|Shell|Bazooka)|50 cal|Large machine|battle in background','SSE_Library_VEHICLES':r'MILITARY','the-free-firearm-sound-effects-library-by-still-north-media':r'Prepared','Designers-Choice-Collection-Aircraft':r'Sonic Boom|Distant_Jet|HELICOPTER|Diving, Old'}
J=[]
for k,p in W.items():
    for n,s,l in R[k]:
        if n.lower().endswith(('.wav','.zip')) and 'jp2' not in n and re.search(p,n): J.append((k,n,s))
print(len(J),round(sum(s for _,_,s in J)/1e6),'MB')
def go(j):
    k,n,s=j; o=D+'/'+re.sub(r'[^A-Za-z0-9._-]+','_',os.path.basename(n))
    if os.path.exists(o) and os.path.getsize(o)==s: return
    for _ in range(4):
        try:
            d=urllib.request.urlopen(urllib.request.Request(f"https://archive.org/download/{k}/"+urllib.parse.quote(n),headers=UA),timeout=300).read(); open(o+'.part','wb').write(d); os.replace(o+'.part',o); return
        except Exception as e: err=e
    print('没下来',n,err)
with cf.ThreadPoolExecutor(6) as ex: list(ex.map(go,J))
print('完')
