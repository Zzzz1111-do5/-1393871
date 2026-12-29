import json,urllib.request,urllib.parse,sys,os,concurrent.futures as cf
S=os.environ['S']; UA={"User-Agent":"sfx-search/1.0"}
def J(u): return json.load(urllib.request.urlopen(urllib.request.Request(u,headers=UA),timeout=60))
IDS="Designers-Choice-Collection-Metal Designers-Choice-Collection-Weapons Designers-Choice-Collection-Machines Designers-Choice-Collection-Mechanical Designers-Choice-Collection-Vehicles Designers-Choice-Collection-Aircraft Designers-Choice-Collection-Explosions Designers-Choice-Collection-Designed Designers-Choice-Collection-Destruction Designers-Choice-Collection-Fire Designers-Choice-Collection-Fireworks Designers-Choice-Collection-Doors Designers-Choice-Collection-Equipment Designers-Choice-Collection-Communications Designers-Choice-Collection-Electricity Designers-Choice-Collection-Chains Designers-Choice-Collection-Air Designers-Choice-Collection-Tools Designers-Choice-Collection-Musical Designers-Choice-Collection-Robots GOLD_TAPE_15_Tanks_Bulldozers GOLD_TAPE_33_Explosions_and_War Red_Library_Explosions SSE_Library_EXPLOSIONS SSE_Library_VEHICLES SSE_Library_GUNS SSE_Library_METAL the-free-firearm-sound-effects-library-by-still-north-media".split()
def go(i):
    try: return i,[(f['name'],int(f.get('size',0)),f.get('length','')) for f in J(f"https://archive.org/metadata/{i}")['files'] if f['name'].lower().endswith(('.wav','.flac','.aif','.mp3','.zip'))]
    except Exception as e: return i,str(e)
with cf.ThreadPoolExecutor(8) as ex: R=dict(ex.map(go,IDS))
json.dump(R,open(S+'/aud/ia.json','w'))
for k,v in R.items(): print(k,len(v) if isinstance(v,list) else v)
