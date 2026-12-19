# 战雷官方维基的车辆数据（tools/wt/units.json）→ 游戏里每辆车的改装树、每辆车每件武器的弹药：
#   python3 -I tools/wt/modtrees.py            生成 src/ReplicatedStorage/WtModTrees.lua、WtShells.lua，打印对照报告
#   python3 -I tools/wt/modtrees.py report     只打印报告，不写文件
# 用到：tools/wt/units.json（wikiunits.py build）、tools/wt/ours.json（dump_ours.lua：我们每辆车的武器）。
#
# 用户 12-04「每一个坦克的改造都开一个科技树」「机制还原是基础」：改装的栏 / 层级 / 顺序 / 研究点照战雷那一辆车；
#   弹药照战雷那一辆车（哪几种是原厂的、哪几种要研究、在第几级），弹的数（口径、弹重、初速、六个距离的穿深、30° / 60° 的穿深、
#   射流 / 高爆穿深、装药和 TNT 当量、引信）照战雷资料卡。
# 战雷没有公开、这里只能估的（代码里标「估」）：弹的空气阻力系数、破片锥、弹带里每一发各自的初速 / 装药。
# 战雷里没有同名车的（wikiunits.NEAR）借最接近的一辆的改装表；连最接近的都没有的（BRDM-2、C-RAM、爱国者）按战雷同类车的通用排法。
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
U = json.load(open(os.path.join(HERE, 'units.json'), encoding='utf-8'))
O = json.load(open(os.path.join(HERE, 'ours.json'), encoding='utf-8'))
OUT_TREES = os.path.join(ROOT, 'src', 'ReplicatedStorage', 'WtModTrees.lua')
OUT_SHELLS = os.path.join(ROOT, 'src', 'ReplicatedStorage', 'WtShells.lua')

CAT = {'Mobility': 'mob', 'Protection': 'pro', 'Firepower': 'fire'}
DIST = [10, 100, 500, 1000, 1500, 2000]


def val(x):
    """'1,660 m/s' → 1660；'275 g' → 0.275（公斤）；'2 M' → 680（米 / 秒）；'5.5 km' → 5.5"""
    if x is None:
        return None
    m = re.match(r'^\s*([\d.,]+)\s*([A-Za-z/°]*)', x)
    if not m:
        return None
    v = float(m.group(1).replace(',', ''))
    unit = m.group(2)
    if unit == 'g':
        v /= 1000.0
    if unit == 'M':
        v *= 340.0
    return v


# ---------------------------------------------------------------- 武器对武器
def wt_kind(g):
    t = g['title'].lower()
    if 'machine gun' in t:
        return 'mg'
    if 'grenade launcher' in t:
        return 'gl'
    if 'hydra' in t:
        return 'rkt'
    if g['belts']:
        return 'auto'
    rows = g['rows']
    fulls = [r.get('full') or '' for r in rows]
    types = [r.get('type') or '' for r in rows]
    if rows and all(f in ('Air-to-Air Missile', 'Surface-to-air missile') for f in fulls):
        return 'sam'
    if rows and all(ty.startswith('ATGM') for ty in types):
        return 'atgm'
    return 'cannon'


def our_kind(w):
    k, wid = w['kind'], w['wid']
    if k in ('atgm', 'sam', 'rkt'):
        return k
    if k == 'gun':
        return 'mg'
    if k == 'shell':
        if wid.startswith('gun'):
            return 'cannon'
        if wid == 'ag30':
            return 'gl'
        return 'auto'
    return k


# 战雷里是金币车（改装没有研发价）的：价钱借哪辆普通车的
PRICE_REF = {'de_leo2a0': 'de_leo2a4'}

# 借来的改装表里，这辆车的这类武器跟战雷那辆不是一回事的：不对（那几项弹药改装不要）
#   us_mshorad：战雷的 LAV-AD 是 25 毫米 GAU-12 + 毒刺 + 海德拉，M-SHORAD 是 30 毫米 XM914
#   us_adats：我们只做了导弹，没有 M242
SKIP_KIND = {'us_mshorad': {'auto', 'sam', 'rkt'}, 'cn_pgz95': {'sam'}, 'ru_strela1': {'sam'}}


def pair_weapons(key):
    """[(战雷的武器块, 我们的武器 id)]；没对上的战雷武器块单列"""
    d, o = U[key], O[key]
    ours = {}
    for w in o['weapons']:
        ours.setdefault(our_kind(w), []).append(w['wid'])
    pairs, lost = [], []
    used = {}
    for g in d.get('guns', []):
        if g['preset'] != 0:
            continue
        k = wt_kind(g)
        if k == 'mg':
            continue
        if k in SKIP_KIND.get(key, ()):
            lost.append(g)
            continue
        i = used.get(k, 0)
        if i < len(ours.get(k, [])):
            pairs.append((g, ours[k][i], k))
            used[k] = i + 1
        else:
            lost.append(g)
    # 装了某项改装才换上的那套武器（预设 1）里多出来的导弹：并到同一具发射架上
    extra = []
    for g in d.get('guns', []):
        if g['preset'] == 0 or wt_kind(g) != 'atgm':
            continue
        for (g0, wid, k) in pairs:
            if k == 'atgm':
                have = {r['name'] for r in g0['rows']}
                for r in g['rows']:
                    if r['name'] not in have and r['name'] not in [x[1]['name'] for x in extra]:
                        extra.append((wid, r))
    return pairs, lost, extra


