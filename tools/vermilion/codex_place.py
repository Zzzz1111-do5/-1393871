# 《赤桥雪谷》：直接沿用 codex 做的 Roblox 工程（12-19 用户「codex 直接做了一个 roblox 版本的，你直接沿用那个吧」）。
#   codex 在 claude/keen-heisenberg-6zzaoc 分支的 maps/VermilionPass/Roblox/ 下放了 VermilionPass_Ready.rbxl 的 12 个分卷
#   （地形 + 45.7 万个零件拼的房子、桥、树、石头、远山 + 内嵌的高精度模型 + 一段进游戏以后把高精度模型换上去的客户端脚本）。
#   这个工具只做三件事（都只读 / 改写数据，不执行工程里的任何脚本）：
#     python3 -I tools/vermilion/codex_place.py <pylib> fetch <git 引用> <目录>
#         从 git 里取 12 个分卷，拼回 VermilionPass_Ready.rbxl，核对 SHA-256（codex 在 README 里写的那个）
#     python3 -I tools/vermilion/codex_place.py <pylib> prepare <目录> [<缓存>]
#         出 <目录>/codex_lz4.rbxl：zstd 压的块改成 LZ4（Lune 0.8.9 的 rbx-dom 不认 zstd 的块；内容不变），
#           地形的 SmoothGrid / PhysicsGrid 两项不带（游戏的地形是按 1 米 = 2.8 格自己写的，见下）
#         出 <目录>/VermilionDetail.lua：codex 那段客户端脚本打过补丁的源码（tools/build.luau 换上它）
#         给了 <缓存>（tools/vermilion/dump.py 从 Blender 源文件里取出来的那一份：struct.json / struct.npz）再出 <目录>/patch/：
#           · 房子的高精度模型 codex 是按片合并的（VPX0004…0169，一片里十来座房子），一座房子炸塌了没法单独收掉——
#             这里把每座能炸塌的房子（VermilionMeta 里带 b 的 193 件）的三角形从片里拆出来各成一块（VPB<第几件>，格式同 VPX）。
#             哪个三角形是哪件东西的：拿缓存里每件东西自己的三角形去对重心（一个不差，对不上就停）
#           · 电线杆（789 根，都是同一根杆 + 横担 + 三个瓷瓶）也在片里，撞倒了没法单独放倒——从片里拆出来，做成林子里的
#             第 31 种「树」（VPN0031 + 各格 Field 里追加一条记录）：codex 的脚本照画树的办法画它，游戏照放倒树的办法放倒它
#           manifest.json（改了 / 新加 / 去掉哪些值）、<名字>.b64（值）、fields.tsv（各格新的 Field）、poles.tsv（每根杆在哪）
#           tools/build.luau 并地图时照着改 VP_Source，并把零件版里各根杆的零件挪进那一格的林子模型里
#     python3 -I tools/vermilion/codex_place.py <pylib> pack <in.rbxl> <out.rbxl>
#         把 Lune 写出来的地点文件里大的块改成 zstd 压（Studio 认；文件小三四成）
#     python3 -I tools/vermilion/codex_place.py <pylib> unpack <in.rbxl> <out.rbxl>
#         反过来：zstd 的块改成 LZ4，给 tools/reswap.luau 用（只换脚本、不重并地图）
#     python3 -I tools/vermilion/codex_place.py <pylib> simdata <目录>
#         出 <目录>/sim.bin：内嵌模型解压后的内容，给 tools/vermilion/sim_detail.luau 离线把 codex 那段脚本跑一遍用
#   <pylib>：装着 zstandard、lz4 的目录（pip install --target <pylib> zstandard lz4）。
#   比例：codex 的 Roblox 版是 1 米 = 3.2 格（谷地 ±6400 格），游戏里 1 米 = 2.8 格（车、弹道都照这个）。并进游戏时零件整体缩到 0.875
#   （tools/build.luau），地形不用 codex 写好的那份（缩不了），由游戏照同一份 Blender 高程自己写；脚本的补丁就是为这个比例打的。
import sys, os, struct, json, hashlib, io, zipfile, subprocess, collections

READY_SHA256 = 'b2a0c663f197f401d7467c0a136914f01d724fccccedc369e108c2e024841c83'
READY_PARTS = 12
MAGIC = b'<roblox!\x89\xff\r\n\x1a\n'

def chunks(d):
    """依次给出 (名字, 解开的内容)"""
    assert d[:14] == MAGIC, d[:16]
    p = 32
    while p < len(d):
        name = d[p:p + 4]; clen, ulen, _ = struct.unpack_from('<III', d, p + 4); p += 16
        raw = d[p:p + (clen or ulen)]; p += (clen or ulen)
        if clen == 0: body = raw
        elif raw[:4] == b'\x28\xb5\x2f\xfd': body = zstandard.ZstdDecompressor().decompress(raw, max_output_size=ulen)
        else: body = lz4.block.decompress(raw, uncompressed_size=ulen)
        assert len(body) == ulen, (name, len(body), ulen)
        yield name, body
        if name == b'END\x00': break

