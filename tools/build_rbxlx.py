#!/usr/bin/env python3
# 把 src/ 拼成 RobloxTotalBattlefield.rbxlx（和 tools/build.luau 一样的结果，不用装 Lune）：
#   目录 = Folder；X.lua = ModuleScript；X.server.lua = Script；X.client.lua = LocalScript；
#   目录里有 init.server.lua / init.client.lua / init.lua 时，这个目录本身就是那个脚本，其余文件是它的子模块
# 用法（仓库根目录）：python3 tools/build_rbxlx.py [输出文件，默认 RobloxTotalBattlefield.rbxlx] [art]
#   art：再出一份带真模型的 RobloxTotalBattlefield.rbxl（models/art/*.art 放进 ServerStorage.Art，Main/ArtServe.lua 按需发给客户端现场装配；
#        二进制的，文字版要大一倍多）——给用户的是这一份。用 tools/x2b 转（Rust，第一次要编一分多钟）；大，不进 git
import os
import sys
from xml.sax.saxutils import escape

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ART = 'art' in sys.argv[1:]
args = [a for a in sys.argv[1:] if a != 'art']
out = args[0] if args else os.path.join(ROOT, 'RobloxTotalBattlefield.rbxlx')
SRC = os.path.join(ROOT, 'src')
count = {'Script': 0, 'LocalScript': 0, 'ModuleScript': 0, 'Folder': 0}
ref = [0]


def kind_of(name):
    if name.endswith('.server.lua'):
        return 'Script', name[:-len('.server.lua')]
    if name.endswith('.client.lua'):
        return 'LocalScript', name[:-len('.client.lua')]
    if name.endswith('.lua'):
        return 'ModuleScript', name[:-len('.lua')]
    return None, None


def cdata(s):
    # 源码里万一有 ]]>：拆成两段 CDATA
    return '<![CDATA[' + s.replace(']]>', ']]]]><![CDATA[>') + ']]>'


class Item:
    def __init__(self, cls, name, source=None, props=None):
        self.cls, self.name, self.source, self.props, self.kids = cls, name, source, props or [], []

    def find(self, name):
        for k in self.kids:
            if k.name == name:
                return k
        return None

    def xml(self, ind):
        ref[0] += 1
        p = '  ' * ind
        lines = [f'{p}<Item class="{self.cls}" referent="{ref[0]}">', f'{p}  <Properties>', f'{p}    <string name="Name">{escape(self.name)}</string>']
        if self.source is not None:
            lines.append(f'{p}    <ProtectedString name="Source">{cdata(self.source)}</ProtectedString>')
        for t, n, v in self.props:
            lines.append(f'{p}    <{t} name="{n}">{v}</{t}>')
        lines.append(f'{p}  </Properties>')
        for k in self.kids:
            lines.append(k.xml(ind + 1))
        lines.append(f'{p}</Item>')
        return '\n'.join(lines)


# 构建标记（同 tools/build.luau；用户 11-22：不知道新脚本换没换上）：Config.lua 里的 Config.Build = "dev" 换成「月-日 时:分 提交号」，
#   只改打出来的包，不改源文件（主菜单右下、开服时的输出窗口都写着）
def _stamp():
    import subprocess, time
    st = time.strftime('%m-%d %H:%M')
    try:
        h = subprocess.run(['git', 'rev-parse', '--short', 'HEAD'], cwd=ROOT, capture_output=True, text=True, timeout=10)
        if h.returncode == 0 and h.stdout.strip():
            st += ' ' + h.stdout.strip()
    except Exception:
        pass
    return st
STAMP = _stamp()


def read(path):
    with open(path, encoding='utf-8') as f:
        src = f.read()
    if path.replace(os.sep, '/').endswith('ReplicatedStorage/Config.lua'):
        src = src.replace('Config.Build = "dev"', 'Config.Build = "' + STAMP + '"', 1)
    return src