# ---------------------------------------------------------------- 弹的键
# 已经有的弹（Ballistics.AMMO 里手写的那些）：同一发弹接着用原来的键（图、测试、别的表都认它）。(战雷的名字, 口径, 初速或 None) → 键
ALIAS = {
    ('3BM42', 125, None): 'bm42', ('3BM42-2', 125, None): 'bm42m', ('3BM60', 125, None): 'bm60', ('3BK18M', 125, None): 'bk18m',
    ('3OF26', 125, None): 'of26', ('3BM22', 125, None): 'bm22', ('3BM15', 125, None): 'bm15', ('9M119M1', 125, None): 'refleks',
    ('DM53', 120, 1750): 'dm53', ('DM53', 120, 1670): 'dm53l44', ('DM33', 120, None): 'dm33', ('DM43', 120, None): 'dm43',
    ('DM13', 105, None): 'dm13', ('DM13', 120, None): 'dm13l44', ('DM33', 105, None): 'dm33l7', ('DM23', 105, None): 'dm23l7', ('DM23', 120, None): 'dm23',
    ('DM12', 105, None): 'dm12h', ('DM12', 120, None): 'dm12', ('DM12A1', 120, 1140): 'dm12a1', ('DM12A1', 120, 1190): 'dm12a1l55',
    ('M829', 120, None): 'm829', ('M829A1', 120, None): 'm829a1', ('M829A2', 120, None): 'm829a2', ('M829A3', 120, None): 'm829a3',
    ('M830', 120, None): 'm830', ('M830A1', 120, None): 'm830a1', ('M900', 105, None): 'm900', ('M456', 105, None): 'm456', ('M456A2', 105, None): 'm456a2',
    ('M833', 105, None): 'm833', ('M774', 105, None): 'm774', ('M735', 105, None): 'm735', ('M392A2', 105, None): 'm392',
    ('M409A1', 152, 682): 'm409', ('M409A1', 152, 754): 'm409k', ('XM578E1', 152, None): 'xm578',
    ('BR-365K', 85, None): 'br365k', ('BR-365', 85, None): 'br365', ('BR-365P', 85, None): 'br365p', ('O-365K', 85, None): 'o365',
    ('BR-412', 100, None): 'br412', ('BR-412D', 100, None): 'br412d', ('OF-412', 100, None): 'of412',
    ('DTC10-125', 125, None): 'dtc10', ('DTP-125', 125, None): 'heat125', ('DTB-125', 125, None): 'he125', ('Type 1985-I APFSDS', 125, None): 'dtw125',
    ('Type 10', 120, None): 't10ap', ('9M120-1', 130, None): 'm120', ('9M120-1F', 130, None): 'm120f',
    ('Type 71 APDS-FS', 100, None): 'apfsds69',
}
# 界面上写的名字（战雷页面上带后缀的几个）
NAME = {'3BM42-2': '3BM42', 'HJ-73 anti-tank guided missile': 'HJ-73', 'HJ-73E anti-tank guided missile': 'HJ-73E', 'Type 1985-I APFSDS': 'Type 1985-I',
        'Type 59 APDS': 'Type 59', 'Type 71 APDS-FS': 'Type 71', 'Type 71 HE': 'Type 71 HE', 'Type 73 HEAT-FS': 'Type 73', 'MGM-51B Shillelagh': 'MGM-51B'}


def slug(name):
    s = re.sub(r'[^a-z0-9]', '', name.lower())
    if re.match(r'^3[bod]', s):      # 苏式弹的型号 3БМ… / 3ОФ… / 3Д…：键里去掉开头的 3
        s = s[1:]
    if re.match(r'^9m', s):          # 9М… 导弹：去掉开头的 9
        s = s[1:]
    if s and s[0].isdigit():
        s = 'a' + s
    return s


SHELLS = {}      # 键 → 记录
SIG = {}         # (名字, 口径, 初速, 穿深表) → 键
KEYSRC = {}      # 键 → 头一个用到它的 (车, 战雷的名字)


def shell_key(r, where):
    c = r.get('card', {})
    cal = val(c.get('Caliber'))
    v = val(c.get('Muzzle Velocity'))
    sig = (r['name'], cal, v, tuple(r.get('pen') or []), c.get('TNT equivalent'))
    if sig in SIG:
        return SIG[sig]
    key = ALIAS.get((r['name'], int(cal or 0), int(v) if v else None)) or ALIAS.get((r['name'], int(cal or 0), None))
    if not key:
        key = slug(NAME.get(r['name'], r['name']))
    base, n = key, 1
    while key in SHELLS:              # 同名不同数（不同炮打同一种弹初速不一样）：加后缀
        n += 1
        key = base + chr(ord('a') + n - 1)
    SIG[sig] = key
    KEYSRC[key] = where
    SHELLS[key] = shell_rec(r)
    return key