def put(out, name, body, how):
    """how：'lz4' / 'zstd' / 'raw'；压了不见小就原样放"""
    comp = b''
    if how == 'lz4' and len(body) > 64: comp = lz4.block.compress(body, mode='high_compression', store_size=False)
    elif how == 'zstd' and len(body) > 256: comp = zstandard.ZstdCompressor(level=19).compress(body)
    if comp and len(comp) < len(body): out += name + struct.pack('<III', len(comp), len(body), 0) + comp
    else: out += name + struct.pack('<III', 0, len(body), 0) + body

def rstr(b, q):
    n = struct.unpack_from('<I', b, q)[0]
    return b[q + 4:q + 4 + n], q + 4 + n

def prop_name(body):
    return rstr(body, 4)[0].decode()

def fetch(ref, outdir):
    os.makedirs(outdir, exist_ok=True)
    parts = []
    for i in range(1, READY_PARTS + 1):
        path = 'maps/VermilionPass/Roblox/VermilionPass_Ready.rbxl.zip.%03d' % i
        r = subprocess.run(['git', 'show', '%s:%s' % (ref, path)], capture_output=True)
        if r.returncode != 0: raise SystemExit('取不到 %s:%s\n%s' % (ref, path, r.stderr.decode(errors='replace')[:300]))
        parts.append(r.stdout)
    z = zipfile.ZipFile(io.BytesIO(b''.join(parts)))
    infos = z.infolist()
    assert len(infos) == 1 and infos[0].filename == 'VermilionPass_Ready.rbxl', [i.filename for i in infos]
    data = z.read(infos[0])
    h = hashlib.sha256(data).hexdigest()
    if h != READY_SHA256: raise SystemExit('SHA-256 对不上：%s（codex 写的是 %s）——codex 换了新版的话先看看改了什么' % (h, READY_SHA256))
    open(os.path.join(outdir, 'VermilionPass_Ready.rbxl'), 'wb').write(data)
    print('取回 VermilionPass_Ready.rbxl：%d 字节，SHA-256 对得上' % len(data))