def build(d, parent):
    for name in sorted(os.listdir(d)):
        path = os.path.join(d, name)
        if os.path.isdir(path):
            inst = None
            for init in ('init.server.lua', 'init.client.lua', 'init.lua'):
                if os.path.isfile(os.path.join(path, init)):
                    cls, _ = kind_of(init)
                    inst = Item(cls, name, read(os.path.join(path, init)))
                    count[cls] += 1
                    break
            if inst is None:
                # StarterPlayer 下面这两个是专门的类（普通 Folder 里的脚本不会复制给玩家）
                special = name in ('StarterPlayerScripts', 'StarterCharacterScripts') and parent.cls == 'StarterPlayer'
                inst = parent.find(name)
                if inst is None:
                    inst = Item(name if special else 'Folder', name)
                    if not special:
                        count['Folder'] += 1
                    parent.kids.append(inst)
            elif inst not in parent.kids:
                parent.kids.append(inst)
            build(path, inst)
        elif not name.startswith('init.'):
            cls, base = kind_of(name)
            if cls:
                parent.kids.append(Item(cls, base, read(path)))
                count[cls] += 1


services = []
for svc in sorted(os.listdir(SRC)):
    it = Item(svc, svc)
    build(os.path.join(SRC, svc), it)
    services.append(it)
by = {s.name: s for s in services}
# 不是脚本的东西：放导入模型的文件夹、流式加载、光照（Future 只能写进地图文件）
rs = by.setdefault('ReplicatedStorage', Item('ReplicatedStorage', 'ReplicatedStorage'))
if rs not in services:
    services.append(rs)
for f in ('UnitModels',):
    if not rs.find(f):
        rs.kids.append(Item('Folder', f))
# 流式加载（用户 11-24 晚「streaming 优化」）：客户端只收身边一片的地图零件和地形（远处的地形照样画得出来，低细节）——大地图进服快、省内存。
#   这几个 Workspace 属性脚本改不了，只能写进地点文件；同 tools/build.luau。客户端的配套见 Client/Stream.lua（远处的射线按地形高度算），
#   服务器把实体代理、玩家角色、舰队、据点设成 Persistent（Ents.lua、Round.lua、World.lua），出生到远处先预加载（RequestStreamAroundAsync）。
#   最小半径 512 格（约 180 米：脚下一定在）、目标半径 4096 格（约 1.5 公里：坦克的瞄准射线、步兵视野都在里面）；
#   ModelStreamingBehavior = Improved（2）；StreamOutBehavior = LowMemory（1）：只在内存紧的时候才把最小半径外的卸掉——
#     电脑上看过的房子一直留着（用户 11-22 要视野无限远；Opportunistic 内存够也会把目标半径外的卸掉，远处的房子一转头就没了），手机内存紧了才卸；
#   StreamingIntegrityMode = Disabled（1）：不暂停等加载——飞机一秒飞上千格，暂停会一直卡住；车、飞机贴地按 Map.height 算，不靠加载进来的地形
# 11-29 用户「能不能不做流式优化」：StreamingEnabled 关掉过；12-01 用户「把流逝加载开开 然后范围调大」：重新打开，
#   最小半径 2048 格、目标半径 8192 格，出了目标半径的就卸（StreamOutBehavior = Opportunistic（2）；同 tools/build.luau）
# 12-02（用户「目前要么就是游戏卡 要么就是开飞机我会看见地图区块没加载出来」「保留画质 做优化」；12-01 要过「把流逝加载开开 然后范围调大 我需要平滑的streaming」）：
#   开着，但改成只在内存紧的时候才卸（StreamOutBehavior = LowMemory（1）：原来 Opportunistic，出了目标半径就卸——飞机一秒上千格，
#   体素一块块送来又卸掉，没送到的地方露窟窿，一直送、一直卸在 Studio 里一直卡）；目标半径 8192 → 16384 格（从交战区中间看整片体素都在里面）。
#   没送到的块客户端按远处地形的真高度垫着（Client/HoggarFar.lua voxProbe），不露窟窿；内存紧了 Roblox 照样能卸远处的（12-02 凌晨用户截图内存 6.4 GB）
ws_item = Item('Workspace', 'Workspace', props=[('bool', 'StreamingEnabled', 'true'), ('int', 'StreamingMinRadius', '2048'),
                                                ('int', 'StreamingTargetRadius', '16384'), ('token', 'ModelStreamingBehavior', '2'),
                                                ('token', 'StreamOutBehavior', '1'), ('token', 'StreamingIntegrityMode', '1')])