def shell_rec(r):
    c = r.get('card', {})
    pt = r.get('pt', {})
    rec = {'n': NAME.get(r['name'], r['name']), 'ty': r.get('type') or '', 'full': r.get('full') or ''}
    if not rec['ty'] and rec['full'] in ('Air-to-Air Missile', 'Surface-to-air missile'):     # 地空导弹：表里「类型」那一格是空的
        rec['ty'] = 'SAM'
    for k, src in (('cal', 'Caliber'), ('kg', 'Projectile Mass'), ('v', 'Muzzle Velocity'), ('tnt', 'TNT equivalent'), ('ex', 'Explosive Mass'),
                   ('fd', 'Fuze Delay'), ('fs', 'Fuze Sensitivity'), ('rng', 'Launch range'), ('spd', 'Maximum speed'), ('gt', 'Missile guidance time'),
                   ('g', 'Maximum overload'), ('lock', 'Lock range in all-aspect'), ('lockR', 'Lock range in rear-aspect'), ('lockA', 'Lock range')):
        v = val(c.get(src))
        if v is not None:
            rec[k] = v
    if c.get('Explosive Type'):
        rec['exp'] = c['Explosive Type']
    if 'tnt' not in rec and rec.get('ex') and rec.get('exp') == 'TNT':     # 装的就是 TNT：页面上不另写当量
        rec['tnt'] = rec['ex']
    if c.get('Guidance'):
        rec['gd'] = c['Guidance']
    if pt.get('ke'):
        rec['tab'] = [row[0] for row in pt['ke']]
        rec['a30'] = pt['ke'][0][1]
        rec['a60'] = pt['ke'][0][2]
    if pt.get('jet'):
        rec['jet'] = pt['jet']
    if pt.get('he') is not None:
        rec['he'] = pt['he']
    if 'tab' not in rec and r.get('pen'):
        rec['tab'] = r['pen']
    return rec


# ---------------------------------------------------------------- 机炮的弹带
# 战雷的弹带表只给整条带的最大穿深和带里的弹种缩写，每一发自己的初速 / 装药不给：
#   · 带里的穿甲弹（缩写里带 AP 的、穿深最高的那种）用这条带的穿深表
#   · 初速照公开的真弹（下面 BELT_V：机炮型号 → 弹种大类 → 米 / 秒）；榴弹装药按口径估（BELT_HE）
# 机炮型号（战雷武器块的标题去掉「2 x」）→ 键的前缀；写了 round 的：这门炮已经有手写的那几发（BMPT 的 2A42），接着用
BELT_GUN = {
    '30 mm 2A42 automatic cannon': {'p': 'b30', 'round': {'AP-T': 'ubr6', 'HEF-I': 'uof8', 'HEF-T': 'uor6', 'APDS': 'ubr8', 'HE-TF': 'uof8pd'},
                                    'belt': {'Default': 'b30def', '30 mm HEI': 'b30hei', '30 mm AP-T': 'b30apt', '30 mm APDS': 'b30apds', '30 mm HEI-PD': 'b30heipd'}},
    '30 mm ZPL02 cannon': {'p': 'z30'},
    '30 mm PGZ-625 cannon': {'p': 'p30'},
    '30 mm 2A38M automatic cannon': {'p': 'a38'},
    '35 mm Oerlikon KDA cannon': {'p': 'k35'},
    '35 mm PG99-35-2 cannon': {'p': 'c35'},
    '25 mm PG87 cannon': {'p': 'p25'},
    '20 mm Rh202 cannon': {'p': 'r20'},
    '25 mm Oerlikon KBA B02 cannon': {'p': 'o25'},
    '25 mm M242 cannon': {'p': 'm25'},
    '20 mm M168 cannon': {'p': 'v20'},
    '40 mm Dual Automatic Gun M2': {'p': 'd40'},
}
# 初速（米 / 秒，公开的真弹数据；没查到的按同口径同类估）：[穿甲 / 穿甲燃烧, 榴弹, 脱壳穿甲, 尾翼稳定脱壳穿甲]
BELT_V = {
    'b30': [970, 960, 1120, 1430], 'z30': [970, 960, 1120, 1430], 'p30': [970, 960, 1120, 1430], 'a38': [960, 960, 1120, 1430],
    'k35': [1175, 1175, 1440, 1440], 'c35': [1175, 1175, 1440, 1440], 'p25': [1050, 1050, 1050, 1050], 'r20': [1100, 1045, 1150, 1150],
    'o25': [1100, 1100, 1335, 1405], 'm25': [1100, 1100, 1345, 1385], 'v20': [1030, 1030, 1030, 1030], 'd40': [875, 880, 875, 875],
}
# 榴弹的装药（公斤 TNT 当量，估：按口径）和高爆穿深（毫米）
BELT_HE = {20: (0.012, 3), 25: (0.045, 4), 30: (0.075, 6), 35: (0.11, 8), 40: (0.10, 7)}


def round_class(ab):
    a = ab.upper()
    if 'APFSDS' in a:
        return 3
    if 'APDS' in a:
        return 2
    if a.startswith('AP') or 'SAP' in a or a.startswith('API') or a in ('AP', 'T'):
        return 0
    return 1          # 榴弹 / 燃烧 / 近炸