# ---- codex 那段客户端脚本的补丁：每一处都要正好改到一次，改不到就停（codex 换了脚本要重新看）
PATCHES = [
    # ① 开头：游戏的设置里能整个关掉；后面要用的比例、画多远
    ('''local map = workspace:WaitForChild("VermilionPass", 25)''',
     '''-- [全面大战场] 下面几处带这个记号的是并进游戏时打的补丁（tools/vermilion/codex_place.py），别的都是 codex 的原样。
--   · codex 的地图是 1 米 = 3.2 格，游戏里 1 米 = 2.8 格：地图的零件并进来时整体缩到了 0.875，这里造出来的高精度零件也一样缩
--     （VPK；量远近的地方把镜头的位置换回 codex 的尺子，别的算法不动）
--   · workspace 的属性 VpDetailOff = true：整段不跑（只看零件拼的那一版）；VpDetailK：树换成高精度模型的那一圈画多远的倍数
--     （游戏照帧率自己调，0.2～1.5，默认 1）；VpLandLift：地表铺得比地形高多少（游戏的格，默认 0.14 = codex 的 0.16 缩过以后）
--   · 上线的游戏里默认不跑，Workspace 的属性 VpDetailLive = true 才跑（12-19 夜）：这段脚本靠 EditableMesh / EditableImage 现造模型，
--     上线的游戏要在 游戏设置 → 安全 里开「允许网格 / 图像 API」（拥有者要实名）才用得了。没开的时候查到的说法是这些接口不报错、
--     造出来的东西却画不出来（官方论坛上没实名账号的案例；这个游戏 12-18 的小地图也是：图建得出来、显示成紫黑格）——
--     那样下面会把零件拼的房子、树藏掉，高精度的又看不见，整个镇子就没了。所以线上要拥有者确认开了那个开关、自己设这个属性；
--     Studio 里照旧直接跑（画不对就设 VpDetailOff）
if workspace:GetAttribute("VpDetailOff") == true then return end
if not game:GetService("RunService"):IsStudio() and workspace:GetAttribute("VpDetailLive") ~= true then
    print("Vermilion Pass | Native detail active (live: set Workspace attribute VpDetailLive = true after enabling Mesh / Image APIs)")
    return
end
-- 造出来的网格是空的（接口没报错、可是没有东西）：当成没造成，留着零件拼的那一版
local function vpSolid(part)
    local ok, size = pcall(function() return part.MeshSize end)
    if ok and typeof(size) == "Vector3" and size.Magnitude < 1e-4 then error("Empty static mesh") end
end
local VPK = 0.875
local function vpQ() return math.clamp(tonumber(workspace:GetAttribute("VpDetailK")) or 1, 0.2, 1.5) end
local function vpLift() return math.clamp(tonumber(workspace:GetAttribute("VpLandLift")) or 0.14, 0, 3) / VPK end
local vpScaled = setmetatable({}, { __mode = "k" })
local function vpFit(root)
    local function one(o)
        if o:IsA("BasePart") and not vpScaled[o] then
            vpScaled[o] = true
            local cf = o.CFrame
            o.Size = o.Size * VPK
            o.CFrame = cf.Rotation + cf.Position * VPK
        end
    end
    one(root)
    for _, o in ipairs(root:GetDescendants()) do one(o) end
end
local map = workspace:WaitForChild("VermilionPass", 25)'''),
    # ② 四处「摆出来」之前先缩
    ('''    pieces.Parent = display
''', '''    vpFit(pieces)   -- [全面大战场]
    pieces.Parent = display
'''),
    ('''        group.Parent = layer
        active[o] = group
''', '''        vpFit(group)   -- [全面大战场]
        group.Parent = layer
        active[o] = group
'''),
    ('''        obj.Parent=layer
        row.part=obj
''', '''        vpFit(obj)   -- [全面大战场]
        obj.Parent=layer
        row.part=obj
'''),
    ('''                g.Parent=layer
                choice.art=g
''', '''                vpFit(g)   -- [全面大战场]
                g.Parent=layer
                choice.art=g
'''),
    # ③ 三处量镜头离多远：镜头的位置换回 codex 的尺子
    ('''            local here = cam.CFrame.Position * Vector3.new(1,0,1)
''', '''            local here = cam.CFrame.Position / VPK * Vector3.new(1,0,1)   -- [全面大战场]
'''),
    ('''            local pos=cam.CFrame.Position
''', '''            local pos=cam.CFrame.Position / VPK   -- [全面大战场]
'''),
    ('''            local p=cam.CFrame.Position
''', '''            local p=cam.CFrame.Position / VPK   -- [全面大战场]
'''),
    # ⑤ 房子：空了的片不造；每座能炸塌的房子自己一块（VPB<第几件>，零件就叫这个名字，游戏按名字收）
    ('''        for i=first,last do
            local mesh = meshDetail(string.format("VPX%04d",i))
            mesh.part.CFrame = CFrame.new(mesh.offset)
            mesh.part.Size = mesh.size
            mesh.part.Parent = pieces
            yieldFrame()
        end
''', '''        local vpNames = {}   -- [全面大战场]
        for i=first,last do
            local name = string.format("VPX%04d",i)
            if data:FindFirstChild(name) then table.insert(vpNames,name) end
        end
        if first ~= 1 then
            for _, v in ipairs(data:GetChildren()) do
                if v.Name:match("^VPB%d+$") then table.insert(vpNames,v.Name) end
            end
        end
        for _, name in ipairs(vpNames) do
            local mesh = meshDetail(name)
            mesh.part.CFrame = CFrame.new(mesh.offset)
            mesh.part.Size = mesh.size
            mesh.part.Parent = pieces
            yieldFrame()
        end
'''),
    # ⑥ 电线杆是第 31 种「树」（有 VPN0031 才算）
    ('''    for i=1,30 do
        models[i] = meshDetail(string.format("VPN%04d",i))
    end
''', '''    for i=1,(data:FindFirstChild("VPN0031") and 31 or 30) do   -- [全面大战场]
        models[i] = meshDetail(string.format("VPN%04d",i))
    end
'''),
    # ⑦ 地表铺得比地形高多少：能调（体素地形冒出来的地方多就调高）
    ('''            part.CFrame=CFrame.new(center+Vector3.new(0,.16,0))
''', '''            part.CFrame=CFrame.new(center+Vector3.new(0,vpLift(),0))   -- [全面大战场]
'''),
    # ⑧ 三处造网格零件：造出来是空的就算没造成（下面各自的 pcall 接住，留着零件拼的那一版）
    ('''        local obj = Assets:CreateMeshPartAsync(mesh,{CollisionFidelity=Enum.CollisionFidelity.Box})
        obj.Anchored = true
''', '''        local obj = Assets:CreateMeshPartAsync(mesh,{CollisionFidelity=Enum.CollisionFidelity.Box})
        vpSolid(obj)   -- [全面大战场]
        obj.Anchored = true
'''),
    ('''            local part=Assets:CreateMeshPartAsync(mesh,{CollisionFidelity=Enum.CollisionFidelity.Box})
''', '''            local part=Assets:CreateMeshPartAsync(mesh,{CollisionFidelity=Enum.CollisionFidelity.Box})
            vpSolid(part)   -- [全面大战场]
'''),
    ('''                local m=Assets:CreateMeshPartAsync(mesh,{CollisionFidelity=Enum.CollisionFidelity.Box})
''', '''                local m=Assets:CreateMeshPartAsync(mesh,{CollisionFidelity=Enum.CollisionFidelity.Box})
                vpSolid(m)   -- [全面大战场]
'''),
    # ④ 树换成高精度模型的那一圈：乘上游戏给的倍数
    ('''                if active[o] and dist > 945 then
                    restore(o)
                elseif not active[o] and dist < 790 then
''', '''                if active[o] and dist > 945 * vpQ() then   -- [全面大战场]
                    restore(o)
                elseif not active[o] and dist < 790 * vpQ() then   -- [全面大战场]
'''),
]

def patch_script(src):
    s = src.decode('utf-8')
    for old, new in PATCHES:
        n = s.count(old)
        if n != 1: raise SystemExit('codex 的脚本对不上补丁（%d 处）：%r' % (n, old[:70]))
        s = s.replace(old, new)
    return s

