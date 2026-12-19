# 《赤桥雪谷》：直接沿用 codex 做的 Roblox 工程（12-19 用户「codex 直接做了一个 roblox 版本的，你直接沿用那个吧」）。
#   codex 在 claude/keen-heisenberg-6zzaoc 分支的 maps/VermilionPass/Roblox/ 下放了 VermilionPass_Ready.rbxl 的 12 个分卷
#   （地形 + 45.7 万个零件拼的房子、桥、树、石头、远山 + 内嵌的高精度模型 + 一段进游戏以后把高精度模型换上去的客户端脚本）。
#   这个工具只做三件事（都只读 / 改写数据，不执行工程里的任何脚本）：
#     python3 -I tools/vermilion/codex_place.py <pylib> fetch <git 引用> <目录>
#         从 git 里取 12 个分卷，拼回 VermilionPass_Ready.rbxl，核对 SHA-256（codex 在 README 里写的那个）
#     python3 -I tools/vermilion/codex_place.py <pylib> prepare <目录>
#         出 <目录>/codex_lz4.rbxl：zstd 压的块改成 LZ4（Lune 0.8.9 的 rbx-dom 不认 zstd 的块；内容不变），
#           地形的 SmoothGrid / PhysicsGrid 两项不带（游戏的地形是按 1 米 = 2.8 格自己写的，见下）
#         出 <目录>/VermilionDetail.lua：codex 那段客户端脚本打过补丁的源码（tools/build.luau 换上它）
#         出 <目录>/codex_info.json：codex 的光照、水面、地形颜色（对照用）
#     python3 -I tools/vermilion/codex_place.py <pylib> pack <in.rbxl> <out.rbxl>
#         把 Lune 写出来的地点文件里大的块改成 zstd 压（Studio 认；文件小三四成）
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
--     （游戏照帧率自己调，0.2～1.5，默认 1）
if workspace:GetAttribute("VpDetailOff") == true then return end
local VPK = 0.875
local function vpQ() return math.clamp(tonumber(workspace:GetAttribute("VpDetailK")) or 1, 0.2, 1.5) end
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

def prepare(d):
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

def pack(src, dst):
    data = open(src, 'rb').read()
    out = bytearray(data[:32]); n = 0
    for name, body in chunks(data):
        put(out, name, body, 'zstd' if len(body) >= 4096 else 'lz4'); n += 1
    open(dst, 'wb').write(out)
    print('%s：%d → %d 字节（%d 块）' % (os.path.basename(dst), len(data), len(out), n))

if __name__ == '__main__':
    sys.path.insert(0, sys.argv[1])
    import zstandard, lz4.block
    cmd = sys.argv[2]
    if cmd == 'fetch': fetch(sys.argv[3], sys.argv[4])
    elif cmd == 'prepare': prepare(sys.argv[3])
    elif cmd == 'pack': pack(sys.argv[3], sys.argv[4])
    else: raise SystemExit('fetch / prepare / pack')