def belt_keys(g, r, where):
    """一条弹带 → (带的键, {每一发的键: 记录})"""
    title = re.sub(r'^\d+ x ', '', g['title'])
    G = BELT_GUN.get(title)
    if not G:
        return None, title
    p = G['p']
    bk = (G.get('belt') or {}).get(r['name'])
    if not bk:
        nm = re.sub(r'^\d+ mm ', '', r['name'])
        bk = p + ('def' if nm == 'Default' else re.sub(r'[^a-z0-9]', '', nm.lower()))
    cal = int(re.match(r'^(\d+)', title).group(1))
    rounds = []
    best = max((round_class(a) if round_class(a) != 1 else -1) for a in r['belt'])
    for ab in r['belt']:
        rk = (G.get('round') or {}).get(ab) or (p + 'r' + re.sub(r'[^a-z0-9]', '', ab.lower()))
        rc = round_class(ab)
        if rk not in SHELLS and rk not in (G.get('round') or {}).values():
            rec = {'n': ab, 'ty': ab, 'full': (r.get('beltNames') or {}).get(ab, ab), 'cal': cal, 'v': BELT_V[p][rc], 'rc': rc, 'est': True}
            if rc == 1:
                rec['tnt'], rec['he'] = BELT_HE[cal]
                rec['tab'] = [max(1, BELT_HE[cal][1] - 1)] * 6
            SHELLS[rk] = rec
            KEYSRC[rk] = where
        if rk in SHELLS and rc == best and rc != 1 and r.get('pen') and 'tab' not in SHELLS[rk]:
            SHELLS[rk]['tab'] = r['pen']        # 这条带里穿得最深的那种：整条带的穿深表就是它的
            pt = r.get('pt', {}).get('ke')
            if pt:
                SHELLS[rk]['a30'], SHELLS[rk]['a60'] = pt[0][1], pt[0][2]
        rounds.append(rk)
    if bk not in SHELLS and bk not in (G.get('belt') or {}).values():
        SHELLS[bk] = {'n': r['name'], 'ty': 'belt', 'belt': rounds, 'cal': cal, 'tab': r.get('pen'), 'rc': -1}
        KEYSRC[bk] = where
    return bk, title


# ---------------------------------------------------------------- 弹种图（动作栏、改装树、配弹界面里那张立体图）
# 现在渲好的图（tools/models/ammopics_blender.py）只有三十几张：新加的弹先借同口径、同一类、同一家里最接近的那张
#   （弹托颜色、杆长跟真弹有出入的，按型号单独渲是后面的事）。键 → AmmoPics.pics 里的图名
def pic_of(key, r):
    n, ty, cal = r.get('n', ''), r.get('ty', ''), int(r.get('cal') or 0)
    if r.get('belt') or r.get('est'):
        return 'vulcan' if cal <= 20 else ('ac25' if cal <= 25 else ('ac30' if cal <= 30 else 'ac35'))
    east = bool(re.match(r'^(3|9M|BR-|OF-|O-|PG-|OG-|DT|DY|GP|HJ|Type [1567])', n))
    if ty == 'SAM' and r.get('lock'):               # 红外的近程地空导弹（毒刺、FB-10……）
        return 's9m31'
    if ty.startswith('ATGM') or ty == 'SAM':
        if re.match(r'^(9M14|HJ-73)', n):
            return 'malyutka'
        if n.startswith('9M113') or n == 'MILAN':
            return 'konkurs'
        if n.startswith('9M133') or n.startswith('9M120') or n == 'MIM-146':
            return 'kornet'
        if n.startswith('TOW'):
            return 'tow2'
        if ty == 'SAM':
            return 's57e6'
        return 'refleks'
    if ty == 'VOG':
        return 'ac30'
    if ty == 'APFSDS':
        if cal == 125:
            if not n.startswith('3BM'):
                return 'dtc10'
            m = re.match(r'^3BM(\d+)', n)
            num = int(m.group(1)) if m else 42
            return 'bm15' if num <= 15 else ('bm22' if num <= 22 else ('bm42' if num <= 46 else 'bm60'))
        if cal == 120:
            if n.startswith('M8'):
                return 'm829a3'
            return 'dm53' if n in ('DM53', 'Type 10') else 'dm33'
        if cal == 105:
            if n == 'M900':
                return 'm900'
            return 'dm33l7' if n.startswith('DM') else 'm833'
        if cal == 100:
            return 'apfsds69'
        return 'm392'
    if ty == 'APDS':
        return 'dm13' if (n.startswith('DM') or east) else 'm392'
    if ty == 'APCR':
        return 'dm13'
    if ty in ('APHE', 'APHEBC', 'APCBC'):
        return 'br412d'
    if ty == 'HEATFS':
        if cal == 125:
            return 'bk18m' if n.startswith('3BK') else 'heat125'
        if cal == 120:
            return 'm830' if n.startswith('M') else 'dm12'
        if cal == 105:
            return 'dm12h' if n.startswith('DM') else 'm456'
        return 'bk5m'
    if ty == 'HEAT':
        return 'm409' if cal >= 150 else 'gun73'
    if ty in ('HEAT MP', 'HE-OR'):
        return 'm830a1'
    if ty in ('HE', 'HE-TF', 'HE-VT', 'HESH', 'Smoke'):
        if cal == 125:
            return 'of26' if n.startswith('3OF') else 'he125'
        if cal == 120:
            return 'm830a1'
        if cal >= 150:
            return 'm409'
        if cal <= 73:
            return 'gun73'
        return 'of412'
    return None


# ---------------------------------------------------------------- 每辆车
def norm(s):
    return re.sub(r'[^a-z0-9]', '', s.lower())


# 改装的名字跟弹 / 弹带的名字对不上的（战雷的改装叫法 → 弹带的名字）
MODNAME = {'HEI': '20 mm HEFI-T', 'AP-I': '20 mm API-T', 'Mk.II': '40 mm Mk.II', 'M81A1': '40 mm M81A1'}

