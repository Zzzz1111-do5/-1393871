"""从用户电脑上「导入过模型」的地点 / 模型文件里，把已经传在用户账号下的网格、贴图编号抄出来，记进 models/imported_ids.json——
build_rbxlx.py 照它把这些模型写进以后的每一个地点文件（ServerStorage.ImportedModels），打开就有真模型，不用再「导入 3D」。
  python tools/models/imported.py 文件.rbxl|.rbxm|.rbxlx|.rbxmx
只抄 Main/Imports.lua 认得的块（V_ A_ S_ O_ N_ W_ B_ P_ X_ T_…__<块>、FPS_M4_*），位置、大小、颜色、材质、表面贴图照原样；同名的后面的顶替前面的。"""
import json, os, re, sys
import xml.etree.ElementTree as ET
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))); sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
NAME = re.compile(r"^([A-Z]_[A-Za-z0-9_]+?__.+|FPS_M4_.+)$"); MAPS = (("ColorMap", "c"), ("NormalMap", "n"), ("RoughnessMap", "r"), ("MetalnessMap", "m"))
num = lambda s: int(m[-1]) if s and (m := re.findall(r"\d+", s if isinstance(s, str) else s.decode("utf-8", "replace"))) else 0
def tree_bin(b):
    import rbxm
    L = rbxm.read(b, want=("MeshPart", "SurfaceAppearance")); kids = {}
    for x in L:
        if x["parent"]: kids.setdefault(x["parent"]["ref"], []).append(x)
    pick = lambda p, *ns: next((p[n] for n in ns if p.get(n) not in (None, b"", "")), None)
    for x in L:
        if x["cls"] == "MeshPart": yield x["p"].get("Name", b"").decode("utf-8", "replace"), lambda *ns, p=x["p"]: pick(p, *ns), [lambda *ns, p=k["p"]: pick(p, *ns) for k in kids.get(x["ref"], []) if k["cls"] == "SurfaceAppearance"]
def tree_xml(path):
    def val(e):
        if e is None: return None
        if e.tag in ("Vector3", "Vector2"): return [float(q.text) for q in e]
        if e.tag == "CoordinateFrame": return [float(q.text) for q in e]
        if e.tag == "Color3uint8": v = int(e.text); return [v >> 16 & 255, v >> 8 & 255, v & 255]
        if e.tag == "Color3": return [float(q.text) for q in e]
        if e.tag in ("Content", "ContentId"): return "".join(q.text or "" for q in e.iter())
        t = (e.text or "").strip()
        return {"true": True, "false": False}.get(t, float(t) if e.tag in ("float", "double") else int(t) if e.tag in ("int", "int64", "token") else t)
    def props(it):
        P = {q.get("name"): q for q in it.find("Properties")}
        return lambda *ns: next((v for n in ns if n in P and (v := val(P[n])) not in (None, "")), None)
    for it in ET.parse(path).getroot().iter("Item"):
        if it.get("class") == "MeshPart": g = props(it); yield g("Name"), g, [props(k) for k in it.findall("Item") if k.get("class") == "SurfaceAppearance"]
def main():
    path = sys.argv[1]; b = open(path, "rb").read(); src = tree_bin(b) if b[:8] == b"<roblox!" else tree_xml(path); out = {}; odd = 0
    r4 = lambda v: [round(float(x), 5) for x in v]
    for name, g, sa in src:
        mesh = num(g("MeshId", "MeshContent"))
        if not name or not NAME.match(name) or not mesh: odd += 1; continue
        col = g("Color3uint8", "Color") or [163, 162, 165]; col = [round(x * 255) for x in col] if max(col) <= 1 and any(isinstance(x, float) for x in col) else [int(x) for x in col]
        e = dict(mesh=mesh, size=r4(g("size", "Size")), init=r4(g("InitialSize", "size", "Size")), cf=r4(g("CFrame")), col=col, mat=int(g("Material") or 256), tex=num(g("TextureID", "TextureContent")),
                 tr=round(float(g("Transparency") or 0), 3), ds=bool(g("DoubleSided")), rf=int(g("RenderFidelity") or 0))
        if sa: k = sa[0]; e["sa"] = {q: num(k(n, n + "Content")) for n, q in MAPS if k(n, n + "Content")}; e["sa"]["a"] = int(k("AlphaMode") or 0)
        out[name] = e
    json.dump(out, open(ROOT + "/models/imported_ids.json", "w"), ensure_ascii=False, indent=0, sort_keys=True); G = {}
    for n in out: G.setdefault(n.split("__")[0], []).append(n)
    print(f"{len(out)} 块、{len(G)} 件；认不得名字或没有网格编号的 {odd} 块"); print("、".join(sorted(G)))
if __name__ == "__main__": main()