def prepare(d, cache=None):
    data = open(os.path.join(d, 'VermilionPass_Ready.rbxl'), 'rb').read()
    assert hashlib.sha256(data).hexdigest() == READY_SHA256
    out = bytearray(data[:32]); ncls = {}; script = None; info = {}
    DROP = {'SmoothGrid', 'PhysicsGrid'}
    inst = {}    # 类号 → (类名, 个数)
    for name, body in chunks(data):
        if name == b'INST':
            cid = struct.unpack_from('<I', body, 0)[0]; cn, q = rstr(body, 4)
            inst[cid] = (cn.decode(), struct.unpack_from('<I', body, q + 1)[0])
        if name == b'PROP':
            cid = struct.unpack_from('<I', body, 0)[0]; pn, q = rstr(body, 4); pn = pn.decode(); t = body[q]
            cn, n = inst[cid]
            if cn == 'Terrain' and pn in DROP: continue
            if cn == 'LocalScript' and pn == 'Source':
                assert n == 1
                script, _ = rstr(body, q + 1)
        put(out, name, body, 'lz4')
    open(os.path.join(d, 'codex_lz4.rbxl'), 'wb').write(out)
    assert script is not None
    open(os.path.join(d, 'VermilionDetail.orig.lua'), 'wb').write(script)
    open(os.path.join(d, 'VermilionDetail.lua'), 'w', encoding='utf-8', newline='\n').write(patch_script(script))
    print('codex_lz4.rbxl：%d → %d 字节（不带地形的两项）；VermilionDetail.lua：补丁 %d 处都打上了' % (len(data), len(out), len(PATCHES)))
    print('   类：' + '、'.join('%s × %d' % v for v in sorted(inst.values(), key=lambda v: -v[1])[:8]))
    if cache: split(d, cache)
    else: print('   没给缓存目录：房子的高精度模型不拆、电线杆不换（一座房子塌了会连着一片退回零件拼的；电线杆撞不倒）')

# ---- 高精度模型：按「一座房子一块」拆开；电线杆换成林子里的一种「树」
SEG = 172000          # codex 存长串的办法：超过这么长就分段（一个 Folder，里面 "1"、"2"……各一段）
POLE_PROTO = 31

# codex 的网格格式（VPM1，脚本里 meshDetail 读的）：头 48 字节——"VPM1"、外接盒中心 3 个 f32、大小 3 个 f32、顶点数 / 法线数 / 贴图坐标数 / 面数
#   4 个 u32、再一个脚本不读的 u32（片里就是面数）；然后顶点（f32 × 3，相对外接盒中心）、法线（i16 × 3）、贴图坐标（u16 × 2，÷ 65535）、
#   面（u16 × 10：三个顶点号、三个法线号、三个贴图坐标号、调色板号）。房子那些片（VPX）顶点是原大的（codex 的格）；
#   树、石头的原型（VPN）顶点放大了 32 倍存（头里的大小是真的；摆的时候零件的 Size 设成真的大小，网格跟着缩回去）
def vpm_decode(b):
    assert b[:4] == b'VPM1'
    cx, cy, cz, sx, sy, sz = struct.unpack_from('<6f', b, 4); nv, nn, nt, nf = struct.unpack_from('<4I', b, 28)
    assert len(b) == 48 + 12 * nv + 6 * nn + 4 * nt + 20 * nf
    off = 48
    V = np.frombuffer(b, '<f4', nv * 3, off).reshape(-1, 3).astype(np.float64); off += 12 * nv
    N = np.frombuffer(b, '<i2', nn * 3, off).reshape(-1, 3); off += 6 * nn
    T = np.frombuffer(b, '<u2', nt * 2, off).reshape(-1, 2); off += 4 * nt
    F = np.frombuffer(b, '<u2', nf * 10, off).reshape(-1, 10).astype(np.int64)
    c = np.array([cx, cy, cz], dtype=np.float64)
    # 顶点是相对外接盒中心存的（两边对称）：零件摆在中心上，不管引擎把网格的原点算在哪都对
    assert nv == 0 or np.abs(V.min(0) + V.max(0)).max() < 2e-3 * max(1.0, float(np.abs(V).max())), (V.min(0), V.max(0))
    ext = V.max(0) - V.min(0); k = float(np.median(ext / np.maximum(np.array([sx, sy, sz]), 1e-9))) if nv else 1.0
    return dict(c=c, V=V / k + c, N=N, T=T, F=F, k=k)

