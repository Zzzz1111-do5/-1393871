import json,urllib.request,urllib.parse,sys,re
from concurrent.futures import ThreadPoolExecutor
def q(a):
    ty,s=a; u="https://commons.wikimedia.org/w/api.php?"+urllib.parse.urlencode({"action":"query","format":"json","generator":"search","gsrnamespace":6,"gsrlimit":12,"gsrsearch":f"filetype:{ty} {s}","prop":"imageinfo","iiprop":"url|size|mime|extmetadata","iiextmetadatafilter":"LicenseShortName|Artist"})
    try: d=json.load(urllib.request.urlopen(urllib.request.Request(u,headers={"User-Agent":"sfx-search/1.0"}),timeout=25))
    except Exception as e: return a,[("ERR",str(e))]
    r=[]
    for p in sorted(d.get("query",{}).get("pages",{}).values(),key=lambda p:p["index"]):
        i=p["imageinfo"][0]; m=i.get("extmetadata",{}); r.append((p["title"][5:80],m.get("LicenseShortName",{}).get("value","?"),round(i.get("duration",0) or 0,1),round(i["size"]/1e6,2)))
    return a,r
Q=[tuple(x.split(":",1)) for x in sys.argv[1:]]
import time
for a in Q:
        a,r=q(a); time.sleep(3); print("##",a[0],a[1]); [print("  ",*x,sep=" | ") for x in r]