# 地形（同 tools/build.luau）：SmoothVoxelsUpgraded 一定要写成 false——Roblox 员工在论坛说这是没做完的功能，开着时 WriteVoxels / FillBlock
#   这些地形操作慢几千到几万倍（11-24 沙海卡在「正在生成地图」就是它）；地点文件里不写，Studio 新建的地形按它自己的默认值（会开着）。
#   12-02 用户截图（第四十七包起：帧率 1、服务器 812 毫秒一帧、后台写地形已经降到每帧 1 份）：这个 Python 打包脚本原来没写 Terrain 这一项——
#   第三十七包是 Lune 打的（有），第三十八包起用这个脚本打的都没有。Decoration、GrassLength 同 build.luau
ws_item.kids.append(Item('Terrain', 'Terrain', props=[('bool', 'Decoration', 'true'), ('float', 'GrassLength', '1'),
                                                      ('bool', 'SmoothVoxelsUpgraded', 'false')]))
services.append(ws_item)
# 同 tools/build.luau：阿哈加尔白天（LightLooks.HOGGAR.day、钟点 Config.DayNight.lockDayMap，12-27 照微电影重配；开服时 World.lighting 还会再设一遍）；新版光照 LightingStyle = Realistic（0）、PrioritizeLightingQuality = false
#   （画质档往下降时先保视野距离：用户要视野无限远、M3 上丝滑；游戏脚本写不了这两项，只能写进地点文件）。Technology（弃用）不再写：
#   原来的 Future（4）读进来对成 Realistic + true，会把 false 盖回去
def rgb(red, green, blue):
    return f'<R>{red/255}</R><G>{green/255}</G><B>{blue/255}</B>'


# 12-28 第一百零九包：换成 LightLooks.HOGGAR.day 那一组（真机截图量过），加上官方的渐变天空盒和大气——没开始运行、在编辑状态下看也是这个样子
sky_id = lambda i: f'<url>rbxassetid://{i}</url>'
services.append(Item('Lighting', 'Lighting', props=[
    ('float', 'Brightness', '3'), ('float', 'ClockTime', '8'), ('string', 'TimeOfDay', '08:00:00'),
    ('float', 'EnvironmentDiffuseScale', '0.28'), ('float', 'EnvironmentSpecularScale', '0.32'),
    ('float', 'ExposureCompensation', '-0.08'), ('float', 'ShadowSoftness', '0.16'), ('float', 'GeographicLatitude', '-3'),
    ('Color3', 'Ambient', rgb(46, 45, 47)), ('Color3', 'OutdoorAmbient', rgb(143, 144, 147)),
    ('Color3', 'ColorShift_Top', rgb(255, 228, 190)), ('Color3', 'ColorShift_Bottom', rgb(112, 92, 72)),
    ('Color3', 'FogColor', rgb(209, 200, 186)), ('float', 'FogStart', '500'), ('float', 'FogEnd', '34000'),
    ('bool', 'GlobalShadows', 'true'), ('token', 'LightingStyle', '0'), ('bool', 'PrioritizeLightingQuality', 'false')]))
services[-1].kids.append(Item('Sky', 'Sky', props=[('Content', 'Skybox' + k, sky_id(6444884337)) for k in ('Bk', 'Ft', 'Lf', 'Rt')] + [
    ('Content', 'SkyboxUp', sky_id(6412503613)), ('Content', 'SkyboxDn', sky_id(6444884785)), ('float', 'SunAngularSize', '11')]))
services[-1].kids.append(Item('Atmosphere', 'Atmosphere', props=[('float', 'Density', '0.125'), ('float', 'Offset', '0.1'), ('float', 'Haze', '1.75'),
    ('float', 'Glare', '0.36'), ('Color3', 'Color', rgb(214, 201, 181)), ('Color3', 'Decay', rgb(150, 144, 136))]))