def vpm_encode(parts, k=1.0):
    """parts：[(顶点 (nv,3)（世界坐标 / 原型自己的坐标）, 法线 i16 (nn,3), 贴图坐标 u16 (nt,2), 面 (nf,10))…] 并成一块，只留用到的；
    k：顶点放大多少倍存（原型 32，片 1）"""
    Vs, Ns, Ts, Fs = [], [], [], []
    v0 = n0 = t0 = 0
    for V, N, T, F in parts:
        if len(F) == 0: continue
        uv, iv = np.unique(F[:, 0:3], return_inverse=True); un, in_ = np.unique(F[:, 3:6], return_inverse=True); ut, it = np.unique(F[:, 6:9], return_inverse=True)
        G = np.empty_like(F)
        G[:, 0:3] = iv.reshape(-1, 3) + v0; G[:, 3:6] = in_.reshape(-1, 3) + n0; G[:, 6:9] = it.reshape(-1, 3) + t0; G[:, 9] = F[:, 9]
        Vs.append(V[uv]); Ns.append(N[un]); Ts.append(T[ut]); Fs.append(G)
        v0 += len(uv); n0 += len(un); t0 += len(ut)
    V = np.concatenate(Vs); N = np.concatenate(Ns); T = np.concatenate(Ts); F = np.concatenate(Fs)
    assert len(V) <= 65536 and len(N) <= 65536 and len(T) <= 65536, (len(V), len(N), len(T))
    lo, hi = V.min(0), V.max(0)
    c = ((lo + hi) / 2).astype(np.float32); sz = (hi - lo).astype(np.float32)
    out = b'VPM1' + struct.pack('<6f', *c.tolist(), *sz.tolist()) + struct.pack('<5I', len(V), len(N), len(T), len(F), len(F))
    out += ((V - c.astype(np.float64)) * k).astype('<f4').tobytes() + N.astype('<i2').tobytes() + T.astype('<u2').tobytes() + F.astype('<u2').tobytes()
    assert len(out) == 48 + 12 * len(V) + 6 * len(N) + 4 * len(T) + 20 * len(F)
    return out, len(F)

def tri_comps(P):
    """按共用顶点分连通块（P：(n,3,3)）→ 每个三角形的块号"""
    Vq = np.round(P.reshape(-1, 3), 4)
    _, inv = np.unique(Vq, axis=0, return_inverse=True)
    inv = inv.reshape(-1, 3)
    parent = list(range(int(inv.max()) + 1))
    def find(a):
        while parent[a] != a:
            parent[a] = parent[parent[a]]; a = parent[a]
        return a
    for a, b, c in inv.tolist():
        ra, rb, rc = find(a), find(b), find(c)
        parent[rb] = ra; parent[rc] = ra
    lab = np.array([find(a) for a in inv[:, 0].tolist()])
    return np.unique(lab, return_inverse=True)[1]

