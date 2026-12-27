"""把烘好的模型、贴图传到用户自己的 Roblox 账号（官方 Open Cloud 接口），编号记进 models/film_ids.json，build_rbxlx.py 再写进游戏文件。
  python tools/models/cloudup.py user <用户名>        查账号号码（只用来填「归谁」）
  python tools/models/cloudup.py up [veh/ztz99a2 …]   传（传过的跳过，断了接着来）
  python tools/models/cloudup.py read [veh/ztz99a2 …] 读回模型，记下每块网格的编号和原始大小
密钥不经过这里：云端环境的 Network secrets 在请求发往 apis.roblox.com 时自动加上 x-api-key（assets 读写 + legacy-asset manage）。"""
import sys, os, re, json, time, subprocess, threading, hashlib
from concurrent.futures import ThreadPoolExecutor
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))); OUT = os.environ.get("FILMTEX", "/tmp/filmtex"); TAB = ROOT + "/models/film_ids.json"; API = "https://apis.roblox.com"
MAPS = (("c", "ColorMap"), ("n", "NormalMap"), ("r", "RoughnessMap"), ("m", "MetalnessMap")); lock = threading.Lock(); gate = [0.0]
def table():
    try: return json.load(open(TAB))
    except FileNotFoundError: return dict(user=None, m={})
def keep(t): s = json.dumps(t, ensure_ascii=False, indent=0, sort_keys=True); open(TAB + ".new", "w").write(s); os.replace(TAB + ".new", TAB)
def curl(*a, binary=False, tries=6):
    """发一次请求（一分钟最多五十来个）；429 / 5xx / 断线等一会再来。→ 状态码、内容"""
    for i in range(tries):
        with lock: w = max(0, gate[0] - time.time()); gate[0] = max(gate[0], time.time()) + 1.15
        time.sleep(w); r = subprocess.run(["curl", "-sS", "-m", "280", "-w", "\n%{http_code}", *a], capture_output=True); b, _, c = r.stdout.rpartition(b"\n"); c = int(c or 0)
        if c == 429 or c >= 500 or c == 0: time.sleep(min(60, 4 * 2 ** i)); continue
        return c, (b if binary else b.decode("utf-8", "replace"))
    return c, (b if binary else b.decode("utf-8", "replace") + r.stderr.decode()[:200])
def upload(path, kind, mime, name, user):
    req = json.dumps(dict(assetType=kind, displayName=name[:50], description="Total Battlefield", creationContext=dict(creator=dict(userId=str(user))))); c, b = curl("-X", "POST", API + "/assets/v1/assets", "--form-string", "request=" + req, "-F", f"fileContent=@{path};type={mime}")
    if c != 200: raise RuntimeError(f"{name}：{c} {b[:300]}")
    j = json.loads(b); op = j.get("operationId") or j["path"].split("/")[-1]
    for i in range(60):
        if j.get("done"): break
        time.sleep(min(2 + i, 12)); c, b = curl(f"{API}/assets/v1/operations/{op}"); j = json.loads(b) if c == 200 else j
    if "response" not in j: raise RuntimeError(f"{name}：没传成 {json.dumps(j)[:300]}")
    r = j["response"]; return dict(id=int(r["assetId"]), mod=(r.get("moderationResult") or {}).get("moderationState"))
def one(k, t):
    d = f"{OUT}/{k.replace('/', '_')}"; e = t["m"].setdefault(k, {}); kind, key = k.split("/")
    jobs = [(f, "Image", "image/jpeg", f"{key} {n}") for f, n in ((a + ".jpg", b) for a, b in MAPS)] + [("model.glb", "Model", "model/gltf-binary", key + " model")]
    for f, ty, mime, name in jobs:
        p = f"{d}/{f}"
        if not os.path.exists(p): continue      # 换涂装的（攻击-11 …）只有贴图，网格用原来那份
        h = hashlib.sha1(open(p, "rb").read()).hexdigest()[:12]; o = e.get(f)
        if o and o.get("h") == h: continue
        r = upload(p, ty, mime, name, t["user"]); r["h"] = h
        with lock: e[f] = r; keep(t)
    print(time.strftime("%H:%M:%S"), "传好", k, {f: e[f]["id"] for f in e if isinstance(e[f], dict) and "id" in e[f]}, flush=True)
def fetch(aid):
    c, b = curl(f"{API}/asset-delivery-api/v1/assetId/{aid}")
    if c != 200: raise RuntimeError(f"读回 {aid}：{c} {b[:200]}")
    c, b = curl("--compressed", json.loads(b)["location"], binary=True)
    if c != 200: raise RuntimeError(f"下载 {aid}：{c}")
    return b
def read(k, t):
    e = t["m"][k]
    if "model.glb" not in e or e.get("read") == e["model.glb"]["h"]: return
    import rbxm
    num = lambda b: int(re.findall(rb"\d+", b)[-1]) if re.search(rb"\d", b or b"") else 0
    L = [dict(name=x["p"]["Name"].decode(), mesh=num(x["p"].get("MeshId") or x["p"].get("MeshContent")), init=x["p"].get("InitialSize") or x["p"]["size"], cf=x["p"]["CFrame"]) for x in rbxm.read(fetch(e["model.glb"]["id"]), {"MeshPart"}) if x["cls"] == "MeshPart"]
    want = json.load(open(f"{OUT}/{k.replace('/', '_')}/parts.json")); got = {x["name"].removesuffix("_Node"): x for x in L}; miss = [n for n in want if n not in got]
    r5 = lambda v: [round(float(q), 5) for q in v]
    with lock: e["parts"] = {n: dict(want[n], mesh=got[n]["mesh"], init=r5(got[n]["init"]), cf=r5(got[n]["cf"][:3])) for n in want if n in got}; e["rot"] = sorted({tuple(round(q) for q in x["cf"][3:]) for x in L}); e["read"] = e["model.glb"]["h"]; keep(t)
    print(time.strftime("%H:%M:%S"), "读回", k, len(L), "块", ("缺 " + "、".join(miss[:8])) if miss else "", flush=True)
if __name__ == "__main__":
    cmd, a = sys.argv[1], sys.argv[2:]; t = table()
    if cmd == "user":
        c, b = curl("-X", "POST", "https://users.roblox.com/v1/usernames/users", "-H", "Content-Type: application/json", "--data", json.dumps(dict(usernames=[a[0]], excludeBannedUsers=True))); d = json.loads(b)["data"]
        if not d: sys.exit("没有这个用户名")
        t["user"] = d[0]["id"]; keep(t); print("记下了", d[0]["id"])
    else:
        ks = a or sorted(x.name.replace("_", "/", 1) for x in os.scandir(OUT) if os.path.exists(x.path + "/DONE")); bad = []
        def go(k):
            try: (one if cmd == "up" else read)(k, t)
            except Exception as ex: bad.append(k); print("!!", k, ex, flush=True)
        with ThreadPoolExecutor(4 if cmd == "up" else 3) as ex: list(ex.map(go, ks))
        print("完", len(ks) - len(bad), "/", len(ks), "没成的：", bad)