# 新版（2022）材质（同 tools/build.luau 的说明：没写就是旧版材质，体素地形的自定义沙色发白、和外面零件拼的地形对不上）
services.append(Item('MaterialService', 'MaterialService', props=[('bool', 'Use2022MaterialsXml', 'true')]))
# 用户以前「导入 3D」传上去的原模型：编号从他带模型的地点文件里抄出来（tools/models/imported.py → models/imported_ids.json），照原样写进来
def imported_models():
    import json
    path = os.path.join(ROOT, 'models', 'imported_ids.json')
    if not os.path.isfile(path):
        return None
    tab = json.load(open(path, encoding='utf-8'))
    url = lambda i: f'<url>rbxassetid://{i}</url>'
    v3 = lambda v: ''.join(f'<{a}>{x}</{a}>' for a, x in zip('XYZ', v))
    tags = ('X', 'Y', 'Z', 'R00', 'R01', 'R02', 'R10', 'R11', 'R12', 'R20', 'R21', 'R22')
    top = Item('Folder', 'ImportedModels')
    for name, q in tab.items():
        r, g, b = q['col']
        it = Item('MeshPart', name, props=[
            ('bool', 'Anchored', 'true'), ('bool', 'CanCollide', 'false'), ('bool', 'CanQuery', 'false'), ('bool', 'CanTouch', 'false'),
            ('CoordinateFrame', 'CFrame', ''.join(f'<{a}>{x}</{a}>' for a, x in zip(tags, q['cf']))),
            ('Color3uint8', 'Color3uint8', str(0xFF000000 | r << 16 | g << 8 | b)), ('token', 'Material', str(q['mat'])), ('float', 'Transparency', str(q['tr'])),
            ('bool', 'DoubleSided', 'true' if q['ds'] else 'false'), ('Content', 'MeshId', url(q['mesh'])), ('Vector3', 'InitialSize', v3(q['init'])), ('Vector3', 'size', v3(q['size'])),
            ('token', 'RenderFidelity', str(q['rf'])), ('token', 'CollisionFidelity', '2')] + ([('Content', 'TextureID', url(q['tex']))] if q['tex'] else []))
        if 'sa' in q:
            maps = (('c', 'ColorMap'), ('n', 'NormalMap'), ('r', 'RoughnessMap'), ('m', 'MetalnessMap'))
            it.kids.append(Item('SurfaceAppearance', 'SurfaceAppearance', props=[('token', 'AlphaMode', str(q['sa'].get('a', 0)))] + [('Content', n, url(q['sa'][k])) for k, n in maps if q['sa'].get(k)]))
        top.kids.append(it)
    print(f'以前导入过的原模型：{len(top.kids)} 块')
    return top