def split(d, cache):
    import base64, re
    from scipy.spatial import cKDTree
    import rbxl_read
    R = rbxl_read.load(os.path.join(d, 'VermilionPass_Ready.rbxl'), lz4mod=lz4.block, zstdmod=zstandard)
    info = {}
    for cn, c in R.classes.items():
        names = c['props'].get('Name', (0, None))[1]
        for i, r in enumerate(c['refs'].tolist()): info[r] = (cn, names[i].decode('utf-8', 'replace') if names else cn, i)
    kids = collections.defaultdict(list)
    for ch, pa in R.parent.items(): kids[pa].append(ch)
    SV = R.classes['StringValue']['props']['Value'][1]
    def value(r): return SV[info[r][2]]
    def payload(r):
        if info[r][0] == 'StringValue': enc = value(r)
        else:
            segs = {int(info[k][1]): value(k) for k in kids[r]}
            enc = b''.join(segs[k] for k in sorted(segs))
        return zstandard.ZstdDecompressor().decompress(base64.b64decode(enc), max_output_size=1 << 30)
    src = [r for r, v in info.items() if v[1] == 'VP_Source'][0]
    top = {info[k][1]: k for k in kids[src]}
    assert ('VPN%04d' % POLE_PROTO) not in top and not any(n.startswith('VPB') for n in top), 'codex 的工程里已经有同名的值了'
    root = [r for r, v in info.items() if v[1] == 'VermilionPass' and v[0] == 'Model'][0]
    forest = [k for k in kids[root] if info[k][1] == 'Forest'][0]
    cells = {info[k][1]: k for k in kids[forest]}

    # 游戏这边的清单：第几件、叫什么、能不能炸塌（带 b）
    here = os.path.dirname(os.path.abspath(__file__))
    meta = open(os.path.join(here, '..', '..', 'src', 'ReplicatedStorage', 'VermilionMeta.lua'), encoding='utf-8').read()
    objs = [(m.group(1), m.group(2), 'b={' in m.group(3)) for m in re.finditer(r'\{n="([^"]*)",k="([^"]*)",(.*?)\n', meta)]
    st = json.load(open(os.path.join(cache, 'struct.json'))); A = np.load(os.path.join(cache, 'struct.npz'), allow_pickle=True)

    # codex 的每一片（1～3 是桥，不动；4～169 是房子那些）
    mesh = {}; cents = []; gchunk = []; gface = []
    for ci in range(1, 170):
        m = vpm_decode(payload(top['VPX%04d' % ci])); mesh[ci] = m
        assert abs(m['k'] - 1) < 1e-3, (ci, m['k'])
        cents.append(m['V'][m['F'][:, :3]].mean(1)); gchunk.append(np.full(len(m['F']), ci)); gface.append(np.arange(len(m['F'])))
    C = np.concatenate(cents); gchunk = np.concatenate(gchunk); gface = np.concatenate(gface)
    tree = cKDTree(C)
    owner = np.full(len(C), -1, dtype=np.int64)     # 缓存里第几件
    pole = np.full(len(C), -1, dtype=np.int64)      # 第几根电线杆（不是杆的 −1）
    poles = []                                      # { x, y, z0（Blender 的米）, yaw, faces（全局面号） }
    worst = 0.0
    for name, e in st.items():
        i = e['i']; P = A['P%d' % i].astype(np.float64); M = A['M%d' % i]
        cb = P.mean(1)
        dist, gid = tree.query(np.stack([cb[:, 0] * 3.2, cb[:, 2] * 3.2, -cb[:, 1] * 3.2], 1))
        worst = max(worst, float(dist.max()))
        if dist.max() > 0.02: raise SystemExit('%s：缓存里的三角形在 codex 的模型里找不到（最远 %.3f 格）——缓存和这份工程不是同一版？' % (name, dist.max()))
        owner[gid] = i
        if e['kind'] == 'road' and 'Wires' in name:
            slot = [mm.split('|')[0].strip() for mm in e['mats']]
            ti, oi, gi = slot.index('timber'), slot.index('oak'), slot.index('glass')
            It, Io, Ig = np.where(M == ti)[0], np.where(M == oi)[0], np.where(M == gi)[0]
            lt, lo, lg = tri_comps(P[It]), tri_comps(P[Io]), tri_comps(P[Ig])
            arms = [Io[lo == l] for l in np.unique(lo)]; glass = [Ig[lg == l] for l in np.unique(lg)]
            at = cKDTree(np.array([P[a].reshape(-1, 3)[:, :2].mean(0) for a in arms])); gt = cKDTree(np.array([P[g].reshape(-1, 3)[:, :2].mean(0) for g in glass]))
            used_a, used_g = set(), set()
            for l in np.unique(lt):
                sh = It[lt == l]; Q = P[sh].reshape(-1, 3); c = Q.mean(0)
                ai = at.query_ball_point(c[:2], 2.0); gi_ = gt.query_ball_point(c[:2], 2.6)
                assert len(sh) == 24 and len(ai) == 1 and len(gi_) == 3, (name, len(sh), len(ai), len(gi_))
                used_a.update(ai); used_g.update(gi_)
                arm = P[arms[ai[0]]].reshape(-1, 3)
                dd = arm[:, :2] - arm[:, :2].mean(0); w, v = np.linalg.eigh(dd.T @ dd)
                tris = np.concatenate([sh, arms[ai[0]]] + [glass[k] for k in gi_])
                assert len(tris) == 108
                k = len(poles)
                pole[gid[tris]] = k
                poles.append(dict(x=float(c[0]), y=float(c[1]), z0=float(Q[:, 2].min()), yaw=float(np.arctan2(v[1, 1], v[0, 1])), faces=gid[tris]))
            assert len(used_a) == len(arms) and len(used_g) == len(glass), (name, '有没跟着杆的横担 / 瓷瓶')
    # 重心一模一样的面（两面都画的薄片）：第二片没被认领，跟着同一处认领了的那一片
    un = np.where(owner < 0)[0]
    if len(un):
        cl = np.where(owner >= 0)[0]; dd, jj = cKDTree(C[cl]).query(C[un])
        ok = dd < 0.01
        owner[un[ok]] = owner[cl[jj[ok]]]; pole[un[ok]] = pole[cl[jj[ok]]]
    left = int((owner < 0).sum())
    print('   三角形 %d 个都对上了是哪件东西的（重心最多差 %.4f 格；%d 个没主的留在原来的片里）；电线杆 %d 根' % (len(C), worst, left, len(poles)))

    out = os.path.join(d, 'patch'); os.makedirs(out, exist_ok=True)
    for f in os.listdir(out):
        if f.endswith('.b64') or f in ('manifest.json', 'fields.tsv', 'poles.tsv'): os.remove(os.path.join(out, f))
    cctx = zstandard.ZstdCompressor(level=19)
    def write(name, raw):
        open(os.path.join(out, name + '.b64'), 'wb').write(base64.b64encode(cctx.compress(raw)))
    sets, removes, blds = [], [], {}
    # ① 能炸塌的房子：各成一块
    idx_of = {name: e['i'] for name, e in st.items()}
    gone = pole >= 0
    nb = 0; nbf = 0
    for oi, (name, kind, can) in enumerate(objs, 1):
        if not can: continue
        assert name in idx_of, name
        sel = np.where((owner == idx_of[name]) & (gchunk >= 4))[0]
        assert len(sel) > 0, name
        parts = []
        for ci in np.unique(gchunk[sel]):
            m = mesh[int(ci)]; parts.append((m['V'], m['N'], m['T'], m['F'][gface[sel[gchunk[sel] == ci]]]))
        raw, nf = vpm_encode(parts)
        key = 'VPB%04d' % oi
        write(key, raw); sets.append(key); blds[key] = name; gone[sel] = True; nb += 1; nbf += nf
    # ② 电线杆的原型：第一根，挪到自己的坐标（根在原点、横担沿 X、单位是米——画的时候 × 3.2 再转到位）
    p0 = poles[0]
    Am = np.array([[1.0, 0, 0], [0, 0, 1.0], [0, -1.0, 0]])            # Blender (x, y, z) → Roblox (x, z, −y)
    cz_, sz_ = np.cos(-p0['yaw']), np.sin(-p0['yaw'])
    Mrot = Am @ np.array([[cz_, -sz_, 0], [sz_, cz_, 0], [0, 0, 1.0]]) @ Am.T
    base = np.array([p0['x'] * 3.2, p0['z0'] * 3.2, -p0['y'] * 3.2])
    parts = []
    for ci in np.unique(gchunk[p0['faces']]):
        m = mesh[int(ci)]
        Vl = ((m['V'] - base) / 3.2) @ Mrot.T
        Nl = np.clip(np.round(m['N'].astype(np.float64) @ Mrot.T), -32767, 32767).astype(np.int16)
        parts.append((Vl, Nl, m['T'], m['F'][gface[p0['faces'][gchunk[p0['faces']] == ci]]]))
    kp = vpm_decode(payload(top['VPN0001']))['k']
    assert abs(kp - 32) < 0.01, kp
    raw, nf = vpm_encode(parts, k=32.0)
    assert nf == 108
    key = 'VPN%04d' % POLE_PROTO
    write(key, raw); sets.append(key)
    psize = struct.unpack_from('<6f', raw, 4)
    # ③ 原来的片：去掉拆走的；空了的整片不要
    kept = 0; changed = 0
    for ci in range(4, 170):
        g = np.where(gchunk == ci)[0]
        keep = ~gone[g]
        if keep.all(): kept += int(keep.sum()); continue
        key = 'VPX%04d' % ci; changed += 1
        if not keep.any(): removes.append(key); continue
        m = mesh[ci]
        raw, nf = vpm_encode([(m['V'], m['N'], m['T'], m['F'][gface[g[keep]]])])
        write(key, raw); sets.append(key); kept += nf
    total = int((gchunk >= 4).sum())
    assert kept + nbf + 108 * len(poles) == total, (kept, nbf, len(poles), total)
    print('   房子 %d 座各成一块（%d 个三角形）；片改了 %d 片、空了去掉 %d 片，还剩 %d 个三角形；电线杆 %d 根 × 108 个三角形换成原型（%.2f × %.2f × %.2f 米）'
          % (nb, nbf, changed, len(removes), kept, len(poles), psize[3], psize[4], psize[5]))
    # ④ 各格的 Field：追加电线杆（原型号、位置（Blender 的米）、缩放 1、绕竖轴转 yaw）
    add = collections.defaultdict(list)
    with open(os.path.join(out, 'poles.tsv'), 'w', encoding='utf-8', newline='\n') as f:
        for p in poles:
            cell = '%d_%d' % (int(np.floor(p['x'] * 3.2 / 400)), int(np.floor(p['y'] * 3.2 / 400)))
            add[cell].append(struct.pack('<B9f', POLE_PROTO, p['x'], p['y'], p['z0'], 1.0, 1.0, 1.0, 0.0, 0.0, p['yaw']))
            f.write('%.4f\t%.4f\t%.4f\t%.5f\t%s\n' % (p['x'] * 3.2, p['z0'] * 3.2, -p['y'] * 3.2, p['yaw'], cell))
    newcells = 0
    with open(os.path.join(out, 'fields.tsv'), 'w', encoding='utf-8', newline='\n') as f:
        for cell, recs in sorted(add.items()):
            raw = b''
            if cell in cells:
                fv = [k for k in kids[cells[cell]] if info[k][0] == 'StringValue' and info[k][1] == 'Field']
                if fv: raw = base64.b64decode(value(fv[0]))
            else: newcells += 1
            assert len(raw) % 37 == 0
            f.write('%s\t%s\n' % (cell, base64.b64encode(raw + b''.join(recs)).decode()))
    # ⑤ 小地图用的那张地表图（用户 12-19「小地图你直接用这个就行」；缓存里的 img_ground.png，4096²，正好盖谷地 ±5600）：缩到 1024²、
    #    切成 4 × 4 张 256² 的 RGBA 存进 VP_Source.Minimap（存法同别的值）。Studio 里游戏拿它直接画小地图（EditableImage），不用导入；
    #    上线的游戏里 EditableImage 画不出来（要另开权限），那边照旧要导入 models/vermilion/vermilion_map.glb
    mm = os.path.join(cache, 'img_ground.png')
    if os.path.isfile(mm):
        from PIL import Image
        Image.MAX_IMAGE_PIXELS = None
        im = Image.open(mm).convert('RGBA')
        assert im.size == (4096, 4096), im.size
        N, PX = 4, 256
        im = im.resize((N * PX, N * PX), Image.LANCZOS)
        a = np.asarray(im, dtype=np.uint8)
        raw = b'VPMM' + struct.pack('<HH', N, PX)
        for r in range(N):
            for c in range(N): raw += a[r * PX:(r + 1) * PX, c * PX:(c + 1) * PX].tobytes()
        assert len(raw) == 8 + N * N * PX * PX * 4
        write('Minimap', raw); sets.append('Minimap')
        print('   小地图：地表图缩到 %d² 存进 VP_Source.Minimap（%.1f MB）' % (N * PX, os.path.getsize(os.path.join(out, 'Minimap.b64')) / 1e6))
    else:
        print('   缓存里没有 img_ground.png：不带小地图的图（要导入 models/vermilion/vermilion_map.glb 才有）')
    json.dump({'seg': SEG, 'set': sets, 'remove': removes, 'buildings': blds, 'poles': len(poles), 'pole_proto': POLE_PROTO, 'cells': len(add), 'new_cells': newcells},
              open(os.path.join(out, 'manifest.json'), 'w', encoding='utf-8'), ensure_ascii=False, indent=0)
    size = sum(os.path.getsize(os.path.join(out, f)) for f in os.listdir(out))
    print('   patch/：%d 个值要换 / 新加、%d 个去掉；%d 格的 Field 追加了电线杆（其中 %d 格原来没有林子模型）；共 %.1f MB' % (len(sets), len(removes), len(add), newcells, size / 1e6))