VEH = {}        # 车 id → { 武器 id → [弹键] }
NEED = {}       # 车 id → { 弹键 → 改装 id }
TREES = {}      # 科技树的键 → 记录
SAMREF = {}     # 武器 id → 战雷里对应的地空导弹（只留资料卡）
REPORT = []


def build_vehicle(key):
    d, o = U[key], O[key]
    vid = o['play']
    pairs, lost, extra = pair_weapons(key)
    lists, name2key = {}, {}
    for g, wid, k in pairs:
        keys = []
        for r in g['rows']:
            if g['belts']:
                bk, title = belt_keys(g, r, (key, r['name']))
                if not bk:
                    REPORT.append('!! %s：机炮「%s」没有登记（BELT_GUN）' % (key, title))
                    continue
            else:
                bk = shell_key(r, (key, r['name']))
            if bk not in keys:
                keys.append(bk)
            name2key[r['name']] = (wid, bk)
        if keys:
            lists[wid] = keys
    for wid, r in extra:
        bk = shell_key(r, (key, r['name']))
        if bk not in lists.setdefault(wid, []):
            lists[wid].append(bk)
        name2key[r['name']] = (wid, bk)
        name2key['+' + wid] = (wid, bk)
    # 改装表
    mods, dropped, need = [], [], {}
    for c in d.get('mods', []):
        cls = CAT.get(c['cat'], 'fire')
        for t, row in enumerate(c['tiers']):
            for col, m in enumerate(row):
                rec = {'id': m['id'], 'cls': cls, 'tier': t + 1, 'col': col + 1, 'n': m['name'], 'rp': m['rp'] or 0, 'sl': m['sl'] or 0}
                is_ammo = 'ammo_pack' in m['id']
                if is_ammo:
                    nm = MODNAME.get(m['name'], m['name'])
                    hit = name2key.get(nm) or next((v for k2, v in name2key.items() if norm(k2) == norm(nm)), None) \
                        or next((v for k2, v in name2key.items() if norm(k2).endswith(norm(nm)) or norm(nm).endswith(norm(k2))), None)
                    if not hit:
                        dropped.append('%s（%s）' % (m['name'], m['id']))
                        continue
                    rec['w'], rec['a'] = hit
                    need[hit[1]] = m['id']
                elif m['id'] in ('bmp_1p_turret_improvement', 'type_86_turret_improvement'):
                    hit = next((v for k2, v in name2key.items() if k2.startswith('+')), None)
                    if hit:
                        rec['w'], rec['a'] = hit
                        need[hit[1]] = m['id']
                elif m['id'] == 'lav_ad_hydra_70':
                    dropped.append('%s（%s）' % (m['name'], m['id']))
                    continue
                mods.append(rec)
    # 战雷里是金币车的（改装不用研发、页面上研发点和银狮都是 0，比如「豹 2（第 123 装甲营）」）：价钱借同一系一辆普通车的——
    #   同一项改装照那辆车的；那辆车没有的照同一级里最常见的价；整车的研发点 / 购买价也借它的（游戏里按比例折）
    eco = dict(d.get('eco', {}))
    if mods and not any(m['rp'] for m in mods):
        ref = PRICE_REF.get(key)
        rd = U.get(ref) if ref else None
        if rd:
            by_id, by_tier = {}, {}
            for c in rd.get('mods', []):
                for t, row in enumerate(c['tiers']):
                    for m in row:
                        by_id[m['id']] = (m['rp'] or 0, m['sl'] or 0)
                        if 'tool_kit' not in m['id'] and 'extinguisher' not in m['id']:
                            by_tier.setdefault(t + 1, []).append((m['rp'] or 0, m['sl'] or 0))
            for m in mods:
                v = by_id.get(m['id'])
                if not v:
                    L = by_tier.get(m['tier']) or [x for xs in by_tier.values() for x in xs]
                    v = max(set(L), key=L.count) if L else (0, 0)
                m['rp'], m['sl'] = v
            for k in ('rp', 'sl'):
                if not eco.get(k):
                    eco[k] = (rd.get('eco') or {}).get(k)
            REPORT.append('   %s：战雷里是金币车，改装的价钱借 %s 的' % (key, ref))
    if vid in VEH and VEH[vid] != lists:
        REPORT.append('!! %s：车 %s 的弹药表跟前面另一棵树里的不一样' % (key, vid))
    for g, wid, k in pairs:
        # 借来的改装表：没有对应改装的导弹发射架不换弹（我们这辆车的导弹本来就不是借来那辆的那型：M2A2 是陶式 2，战雷的 M3 是基型陶式）
        if d.get('near') and k == 'atgm' and wid in lists and not any(m.get('w') == wid for m in mods):
            del lists[wid]
            continue
        if k == 'sam' and wid in lists and not any(m.get('w') == wid for m in mods):
            for a in lists[wid]:
                SAMREF.setdefault(wid, []).append(a)      # 资料卡留着（给以后对导弹数据用），不进这辆车的弹药表
            del lists[wid]
    VEH[vid] = lists
    NEED[vid] = need
    st = d.get('stats', {})
    TREES[key] = {'unit': d['unit'], 'near': bool(d.get('near')), 'veh': vid, 'mods': mods,
                  'hp': st.get('hp'), 'trav': st.get('trav'), 'elev': st.get('elev'), 'eco': eco}
    REPORT.append('== %s（%s → %s%s）' % (key, vid, d['unit'], '，借' if d.get('near') else ''))
    for wid, keys in lists.items():
        REPORT.append('   %-12s %s' % (wid, '、'.join('%s%s' % (SHELLS[k]['n'] if k in SHELLS else k, '*' if k in need else '') for k in keys)))
    if lost:
        REPORT.append('   我们没有的武器：' + '、'.join(g['title'] for g in lost))
    if dropped:
        REPORT.append('   不要的改装（武器对不上）：' + '、'.join(dropped))
    unpaired = [w['wid'] for w in o['weapons'] if our_kind(w) != 'mg' and w['wid'] not in lists]
    if unpaired:
        REPORT.append('   战雷那辆没有、我们有的武器：' + '、'.join(unpaired))