# 微电影质感的原模型（12-27 用户「以及你做的载具和飞机的质感」）：tools/models/filmtex.py 烘贴图、cloudup.py 传到用户自己的 Roblox 账号，编号记在 models/film_ids.json。
#   这里照编号写成零件：ServerStorage.ImportedModels.V_<键> / A_<键> 里一块块的 MeshPart + SurfaceAppearance，名字和手动导入的一样——
#   开服时 Main/Imports.lua 照旧收进 ReplicatedStorage.Imported，打开地点文件就有真模型，不用再「导入 3D」。
#   换涂装的（攻击-11、攻击-2、直-20 借 X-47B、MQ-9、UH-60 的外形）只有一套贴图：ImportedModels.Skins.<型号>
def film_models():
    import json
    path = os.path.join(ROOT, 'models', 'film_ids.json')
    if not os.path.isfile(path):
        return None
    tab = json.load(open(path, encoding='utf-8'))['m']
    url = lambda i: f'<url>rbxassetid://{i}</url>'
    v3 = lambda v: ''.join(f'<{a}>{x}</{a}>' for a, x in zip('XYZ', v))
    maps = (('c.jpg', 'ColorMap'), ('n.jpg', 'NormalMap'), ('r.jpg', 'RoughnessMap'), ('m.jpg', 'MetalnessMap'))

    def skin(e, name='SurfaceAppearance'):
        return Item('SurfaceAppearance', name, props=[('token', 'AlphaMode', '0')] + [('Content', n, url(e[f]['id'])) for f, n in maps if f in e])
    top, skins, n = Item('Folder', 'ImportedModels'), Item('Folder', 'Skins'), 0
    for k in sorted(tab):
        e = tab[k]
        if 'c.jpg' not in e and any(q.get('t') for q in (e.get('parts') or {'': {'t': 1}}).values()):
            continue      # 贴图还没传好
        kind, key = k.split('/')
        if 'parts' not in e:
            if 'model.glb' not in e:
                skins.kids.append(skin(e, key))
            continue
        box = Item('Folder', ('V_' if kind == 'veh' else 'A_') + key)
        for name in sorted(e['parts']):
            q = e['parts'][name]
            r, g, b = q['c']
            far = q.get('k') or name.split('__')[1].startswith('W')   # 履带、车轮离远了让 Roblox 自己减面；车体、炮塔、机身一直用原网格（开镜放大也看得清）
            it = Item('MeshPart', name, props=[
                ('bool', 'Anchored', 'true'), ('bool', 'CanCollide', 'false'), ('bool', 'CanQuery', 'false'), ('bool', 'CanTouch', 'false'),
                ('CoordinateFrame', 'CFrame', v3(q['cf']) + '<R00>1</R00><R01>0</R01><R02>0</R02><R10>0</R10><R11>1</R11><R12>0</R12><R20>0</R20><R21>0</R21><R22>1</R22>'),
                ('Color3uint8', 'Color3uint8', str(0xFF000000 | r << 16 | g << 8 | b)), ('token', 'Material', str(q.get('mat', 816))),
                ('Content', 'MeshId', url(q['mesh'])), ('Vector3', 'InitialSize', v3(q['init'])), ('Vector3', 'size', v3(q['init'])),
                ('token', 'RenderFidelity', '0' if far else '1'), ('token', 'CollisionFidelity', '2')])
            if q.get('t'):
                it.kids.append(skin(e))
            box.kids.append(it)
            n += 1
        top.kids.append(box)
    if skins.kids:
        top.kids.append(skins)
    print(f'微电影质感的原模型：{len(top.kids) - bool(skins.kids)} 种 {n} 块，换涂装 {len(skins.kids)} 套')
    return top


film, old = film_models(), imported_models()
if old and film:   # 同一型号有影片质感那份的用影片那份
    have = {k.name for k in film.kids}
    old.kids = [k for k in old.kids if k.name.split('__')[0] not in have] + film.kids
film = old or film
if film:
    sst = by.get('ServerStorage')
    if sst is None:
        sst = Item('ServerStorage', 'ServerStorage')
        services.append(sst)
    sst.kids.append(film)
# 导入过一次的原模型（models/imported/*.rbxm）：tools/build.luau 会塞进 ServerStorage.ImportedModels；这里读不了二进制 rbxm，有的话提示用 Lune 打包
imp_dir = os.path.join(ROOT, 'models', 'imported')
if os.path.isdir(imp_dir) and any(n.endswith(('.rbxm', '.rbxmx')) for n in os.listdir(imp_dir)):
    print('注意：models/imported 里有导入过的原模型，这个脚本带不上——用 lune run tools/build.luau 打包')
body = '\n'.join(s.xml(1) for s in services)
with open(out, 'w', encoding='utf-8', newline='\n') as f:
    f.write('<roblox version="4">\n' + body + '\n</roblox>\n')
print(f"写好了 {os.path.relpath(out, ROOT)}：Script {count['Script']}、LocalScript {count['LocalScript']}、ModuleScript {count['ModuleScript']}、Folder {count['Folder']}")

