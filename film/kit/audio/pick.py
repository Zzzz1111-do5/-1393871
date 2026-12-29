"""从 USC 光学音效库（CC0，archive.org）里挑要用的几十条，逐条下载"""
import json,urllib.request,urllib.parse,os,sys
from concurrent.futures import ThreadPoolExecutor
A=json.load(open("zl.json")); os.makedirs("raw",exist_ok=True)
G="""G15-21 G15-22 G15-23 G15-24 G15-25 G15-26 G15-20-C G15-16 G08-04 G08-13 G08-15 G09-16 G09-23 G10-09 G08-18 G10-05 G10-06 G08-03 G10-12 G36-09 G36-12 G36-13 G36-16 G36-20 G36-22 G43-15 G43-09 G43-14 G33-05 G33-07 G33-09 G33-11 G33-14 G33-16 G33-18 G33-20 G33-22 G33-24 G33-28 G33-32 G33-02 G56-22 G56-25 G56-14 G56-32 G55-13 G57-01 G57-02""".split()
S=["Army tank starts","Military Tank or bull","Gusty desert wind","ominous rumble","Low and ominous","Rhythmic low freq","Human heartbeat_","Shortwave radio with","Weird electronic wind","Muffled Intersteller","Teletype or","Spaceship servo","high whine from turb","Large industrial generator","Heavy explosions; 2","Heavy explosion with","Heavy sharp","Large explosion with","Single heavy explosions 1","Single heavy explosions 2","Violent explosion","Several large buildings","Napalm bomb explosion","Napalm bomb burning","Dull explosion","Medium distant","Incoming shells","Explosion; bomb or","Large shells flies","Shells overhead","Bazooka shooting","Bazooka shot","Mortar Fire; long","Artillery bullets","6 inch navel","8 inch navel","8” gun","Big cannon with","Cannon shot","Distant cannon","Atlas missile","Multiple rocket","V2 rocket","Small rocket launch","Many fireworks rockets","Whistling rockets","Flare whoosh","launching swooshes","Scifi swish","Freight train car bumps","Helicopter fly by","Battle Background Bomb","Tank battle back","Atomic bomb explosion then"]
W=[]
for z,h,n,sz in A:
    b=n.split("/")[-1]
    if (z=="Gold" and any(b.startswith(g) for g in G)) or (z=="SSE" and any(s in b for s in S)): W.append((h if h.startswith("http") else "https:"+h if h.startswith("//") else "https://archive.org"+h,b,sz))
R={"Guns_Artillery":["R12-36","R12-35","R12-37","R12-38","R12-12","R12-39","R30-04","R18-04","R12-28","R30-11"],"Explosions":["R09-48","R09-52","R09-53","R11-53","R11-54","R28-38","R30-06","R30-07","R29-03","R30-01","R09-51"],"Aircraft_Jets":["R03-01","R02-48","R02-42"],"Fire":["R09-58","R27-25","R09-60"],"Metal":["R08-55","R16-33","R16-30","R15-07","R16-31"],"Impacts":["R29-27","R28-55"],"Aircraft_Misc":["R19-38","R19-41","R02-20"],"Machines_2":["R21-36","R29-07"],"Air_Industry":["R28-07","R28-35","R17-01"],"Nature_Wind":["R22-11","R22-15"],"Communications":["R18-23"]}
for k,v in R.items():
    f=f"ls_{k}.json" if os.path.exists(f"ls_{k}.json") else f"md_Red_Library_{k}.json"; d=json.load(open(f)); x=d.get("result") or d.get("files")
    for y in x:
        if y["name"].endswith(".wav") and any(y["name"].startswith(p) for p in v): W.append((f"https://archive.org/download/Red_Library_{k}/"+urllib.parse.quote(y["name"]),y["name"],int(y["size"])))
print(len(W),"条",round(sum(w[2] for w in W)/1e6),"MB",flush=True)
def dl(w):
    u,b,sz=w; p="raw/"+b.replace("/","_").replace(" ","_").replace(";","").replace("“","").replace("”","in").replace("’","")
    if os.path.exists(p) and os.path.getsize(p)>=sz*0.98: return
    for k in range(3):
        try:
            r=urllib.request.urlopen(urllib.request.Request(u,headers={"User-Agent":"sfx-fetch/1.0"}),timeout=90).read(); open(p,"wb").write(r); return
        except Exception as e: err=e
    print("ERR",b,err,flush=True)
if __name__=="__main__":
    with ThreadPoolExecutor(4) as ex: list(ex.map(dl,W))
    print("DLDONE",len(os.listdir("raw")),flush=True)