# 战雷里连最接近的车都没有的：通用排法（战雷同类车每辆都有的那几项，层级照它们），研究点借战斗等级最接近的那辆
GENERIC = [
    ('new_tank_tracks', 'mob', 1), ('new_tank_suspension', 'mob', 2), ('new_tank_brakes', 'mob', 2), ('new_tank_filter', 'mob', 3),
    ('new_tank_transmission', 'mob', 4), ('new_tank_engine', 'mob', 4),
    ('tank_tool_kit', 'pro', 1), ('manual_extinguisher', 'pro', 2), ('tank_medical_kit', 'pro', 3),
    ('new_tank_horizontal_aiming', 'fire', 1), ('tank_new_gun', 'fire', 2), ('new_tank_vertical_aiming', 'fire', 3), ('art_support', 'fire', 4),
]
WHEEL = {'new_tank_tracks': 'new_wheels', 'new_tank_suspension': 'new_car_suspension'}


def build_generic(key):
    o = O[key]
    best = min((k for k in TREES if not TREES[k].get('generic')), key=lambda k: abs(O[k]['br'] - o['br']) * 10 + abs(O[k]['rank'] - o['rank']))
    src = {m['id']: m for m in TREES[best]['mods']}
    mods = []
    for mid, cls, tier in GENERIC:
        if o['wheeled']:
            mid2 = WHEEL.get(mid, mid)
        else:
            mid2 = mid
        s = src.get(mid) or src.get(mid2) or next(m for m in TREES[best]['mods'] if m['tier'] == tier)
        if mid == 'new_tank_tracks' and False:
            continue
        mods.append({'id': mid2, 'cls': cls, 'tier': tier, 'col': 1 + sum(1 for m in mods if m['cls'] == cls and m['tier'] == tier), 'n': '', 'rp': s['rp'], 'sl': s['sl']})
    if o['smoke']:
        s = src.get('tank_smoke_screen_system_mod') or src['new_tank_filter']
        mods.append({'id': 'tank_smoke_screen_system_mod', 'cls': 'pro', 'tier': 3, 'col': 2, 'n': '', 'rp': s['rp'], 'sl': s['sl']})
    TREES[key] = {'unit': None, 'near': True, 'generic': True, 'veh': o['play'], 'mods': mods, 'hp': None, 'trav': None, 'elev': None,
                  'eco': TREES[best]['eco'], 'like': best}
    REPORT.append('== %s（%s：战雷没有，通用排法，研究点借 %s）' % (key, o['play'], best))


# ---------------------------------------------------------------- 写 Lua
def lua(v):
    if v is None:
        return 'nil'
    if isinstance(v, bool):
        return 'true' if v else 'false'
    if isinstance(v, (int, float)):
        if float(v) == int(v):
            return str(int(v))
        if v != 0 and abs(v) < 0.001:
            return '%.3g' % v   # 掉速系数这种很小的数：科学计数法（3.8e-05）
        return ('%.4f' % v).rstrip('0').rstrip('.')
    if isinstance(v, str):
        return '"' + v.replace('\\', '\\\\').replace('"', '\\"') + '"'
    if isinstance(v, (list, tuple)):
        return '{ ' + ', '.join(lua(x) for x in v) + ' }'
    raise TypeError(v)


def lkey(k):
    return k if re.match(r'^[A-Za-z_][A-Za-z0-9_]*$', k) else '["%s"]' % k


