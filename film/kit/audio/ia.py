import json,urllib.request,urllib.parse,sys,time
def get(u): return json.load(urllib.request.urlopen(urllib.request.Request(u,headers={"User-Agent":"sfx-search/1.0"}),timeout=30))
for a in sys.argv[1:]:
    mt,s=a.split(":",1); u="https://archive.org/advancedsearch.php?"+urllib.parse.urlencode([("q",f'({s}) AND mediatype:({mt}) AND (licenseurl:(*publicdomain*) OR licenseurl:(*creativecommons.org/licenses/by/*) OR collection:(us_military OR usgovfilms OR dvids OR nasa OR usnavy))'),("fl[]","identifier"),("fl[]","title"),("fl[]","licenseurl"),("fl[]","downloads"),("fl[]","item_size"),("sort[]","downloads desc"),("rows","14"),("output","json")])
    print("##",a)
    try:
        for d in get(u)["response"]["docs"]: print("  ",d["identifier"][:60],"|",str(d.get("title"))[:70],"|",str(d.get("licenseurl","-"))[-32:],"|",round(int(d.get("item_size",0))/1e6))
    except Exception as e: print("  ERR",e)
    time.sleep(1)