def simdata(d):
    """给 tools/vermilion/sim_detail.luau（离线把 codex 那段脚本跑一遍）用：VP_Source 里每个值解压后的内容写进 <目录>/sim.bin——
    Lune 0.8.9 解不了 zstd，模拟时照「压缩内容的长度 + 头 16 字节 + 尾 16 字节（十六进制）」这个键来取。
    一个文件装全部（"VPSD"、条数，然后每条：键长 u16、键、内容长 u32、内容）：这个 Lune 连着读上千个小文件隔三差五会卡死"""
    import base64, rbxl_read
    R = rbxl_read.load(os.path.join(d, 'VermilionPass_Ready.rbxl'), lz4mod=lz4.block, zstdmod=zstandard)
    info = {}
    for cn, c in R.classes.items():
        names = c['props'].get('Name', (0, None))[1]
        for i, r in enumerate(c['refs'].tolist()): info[r] = (cn, names[i].decode('utf-8', 'replace') if names else cn, i)
    kids = collections.defaultdict(list)
    for ch, pa in R.parent.items(): kids[pa].append(ch)
    SV = R.classes['StringValue']['props']['Value'][1]
    src = [r for r, v in info.items() if v[1] == 'VP_Source'][0]
    items = {}
    def put_raw(enc):
        raw = base64.b64decode(enc)
        if raw[:4] != b'\x28\xb5\x2f\xfd': return
        items['%d_%s%s' % (len(raw), raw[:16].hex(), raw[-16:].hex())] = zstandard.ZstdDecompressor().decompress(raw, max_output_size=1 << 30)
    def walk(r):
        cn = info[r][0]
        if cn == 'StringValue': put_raw(SV[info[r][2]])
        else:
            ks = kids[r]
            if ks and all(info[k][0] == 'StringValue' and info[k][1].isdigit() for k in ks):
                segs = {int(info[k][1]): SV[info[k][2]] for k in ks}
                put_raw(b''.join(segs[k] for k in sorted(segs)))
            else:
                for k in ks: walk(k)
    walk(src)
    pd = os.path.join(d, 'patch')
    if os.path.isdir(pd):
        for f in sorted(os.listdir(pd)):
            if f.endswith('.b64'): put_raw(open(os.path.join(pd, f), 'rb').read())
    with open(os.path.join(d, 'sim.bin'), 'wb') as f:
        f.write(b'VPSD' + struct.pack('<I', len(items)))
        for k, body in items.items():
            kb = k.encode()
            f.write(struct.pack('<H', len(kb)) + kb + struct.pack('<I', len(body)) + body)
    print('sim.bin：%d 个值解压好了，共 %.0f MB' % (len(items), sum(len(b) for b in items.values()) / 1e6))