# ---------------------------------------------------------------- 掉速系数（弹道）
# 用户 12-04「以及各种弹道 全部百分百还原战雷」：炮弹的弹道 = 初速 + 重力 + 掉速。初速照资料卡（v）；掉速战雷不直接公开，
# 但资料卡上六个距离的穿深就是「那个距离上还剩多少速度」算出来的——反过来就能求出每种弹每米掉多少速度（dv/dx = -k·v）：
#   · 全口径穿甲弹、硬芯弹、脱壳穿甲弹：战雷按德马尔公式算穿深，穿深 ∝ 速度^1.43 → v(x) / v0 = (P(x) / P(10))^(1/1.43)
#   · 尾翼稳定脱壳穿甲弹（长杆）：战雷按兰茨-奥德马特公式，P = A·exp(-B / v²)，B = (c0 + c1·BHN)·BHN / 弹芯密度（速度千米 / 秒）——
#     钨合金 c0 = 134.5、c1 = -0.148、密度 17500；贫铀 c0 = 90.0、c1 = -0.0849、密度 18600；靶板布氏硬度 260（这几个常数是论文里的，
#     战雷用的是不是一模一样没法核对：估。验证：钨芯的 DM33 / DM43 反推出 3.8e-5 / 3.6e-5，贫铀的 M774 / M829A1 反推出 4.2e-5 / 4.4e-5，
#     和公开的实弹数据（每公里掉 55～65 米 / 秒）对得上）
#   六个点拟合一个 k（过原点的最小二乘）；残差都在 1% 以内（指数掉速和战雷的表吻合）。
#   破甲弹、榴弹、碎甲弹的穿深不随距离变，反推不出来：照旧按同类弹估（Ballistics.lua 的模板）。
PEN_X = [10, 100, 500, 1000, 1500, 2000]
KE_143 = {'AP', 'APHE', 'APHEBC', 'APCBC', 'APBC', 'APC', 'APCR', 'APDS', 'AP-T', 'API-T', 'APHE-T', 'AP-I', 'APC-T', 'APCR-T', 'APDS-T', 'API', 'APIT'}
LO_W = (134.5 - 0.148 * 260) * 260 / 17500.0
LO_DU = (90.0 - 0.0849 * 260) * 260 / 18600.0
# 贫铀弹芯的（公开资料）：美国 M774 / M833 / M900 / M829 一家 / M919，苏联 3BM32「万特」、3BM46「铅」、3BM59「铅-1」；别的按钨合金
DU_NAMES = ('M774', 'M833', 'M900', 'M829', 'M919', '3BM32', '3BM46', '3BM59')
# 钢弹体（钨芯 / 全钢）的早期长杆：兰茨-奥德马特对钢杆的常数不一样，这里照钨合金的算——估得粗（残差也大一点）
STEEL_NAMES = ('3BM9', '3BM12', '3BM15', '3BM22', 'Type 71', 'XM578')


def drag_fit(r):
    """穿深表 → 掉速系数 k（每米）；反推不了的返回 None。返回 (k, 残差, 备注)"""
    import math
    tab, v0, ty = r.get('tab'), r.get('v'), r.get('ty') or ''
    if not tab or not v0 or len(tab) != 6 or tab[0] <= 0 or r.get('belt'):
        return None
    lo = None
    note = ''
    if ty in ('APFSDS', 'APFSDS-T'):
        n = r.get('n') or ''
        lo = LO_DU if any(n.startswith(x) for x in DU_NAMES) else LO_W
        note = 'du' if lo == LO_DU else ('steel' if any(n.startswith(x) for x in STEEL_NAMES) else 'w')
    elif ty not in KE_143:
        return None
    if tab[5] >= tab[0]:
        return None   # 穿深不随距离变（表是平的）
    pts = []
    for x, p in zip(PEN_X, tab):
        if p <= 0:
            continue
        if lo is None:
            vr = (p / tab[0]) ** (1 / 1.43)
        else:
            inv = 1 / (v0 / 1000.0) ** 2 - math.log(p / tab[0]) / lo
            if inv <= 0:
                return None
            vr = (1 / math.sqrt(inv)) / (v0 / 1000.0)
        pts.append((x - 10, math.log(vr)))
    sxx = sum(x * x for x, _ in pts)
    if sxx <= 0:
        return None
    k = -sum(x * y for x, y in pts) / sxx
    res = max(abs(y + k * x) for x, y in pts)
    if k <= 0:
        return None
    return float('%.3g' % k), res, note