# 带真模型的那一份
if ART:
    import base64, subprocess, tempfile
    d = os.path.join(ROOT, 'models', 'art')
    box, total = Item('Folder', 'Art'), 0
    fx = os.path.join(ROOT, 'models', 'fx')      # 体积烟火的连续帧（SimFx.lua）
    todo = [(os.path.join(d, n), n[:-4]) for n in sorted(os.listdir(d)) if n.endswith('.art')]
    todo += [(os.path.join(fx, n), 'fx_' + n[:-3]) for n in sorted(os.listdir(fx)) if n.endswith('.fx')] if os.path.isdir(fx) else []
    for path, key in todo:
        b = open(path, 'rb').read()
        t, f = base64.b64encode(b).decode(), Item('Folder', key)
        for i in range(0, len(t), 190000):      # StringValue 一个最多二十万字
            f.kids.append(Item('StringValue', str(i // 190000 + 1), props=[('string', 'Value', t[i:i + 190000])]))
        box.kids.append(f)
        total += len(b)
    sst = by.get('ServerStorage') or next((s for s in services if s.name == 'ServerStorage'), None)
    if sst is None:
        sst = Item('ServerStorage', 'ServerStorage')
        services.append(sst)
    sst.kids.append(box)
    ref[0] = 0
    big = os.path.splitext(os.path.abspath(out))[0] + '.rbxl'
    env = dict(os.environ)
    env.setdefault('CARGO_TARGET_DIR', os.path.join(ROOT, 'tools', 'x2b', 'target'))
    exe = os.path.join(env['CARGO_TARGET_DIR'], 'release', 'x2b')
    if not os.path.isfile(exe):
        subprocess.run(['cargo', 'build', '--release', '--manifest-path', os.path.join(ROOT, 'tools', 'x2b', 'Cargo.toml')], check=True, env=env)
    with tempfile.TemporaryDirectory() as tmp:
        x = os.path.join(tmp, 'p.rbxlx')
        with open(x, 'w', encoding='utf-8', newline='\n') as f:
            f.write('<roblox version="4">\n' + '\n'.join(s.xml(1) for s in services) + '\n</roblox>\n')
        subprocess.run([exe, x, big], check=True)
    try:
        sys.path.insert(0, os.path.join(ROOT, 'tools')); import rbxl_repack
        print('无损重压：%.1f MB → %.1f MB' % tuple(v / 1e6 for v in rbxl_repack.repack(big)))
    except ImportError:
        print('（没装 zstandard：跳过无损重压，文件会大两三 MB）')
    print(f'写好了 {os.path.relpath(big, ROOT)}：带 {len(box.kids)} 个包（真模型、体积烟火，{total / 1e6:.0f} MB）')

# 只换脚本的更新包（同 tools/build.luau）：ScriptsUpdate.rbxmx，一个 ScriptsUpdate 文件夹，里面按服务分好
#   ReplicatedStorage / ServerScriptService / StarterPlayerScripts 三个子文件夹，装着 src/ 里全部脚本；用户在自己导入过模型的地点里
#   「从文件插入」它，再在命令栏粘一行（docs/import_guide.txt「三、只换脚本」）：同名的旧脚本删掉、新的放进去，模型和地图不动
count0 = dict(count)
ref[0] = -1
pack = Item('Folder', 'ScriptsUpdate')
for svc in sorted(os.listdir(SRC)):
    if svc == 'StarterPlayer':
        f = Item('Folder', 'StarterPlayerScripts')
        build(os.path.join(SRC, 'StarterPlayer', 'StarterPlayerScripts'), f)
    else:
        f = Item('Folder', svc)
        build(os.path.join(SRC, svc), f)
    pack.kids.append(f)
count = count0
pack_out = os.path.join(os.path.dirname(os.path.abspath(out)), 'ScriptsUpdate.rbxmx')
with open(pack_out, 'w', encoding='utf-8', newline='\n') as f:
    f.write('<roblox version="4">\n' + pack.xml(1) + '\n</roblox>\n')
print(f"写好了 {os.path.relpath(pack_out, ROOT)}（只换脚本的更新包）")