def pack(src, dst):
    data = open(src, 'rb').read()
    out = bytearray(data[:32]); n = 0
    for name, body in chunks(data):
        put(out, name, body, 'zstd' if len(body) >= 4096 else 'lz4'); n += 1
    open(dst, 'wb').write(out)
    print('%s：%d → %d 字节（%d 块）' % (os.path.basename(dst), len(data), len(out), n))

def unpack(src, dst):
    """反过来：zstd 的块改成 LZ4（Lune 的 rbx-dom 不认 zstd），给 tools/reswap.luau 换脚本用"""
    data = open(src, 'rb').read()
    out = bytearray(data[:32]); n = 0
    for name, body in chunks(data):
        comp = lz4.block.compress(body, store_size=False) if len(body) > 64 else body
        if len(comp) >= len(body): out += name + struct.pack('<III', 0, len(body), 0) + body
        else: out += name + struct.pack('<III', len(comp), len(body), 0) + comp
        n += 1
    open(dst, 'wb').write(out)
    print('%s：%d → %d 字节（%d 块）' % (os.path.basename(dst), len(data), len(out), n))

if __name__ == '__main__':
    sys.path.insert(0, sys.argv[1]); sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import zstandard, lz4.block
    import numpy as np
    cmd = sys.argv[2]
    if cmd == 'fetch': fetch(sys.argv[3], sys.argv[4])
    elif cmd == 'prepare': prepare(sys.argv[3], sys.argv[4] if len(sys.argv) > 4 else None)
    elif cmd == 'pack': pack(sys.argv[3], sys.argv[4])
    elif cmd == 'unpack': unpack(sys.argv[3], sys.argv[4])
    elif cmd == 'simdata': simdata(sys.argv[3])
    else: raise SystemExit('fetch / prepare / pack / unpack / simdata')