def write_shells():
    for k in sorted(SHELLS):
        f = drag_fit(SHELLS[k])
        if f:
            SHELLS[k]['k'] = f[0]
            if f[2] == 'steel' or SHELLS[k].get('est'):
                SHELLS[k]['kEst'] = True
            if f[1] > 0.015:
                REPORT.append('   掉速拟合残差大：%s（%s）k = %.3g，残差 %.3f' % (k, SHELLS[k].get('n'), f[0], f[1]))
    L = ['-- 自动生成（tools/wt/modtrees.py，数据是战雷官方维基各车型页：tools/wt/units.json）——不要手改，改生成器再跑',
         '-- 每辆车每件武器的弹药（战雷那辆车的弹药表：顺序照它，第一种是默认）、哪几种要研究（弹 → 改装 id）、每种弹的资料卡',
         '--   A[弹]：n 名字、ty 战雷写的弹种、cal 口径（毫米）、kg 弹重、v 初速（米 / 秒）、tab 六个距离的穿深（毫米，垂直；10 / 100 / 500 / 1000 / 1500 / 2000 米）、',
         '--     a30 / a60 斜 30° / 60° 时 10 米的穿深、jet 射流穿深 { 0°, 30°, 60° }、he 高爆穿深、tnt 当量（公斤）、ex 装药（公斤）、exp 炸药、',
         '--     fd 引信延迟（米）、fs 引信灵敏度（毫米）；导弹：gd 制导方式、rng 射程（公里）、spd 最大速度（米 / 秒）、gt 制导时间（秒）、g 过载、lock 锁定距离（公里）',
         '--     belt：弹带里一发一发轮的弹；est = true：这一发是弹带里的（战雷只给整条带的穿深，初速 / 装药按公开的真弹估）',
         '--     k 掉速系数（每米，dv/dx = -k·v）：从这张穿深表反推的（生成器里 drag_fit：德马尔 / 兰茨-奥德马特反过来算速度，再拟合）；',
         '--       kEst = true：反推得粗（钢弹体的早期长杆、弹带里的弹）。破甲弹 / 榴弹没有（穿深不随距离变，反推不出来）',
         'local S = {}', 'S.A = {']
    for k in sorted(SHELLS):
        r = SHELLS[k]
        parts = []
        for f in ('n', 'ty', 'cal', 'kg', 'v', 'k', 'kEst', 'tab', 'a30', 'a60', 'jet', 'he', 'tnt', 'ex', 'exp', 'fd', 'fs', 'gd', 'rng', 'spd', 'gt', 'g', 'lock', 'lockR', 'lockA', 'belt', 'rc', 'est'):
            if r.get(f) is not None and r.get(f) != '':
                parts.append('%s = %s' % (f, lua(r[f])))
        L.append('  %s = { %s },' % (lkey(k), ', '.join(parts)))
    L.append('}')
    L.append('-- 车（VehDefs 的 id）→ 武器 → 弹（战雷的顺序）')
    L.append('S.V = {')
    for vid in sorted(VEH):
        if VEH[vid]:
            L.append('  %s = { %s },' % (lkey(vid), ', '.join('%s = %s' % (lkey(w), lua(ks)) for w, ks in VEH[vid].items())))
    L.append('}')
    L.append('-- 弹 → 弹种图（AmmoPics.pics 里的图名：新加的弹先借同口径同类里最接近的那张；tools/models/ammopics.py 并进 AmmoPics.ammo）')
    L.append('S.PIC = {')
    row = []
    for k in sorted(SHELLS):
        pn = pic_of(k, SHELLS[k])
        if pn:
            row.append('%s = %s' % (lkey(k), lua(pn)))
    for i in range(0, len(row), 8):
        L.append('  ' + ', '.join(row[i:i + 8]) + ',')
    L.append('}')
    L.append('-- 地空导弹对应战雷的哪一型（只是资料卡，A 里查；这几具发射架不分弹种）')
    L.append('S.SAM = { %s }' % ', '.join('%s = %s' % (lkey(w), lua(sorted(set(ks)))) for w, ks in sorted(SAMREF.items())))
    L.append('-- 车 → 要研究的弹 → 哪项改装（没列的是原厂就有的）')
    L.append('S.NEED = {')
    for vid in sorted(NEED):
        if NEED[vid]:
            L.append('  %s = { %s },' % (lkey(vid), ', '.join('%s = %s' % (lkey(a), lua(m)) for a, m in sorted(NEED[vid].items()))))
    L.append('}')
    L.append('return S')
    open(OUT_SHELLS, 'w', encoding='utf-8').write('\n'.join(L) + '\n')


def write_trees():
    L = ['-- 自动生成（tools/wt/modtrees.py，数据是战雷官方维基各车型页：tools/wt/units.json）——不要手改，改生成器再跑',
         '-- 每辆车的改装树：科技树的键 → { unit 战雷的单位 id（nil：战雷没有这辆车，通用排法）、near 借的最接近的一辆、',
         '--   hp / trav / elev：{ 满改, 原厂 } 发动机功率（马力）/ 炮塔水平转速 / 俯仰速度（度 / 秒，历史模式、基础乘员）、',
         '--   rp / sl 战雷里这辆车自己的研究点 / 购买价、mods = { { 改装 id, 栏, 第几级, 这一级第几个, 研究点, 银狮, w = 武器, a = 解锁的弹 }… } }',
         'local T = {']
    for key in sorted(TREES):
        t = TREES[key]
        head = ['unit = %s' % lua(t['unit'])]
        if t.get('near'):
            head.append('near = true')
        if t.get('like'):
            head.append('like = %s' % lua(t['like']))
        for f in ('hp', 'trav', 'elev'):
            if t.get(f):
                head.append('%s = %s' % (f, lua(t[f])))
        if t['eco'].get('rp'):
            head.append('rp = %s' % lua(t['eco']['rp']))
        if t['eco'].get('sl'):
            head.append('sl = %s' % lua(t['eco']['sl']))
        L.append('  %s = { %s, mods = {' % (lkey(key), ', '.join(head)))
        for m in t['mods']:
            ex = ''
            if m.get('a'):
                ex = ', w = %s, a = %s' % (lua(m['w']), lua(m['a']))
            L.append('    { %s, %s, %d, %d, %d, %d%s },' % (lua(m['id']), lua(m['cls']), m['tier'], m['col'], m['rp'], m['sl'], ex))
        L.append('  } },')
    L.append('}')
    L.append('return T')
    open(OUT_TREES, 'w', encoding='utf-8').write('\n'.join(L) + '\n')


def main():
    for key in sorted(O):
        if key in U:
            build_vehicle(key)
    for key in sorted(O):
        if key not in U:
            build_generic(key)
    # 检查：每种带穿甲的弹带里那一发都拿到了穿深表
    for k, r in sorted(SHELLS.items()):
        if r.get('est') and 'tab' not in r:
            REPORT.append('!! 弹带里的 %s（%s）没有穿深表：按同口径估' % (k, r['n']))
    print('\n'.join(REPORT))
    print('一共 %d 辆车的改装树、%d 种弹（含弹带 %d 条）' % (len(TREES), len(SHELLS), sum(1 for r in SHELLS.values() if r.get('belt'))))
    if len(sys.argv) > 1 and sys.argv[1] == 'report':
        return
    write_shells()
    write_trees()
    print('写好了', OUT_SHELLS, OUT_TREES)


if __name__ == '__main__':
    main()
