"""每辆车上装的细节零件在哪（影片坐标，米）→ $S/pf/parts.json"""
import os, sys, json, numpy as np
sys.path.insert(0, os.environ["W"]+"/tools/models"); import vehdet as vd
S = os.environ["S"]; p = S+"/pf/parts.json"; R = json.load(open(p)) if os.path.exists(p) else {}
for k in sys.argv[1:]:
    c = vd.load(k, False, lambda *a: None); R[k] = [dict(k=i["k"], g=str(i["g"]), p=[round(float(x), 3) for x in (i["p"][0], -i["p"][2], i["p"][1])], n=[round(float(x), 2) for x in (i["R"][0, 1], -i["R"][2, 1], i["R"][1, 1])]) for i in c.items]
    from collections import Counter; print(k, dict(Counter(q["k"] for q in R[k]).most_common(60)), flush=True); json.dump(R, open(p, "w"))
