# 导弹照战雷资料卡（用户 12-05「导弹还原不对 跟战雷全部对齐」）：每型导弹一张战雷官方维基的资料卡 + 按卡算出来的飞行参数
#   → src/ReplicatedStorage/WtMissiles.lua（AirDefs.lua 末尾按它盖掉原来手调的数）
#   python3 -I tools/wt/missiles.py          生成，并打出每型的对照表
#   python3 -I tools/wt/missiles.py check    只看表、不写文件
#
# 资料卡从哪来（都是官方维基 wiki.warthunder.com 的载具页，不碰解包仓库）：
#   机载的：tools/wt/airweapons.json（airweapons.py 从 62 架飞机 / 直升机的页面里抓的）；
#   地面车的地空弹：tools/wt/units.json（wikiunits.py 抓的各防空车页面）；
#   这两处都没有的两张（下面 EXTRA，2026-12-05 从页面上抄的）：霹雳-2（/unit/j_7_mk2）、91 式（/unit/jp_type_93）。
#   战雷里没有的（霹雳-10、霹雳-15、R-74M2、K-77M、爱国者的 GEM-T）：照同类弹的卡 + 公开资料估，卡上带 est = true。
#
# 卡上有的（质量、制导方式、全向 / 后半球、截获距离、发射距离、最大速度、最大过载、制导时间、装药）原样用。
# 卡上没有的（发动机烧几秒、推力多大、阻力多大）——战雷自己的数在解包文件里，没有公开；这里按公开资料 + 卡上的数反推，都是估：
#   官方的 CDK 文档（/cdk/2452-cdk-missile-variables）说导弹怎么飞：发动机 force 牛顿烧 timeFire 秒，阻力 CxK，速度封顶 endSpeed（就是卡上的最大速度），
#   飞满 timeLife（卡上的制导时间）自毁，过载上限 reqAccelMax（卡上的最大过载）。这里照这个结构：
#     thr  几段推力 { 秒, 米 / 秒² }（质量取这一段的平均：总冲 ÷ 平均质量 ÷ 时间）
#     k    阻力系数（每米：减速度 = k·v²）；低空的密度（RHO，约 1000 米高）——游戏里不分高度
#   两种定法：
#     phys  （喷气机挂的空空 / 空地弹）公开的装药量、比冲、燃烧时间、弹径 + 一个阻力系数 cd（参考面积取弹体截面）——
#           卡上的发射距离 / 制导时间是高空的极限，低空用不上，所以不拿它们反推；
#     range （直升机的反坦克弹、单兵防空弹改的空空弹、地空弹）卡上的最大速度在发动机烧完那一刻到，阻力按「T 秒飞到卡上的发射距离」反推——
#           T 有公开飞行时间的照公开的，没有的取制导时间的 85%（估）；一直有续航发动机的（HOT、红箭-8、AKD-10）按最大速度飞到头。
import json
import math
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.normpath(os.path.join(HERE, '..', '..', 'src', 'ReplicatedStorage', 'WtMissiles.lua'))
MACH = 340.0     # 卡上的马赫数换米 / 秒（战雷地面车页面同一枚弹两种写法对得上：AIM-9X Block 2 写 3 M，换算 1020 米 / 秒）
RHO = 1.1        # 空气密度（公斤 / 米³，约 1000 米高）
G0 = 9.81

# 两张不在 json 里的卡（官方维基页面上抄的，2026-12-05）
EXTRA = {
    'PL-2': {'src': 'unit/j_7_mk2', 'Mass': '75.3 kg', 'Guidance': 'IR', 'Aspect': 'Rear-aspect', 'Lock range in rear-aspect': '3.5 km',
             'Launch range': '9 km', 'Maximum speed': '1.7 M', 'Maximum overload': '10 G', 'Missile guidance time': '21 s',
             'Explosive Type': 'TGAF-5', 'Explosive Mass': '5.5 kg', 'TNT equivalent': '8.8 kg'},
    'Type 91': {'src': 'unit/jp_type_93', 'Projectile Mass': '11.5 kg', 'Guidance': 'IR', 'Aspect': 'All-aspects', 'Lock range in rear-aspect': '11 km',
                'Lock range in all-aspect': '6 km', 'IRCCM': '', 'Launch range': '5 km', 'Maximum speed': '1.9 M', 'Maximum overload': '10 G',
                'Missile guidance time': '10.5 s', 'Explosive Type': 'Comp. A', 'Explosive Mass': '450 g', 'TNT equivalent': '648 g'},
}


def A(name):   # 机载的卡（airweapons.json 里的名字）
    return ('air', name)


def Gd(unit, name):   # 地面车的卡（units.json）
    return ('ground', unit, name)


def X(name):
    return ('extra', name)


# 我们的武器号 → 战雷的哪张卡（名字照游戏里显示的那一型：r60 显示 R-60M、r77 显示 R-77-1、hj8 显示 HJ-8E）
CARD = {
    # 空空
    'aim9l': A('AIM-9L Sidewinder air-to-air missiles'), 'aim9m': A('AIM-9M Sidewinder air-to-air missiles'),
    'aim9x': Gd('us_nasams', 'AIM-9X Block 2'),      # 战雷里只有 NASAMS 发射架上有 AIM-9X：发射距离是地面发射的数
    'aim120': A('AIM-120A AMRAAM air-to-air missiles'), 'aim54': A('AIM-54A Phoenix air-to-air missiles'),
    'aim7f': A('AIM-7F Sparrow air-to-air missiles'), 'aim7m': A('AIM-7M Sparrow air-to-air missiles'), 'aspide': A('Aspide-1A air-to-air missiles'),
    'aim92': A('ATAS (AIM-92) missiles'), 'igla': A('9M39 Igla air-to-air missiles'), 'ty90': A('TY-90 air-to-air missiles'), 'type91': X('Type 91'),
    'pl2': X('PL-2'), 'pl5': A('PL-5B air-to-air missiles'), 'pl8': A('PL-8B air-to-air missiles'), 'pl12': A('PL-12 air-to-air missiles'),
    'r60': A('R-60M air-to-air missiles'), 'r73': A('R-73 air-to-air missiles'), 'r27r': A('R-27R air-to-air missiles'), 'r27er': A('R-27ER air-to-air missiles'),
    'r77': A('R-77-1 air-to-air missiles'), 'r98mr': A('R-98MR air-to-air missiles'), 'r98mt': A('R-98MT air-to-air missiles'),
    # 空地
    'agm114': A('AGM-114K Hellfire II air-to-ground missiles'), 'akd10': A('AKD-10 air-to-ground missiles'), 'kh29': A('Kh-29L missiles'),
    'agm65': A('AGM-65D air-to-ground missile'), 'kd88': A('KD-88 air-to-ground missiles'), 'yj83k': A('YJ-83K anti-ship missile'),
    'yj91': A('YJ-91A anti-radiation missiles'), 'agm88': A('AGM-88C HARM anti-radiation missile'),
    'ataka': A('9M120 Ataka missiles'), 'shturm': A('9M114 Shturm missiles'), 'vikhr': A('9K127 Vikhr air-to-ground missiles'),
    'hot3': A('HOT-3 air-to-ground missiles'), 'tow': A('BGM-71D TOW-2 missiles'), 'hj8': A('HJ-8E missiles'),
    # 地空（我们的车 → 战雷里对应那辆车的弹：箭-1 对的是战雷的箭-10M2、95 式对的是 PGZ04A）
    's57e6': Gd('ru_pantsir', '95Ya6'), 's9m31': Gd('ru_strela1', '9M37M'), 'sfb10': Gd('cn_pgl625', 'FB-10'), 'shq17': Gd('cn_hq17', 'HQ17'),
    'sfk1000': Gd('cn_fk2000', 'FK-2000'), 'sadats': Gd('us_adats', 'MIM-146'), 'saim120': Gd('us_nasams', 'AIM-120C-7'),
    'sqw2': Gd('cn_pgz95', 'HN-6'), 'sfim92': Gd('de_gepard1a2', 'FIM-92E'),
}
# 地空弹换型（WtShells 的键 → 卡）：研究了改装以后整架换成这一型
VARIANT = {
    'fb10a': ('sfb10', Gd('cn_pgl625', 'FB-10A')), 'fim92k': ('sfim92', Gd('de_gepard1a2', 'FIM-92K')),
}
# 战雷里没有的：照哪张卡改（估）。改的数来自公开资料，没有公开数的照同类弹
EST = {
    # 霹雳-10：公开资料 89 公斤、射程 20 公里、成像导引头；战雷里同一代的是 AIM-9X Block 2（50 G、3 马赫、截获 12 / 9 公里、制导 40 秒）
    'pl10': ('aim9x', {'n': 'PL-10', 'kg': 89.0, 'rng': 20.0}),
    # R-74M2：R-73 的后继（公开资料 106 公斤、射程 40 公里）；导引头、过载照战雷的 R-73（60 G、2.5 马赫）
    'r74': ('r73', {'n': 'R-74M2', 'kg': 106.0, 'rng': 40.0, 'gt': 25.0}),
    # 霹雳-15：公开资料约 210 公斤、双脉冲发动机、射程 200 公里级；照战雷的 AIM-120D（4.4 马赫、35 G、185 公里、180 秒）往上估
    'pl15': ('aim120', {'n': 'PL-15', 'kg': 210.0, 'rng': 200.0, 'mach': 5.0, 'g': 40.0, 'gt': 200.0, 'ex': 8.0, 'tnt': 12.0}),
    # K-77M：公开资料约 190 公斤、双脉冲、射程 190 公里级；照战雷的 R-77-1（4 马赫、50 G、120 公里、120 秒）往上估
    'k77m': ('r77', {'n': 'K-77M', 'kg': 190.0, 'rng': 190.0, 'mach': 5.0, 'gt': 190.0}),
    # 爱国者 M903 发射车的 MIM-104E GEM-T（12-09 第七十四包「导弹发射车啥的也搞起来」：战雷里没有爱国者）：公开资料约 900 公斤、弹径 410 毫米、
    #   最大速度约 6170 公里 / 时（约 5 马赫）、射程 160 公里、91 公斤破片杀伤战斗部；制导 = 惯性中段 + 经弹跟踪（TVM：弹上导引头收到的回波
    #   传回地面雷达算指令——发射车那边的雷达得一直跟着目标，同指令制导一路，Armor.lua）。照 57E6 的卡（指令制导的地空弹）改；
    #   过载、制导时间是估的。装药 / 当量没有公开的数：不写（卡上不显示）
    'spac2': ('s57e6', {'n': 'MIM-104E GEM-T', 'kg': 900.0, 'gd': 'IOG+TVM', 'rng': 160.0, 'mach': 5.0, 'g': 30.0, 'gt': 90.0,
                        'ex': None, 'tnt': None, 'exp': None, 'cal': 410}),
}

# 飞行参数怎么定（见文件头）。
#   phys：mp 装药（公斤）、isp 比冲（秒）、tb 燃烧时间：一个数是单推力，(助推秒, 续航秒, 助推占总冲几成) 是助推 + 续航、d 弹径（米）、cd、v0 发射时载机的速度
#   range：tb 发动机烧几秒（烧完那一刻到卡上的最大速度）、T 几秒飞到卡上的发射距离、v0；sus = True：一直有续航发动机，按最大速度飞到头
#   cruise：涡喷 / 冲压巡航弹，boost 助推几秒
#   每条后面注明哪几个数是公开的，没注的是估
JET = 0.9 * MACH    # 喷气机发射：0.9 马赫
KIN = {
    # ---- 红外空空弹
    'aim9l': dict(m='phys', mp=27.2, isp=235, tb=5.2, d=0.127, cd=1.2, v0=JET),       # Mk 36：装药 27.2 公斤、烧 5.2 秒（公开）
    'aim9m': dict(m='phys', mp=27.2, isp=235, tb=5.2, d=0.127, cd=1.2, v0=JET),       # 同 9L 的弹体、发动机（少烟药）
    'aim9x': dict(m='phys', mp=27.2, isp=245, tb=5.2, d=0.127, cd=0.78, v0=JET),      # 同一台发动机，小翼面低阻弹体
    'pl10': dict(m='phys', mp=30.0, isp=245, tb=5.5, d=0.16, cd=0.8, v0=JET),
    'r73': dict(m='phys', mp=34.0, isp=235, tb=6.0, d=0.17, cd=1.05, v0=JET),          # 弹径 170 毫米（公开）
    'r74': dict(m='phys', mp=34.0, isp=240, tb=6.0, d=0.17, cd=1.0, v0=JET),
    'r60': dict(m='phys', mp=11.0, isp=225, tb=3.0, d=0.12, cd=1.1, v0=JET),           # 弹径 120 毫米（公开）
    'pl5': dict(m='phys', mp=22.0, isp=220, tb=3.5, d=0.127, cd=1.2, v0=JET),
    'pl8': dict(m='phys', mp=35.0, isp=235, tb=4.5, d=0.16, cd=1.2, v0=JET),           # 弹径 160 毫米（公开）
    'pl2': dict(m='phys', mp=19.0, isp=200, tb=2.2, d=0.127, cd=1.3, v0=JET),          # AIM-9B 的发动机烧 2.2 秒（公开）
    'r98mt': dict(m='phys', mp=60.0, isp=215, tb=(3.0, 3.0, 0.7), d=0.275, cd=0.95, v0=JET),
    # ---- 雷达空空弹
    'r98mr': dict(m='phys', mp=60.0, isp=215, tb=(3.0, 3.0, 0.7), d=0.275, cd=0.9, v0=JET),
    'aspide': dict(m='phys', mp=58.0, isp=235, tb=3.5, d=0.203, cd=0.75, v0=JET),      # 单推力发动机（公开）
    'aim7f': dict(m='phys', mp=70.0, isp=240, F=[(4.5, 25600), (11.0, 4530)], d=0.203, cd=0.7, v0=JET),   # Mk 58：助推 25.6 千牛 4.5 秒 + 续航 4.5 千牛 11 秒（公开）
    'aim7m': dict(m='phys', mp=70.0, isp=240, F=[(4.5, 25600), (11.0, 4530)], d=0.203, cd=0.7, v0=JET),
    'r27r': dict(m='phys', mp=57.0, isp=235, tb=(2.0, 4.0, 0.6), d=0.23, cd=0.65, v0=JET),      # 弹径 230 毫米（公开）
    'r27er': dict(m='phys', mp=120.0, isp=240, tb=(2.5, 7.0, 0.5), d=0.26, cd=0.55, v0=JET),    # 弹径 260 毫米（公开）
    'aim120': dict(m='phys', mp=51.0, isp=245, tb=(2.5, 5.25, 0.58), d=0.178, cd=0.6, v0=JET),  # 装药约 51 公斤、弹径 178 毫米（公开）
    'pl12': dict(m='phys', mp=60.0, isp=245, tb=(2.5, 5.5, 0.58), d=0.203, cd=0.65, v0=JET),
    'r77': dict(m='phys', mp=60.0, isp=240, tb=(2.5, 4.0, 0.62), d=0.2, cd=0.9, v0=JET),        # 格栅舵：超音速阻力大
    'aim54': dict(m='phys', mp=163.0, isp=231, tb=27.0, d=0.38, cd=0.35, v0=JET),               # Mk 47：装药 163 公斤、烧 27 秒（公开）；细长弹体、小翼面
    'pl15': dict(m='phys', mp=80.0, isp=250, tb=(3.0, 3.5, 0.62), d=0.203, cd=0.55, v0=JET, pulse=(9.0, 4.5, 0.3)),   # 双脉冲：第 9 秒再烧 4.5 秒（总冲三成）
    'k77m': dict(m='phys', mp=70.0, isp=250, tb=(3.0, 3.0, 0.62), d=0.2, cd=0.6, v0=JET, pulse=(10.0, 4.0, 0.3)),
    # ---- 直升机挂的近程红外弹（悬停 / 慢飞时发射）
    'igla': dict(m='range', tb=2.6, T=0.85, v0=30),
    'aim92': dict(m='range', tb=2.2, T=0.75, v0=30),
    'ty90': dict(m='range', tb=2.8, T=0.92, v0=30),      # 卡：6 公里、制导 12 秒——几乎要一路全速
    'type91': dict(m='range', tb=2.6, T=0.92, v0=30),
    # ---- 喷气机的空地弹
    'kh29': dict(m='phys', mp=130.0, isp=230, tb=4.5, d=0.38, cd=0.8, v0=JET),
    'agm65': dict(m='phys', mp=25.0, isp=230, tb=(0.57, 3.5, 0.45), d=0.305, cd=0.4, v0=0.75 * MACH),   # 助推 0.57 秒 + 续航 3.5 秒（公开）
    'agm88': dict(m='phys', mp=120.0, isp=235, tb=(2.5, 16.0, 0.4), d=0.254, cd=0.6, v0=JET),
    'yj91': dict(m='cruise', boost=5.0, v0=JET),          # 固体助推 + 冲压发动机
    'kd88': dict(m='cruise', boost=1.5, v0=JET),          # 涡喷
    'yj83k': dict(m='cruise', boost=2.0, v0=JET),         # 涡喷
    # ---- 直升机的反坦克弹（悬停发射）
    'agm114': dict(m='range', tb=2.8, T=37.0, v0=0),      # 8 公里约 37 秒（公开）
    'akd10': dict(m='range', tb=2.5, T=0.85, v0=0, sus=True),
    'ataka': dict(m='range', tb=4.5, T=14.5, v0=0),       # 6 公里 14.5 秒（公开）
    'shturm': dict(m='range', tb=4.0, T=14.5, v0=0),      # 5 公里 14.5 秒（公开）
    'vikhr': dict(m='range', tb=6.0, T=26.5, v0=0),       # 10 公里 28 秒（公开；卡上的制导时间也是 28 秒）
    'hot3': dict(m='range', tb=0.9, T=0.95, v0=0, sus=True),    # 助推 0.9 秒 + 续航 17 秒（公开）
    'tow': dict(m='range', tb=1.5, T=20.5, v0=0, eject=70),     # 飞行发动机烧 1.5 秒（公开）；3750 米约 20 秒（公开）
    'hj8': dict(m='range', tb=1.0, T=0.92, v0=0, sus=True),
    # ---- 地空弹（从车上发射）
    's57e6': dict(m='range', tb=2.0, T=26.5, v0=25),      # 助推器烧完扔掉，弹体滑翔；18 公里平均约 780 米 / 秒（公开）
    'sfk1000': dict(m='range', tb=2.2, T=0.88, v0=25),
    'shq17': dict(m='range', tb=4.0, T=0.88, v0=25),
    'sadats': dict(m='range', tb=3.0, T=0.75, v0=25),
    'saim120': dict(m='phys', mp=51.0, isp=245, tb=(2.5, 5.25, 0.58), d=0.178, cd=0.6, v0=25),
    'sfb10': dict(m='range', tb=3.0, T=0.85, v0=25),
    'fb10a': dict(m='range', tb=4.0, T=0.85, v0=25),
    'sfim92': dict(m='range', tb=2.2, T=0.75, v0=25),
    'fim92k': dict(m='range', tb=2.2, T=0.75, v0=25),
    'sqw2': dict(m='range', tb=2.4, T=0.8, v0=25),
    's9m31': dict(m='range', tb=2.5, T=0.8, v0=25),
    # GEM-T：单级固体发动机，装药约 470 公斤（估：900 公斤起飞、比冲 245 秒、地面发射到 5 马赫要的量）、烧约 12 秒（估）、弹径 410 毫米（公开）
    'spac2': dict(m='phys', mp=470.0, isp=245, tb=12.0, d=0.41, cd=0.32, v0=25),
}


def num(v):
    m = re.match(r'^\s*([\d.,]+)', str(v).replace('\xa0', ' '))
    return float(m.group(1).replace(',', '')) if m else None


def kg(v):   # '450 g' → 0.45；'3.6 kg' → 3.6
    x = num(v)
    if x is None:
        return None
    return x / 1000.0 if re.search(r'\d\s*g\b', str(v)) and not re.search(r'kg', str(v)) else x


def norm(name, raw):
    """战雷卡上的一栏一栏 → 我们用的那张表（公里、米 / 秒、公斤、秒、G）"""
    c = {'n': re.sub(r'\s+(air-to-air|air-to-ground|anti-radiation|anti-ship)?\s*(missiles?|guided bomb)$', '', name).strip()}
    g = lambda *ks: next((raw[k] for k in ks if k in raw), None)
    m = kg(g('Projectile Mass', 'Mass'))
    if m:
        c['kg'] = m
    if g('Guidance'):
        c['gd'] = g('Guidance')
    asp = g('Aspect')
    if asp:
        c['asp'] = 'rear' if 'Rear' in asp else 'all'
    for k, o in (('Lock range in rear-aspect', 'lockR'), ('Lock range in all-aspect', 'lockA'), ('Lock range', 'lock'), ('Launch range', 'rng'),
                 ('Firing range', 'rng'), ('Range', 'rng'), ('Maximum overload', 'g'), ('Missile guidance time', 'gt')):
        if k in raw and num(raw[k]) is not None and o not in c:
            c[o] = num(raw[k])
    sp = g('Maximum speed')
    if sp:
        if re.search(r'm/s', sp):
            c['v'] = num(sp)
        else:
            c['mach'] = num(sp)
            c['v'] = round(num(sp) * MACH, 1)
    if g('Explosive Mass'):
        c['ex'] = kg(g('Explosive Mass'))
    if g('TNT equivalent'):
        c['tnt'] = kg(g('TNT equivalent'))
    if g('Explosive Type'):
        c['exp'] = g('Explosive Type')
    if 'IRCCM' in raw:
        c['irccm'] = True
    if g('Band'):
        c['band'] = g('Band')
    if g('Caliber') and num(g('Caliber')):
        c['cal'] = num(g('Caliber'))
    return c


def load_cards():
    air = json.load(open(os.path.join(HERE, 'airweapons.json'), encoding='utf-8'))['weapons']
    by_name = {}
    for key, w in air.items():
        by_name[w['n']] = w
    ground = json.load(open(os.path.join(HERE, 'units.json'), encoding='utf-8'))

    def get(ref):
        if ref[0] == 'air':
            w = by_name.get(ref[1])
            if not w:
                raise SystemExit('airweapons.json 里没有：' + ref[1])
            return norm(w['n'], w['raw'])
        if ref[0] == 'ground':
            for a in ground[ref[1]].get('ammo', []):
                if a.get('name') == ref[2]:
                    return norm(ref[2], a['card'])
            raise SystemExit('units.json 的 %s 里没有：%s' % (ref[1], ref[2]))
        return norm(ref[1], EXTRA[ref[1]])
    cards = {}
    for wid, ref in CARD.items():
        cards[wid] = get(ref)
    for wid, (base, patch) in EST.items():
        c = dict(cards[base])
        c.update(patch)
        if 'mach' in patch:
            c['v'] = round(patch['mach'] * MACH, 1)
        c['est'] = True
        c['like'] = cards[base]['n']
        cards[wid] = c
    variants = {}
    for key, (base, ref) in VARIANT.items():
        c = get(ref)
        c['base'] = base
        variants[key] = c
    return cards, variants


# ---------------------------------------------------------------- 飞行参数

def fly(thr, k, vcap, v0, tmax, dist=None, pulse=None, dt=0.005):
    """直线飞（不算重力、转弯）：返回 (到 dist 用了几秒 / 没到是 None, 最大速度, tmax 时的速度, tmax 时飞了多远, 到 dist 时的速度)"""
    t, v, x, vpk, tt, vd = 0.0, v0, 0.0, v0, None, None
    while t < tmax:
        a, acc = 0.0, 0.0
        for seg_t, seg_a in thr:
            if t < acc + seg_t:
                a = seg_a
                break
            acc += seg_t
        if pulse and pulse[0] <= t < pulse[0] + pulse[1]:
            a = pulse[2]
        v += (a - k * v * v) * dt
        if v > vcap:
            v = vcap
        if v < 1:
            v = 1
        x += v * dt
        t += dt
        vpk = max(vpk, v)
        if dist is not None and tt is None and x >= dist:
            tt, vd = t, v
    return tt, vpk, v, x, vd


def kin_of(wid, c, K):
    vcap = c['v']
    v0 = K.get('v0', 0)
    mode = K['m']
    out = {'m': mode}
    if mode == 'phys':
        m0, mp = c['kg'], K['mp']
        m1 = m0 - mp
        imp = mp * K['isp'] * G0
        pulse = None
        if K.get('pulse'):
            p_at, p_t, p_share = K['pulse']
            imp_p = imp * p_share
            imp -= imp_p
            pulse = (p_at, p_t, imp_p / ((m1 + mp * p_share * 0.5) * p_t))
        mp_main = mp * (1 - (K['pulse'][2] if K.get('pulse') else 0))
        tb = K.get('tb')
        if K.get('F'):                                            # 直接给每段的推力（牛顿）：质量按烧掉的总冲比例减
            tot = sum(t * f for t, f in K['F'])
            thr, used = [], 0.0
            for t, f in K['F']:
                seg = t * f
                m_mid = m0 - mp_main * (used + seg * 0.5) / tot
                thr.append((t, f / m_mid))
                used += seg
        elif isinstance(tb, tuple):
            t1, t2, share = tb
            mA = m0 - mp_main * share * 0.5                       # 助推段的平均质量
            mB = m0 - mp_main * share - mp_main * (1 - share) * 0.5
            thr = [(t1, imp * share / (mA * t1)), (t2, imp * (1 - share) / (mB * t2))]
        else:
            thr = [(tb, imp / ((m0 - mp_main * 0.5) * tb))]
        area = math.pi * (K['d'] / 2) ** 2
        k = 0.5 * RHO * K['cd'] * area / m1
        out['pulse'] = pulse
    elif mode == 'cruise':
        # 助推那一下每秒加多少：从参考发射速度加到巡航速度；涡喷的（巡航速度就是 0.9 马赫，跟载机差不多）至少每秒 25 米——
        #   载机飞得慢时打出去也追得上巡航速度
        thr = [(K['boost'], max((vcap - v0) / K['boost'] * 1.25, 25.0))]
        k = 0.0
        out['cruise'] = True
    else:
        tb, T = K['tb'], K['T']
        rng = c['rng'] * 1000.0
        if T <= 1.0:
            T = T * c['gt']          # 制导时间的几成
        ej = K.get('eject', 0)
        vs = max(v0, ej)

        def solve_a(kk):         # 烧完那一刻正好到最大速度：推力多大
            lo, hi = 1.0, 5000.0
            for _ in range(60):
                mid = (lo + hi) / 2
                _, vpk, vend, _, _ = fly([(tb, mid)], kk, 1e9, vs, tb)
                if vend < vcap:
                    lo = mid
                else:
                    hi = mid
            return (lo + hi) / 2
        if K.get('sus'):
            # 一直有续航：助推到最大速度，后面推力顶住阻力（k 给一个常见的数，飞行时间由最大速度定）
            k = 1.5e-4
            a1 = solve_a(k)
            sus_t = max(T - tb, 1.0) + 2.0
            thr = [(tb, a1), (sus_t, k * vcap * vcap)]
        else:
            lo, hi = 0.0, 5e-3
            for _ in range(60):
                mid = (lo + hi) / 2
                a1 = solve_a(mid)
                tt, _, _, _, _ = fly([(tb, a1)], mid, vcap, vs, T + 0.01, rng)
                if tt is None:       # 阻力太大：T 秒飞不到
                    hi = mid
                else:
                    lo = mid
            k = lo
            if k < 1e-7:
                k = 1e-6
            thr = [(tb, solve_a(k))]
        out['v0'] = vs
    out.setdefault('v0', v0)
    out['thr'] = [(round(t, 3), round(a, 1)) for t, a in thr]
    out['k'] = k
    # 满过载要多快（估）：升力 ∝ v²；低空密度大，不用到封顶速度就拉得满——空空 / 地空弹 2.2 马赫（封顶更低的按封顶的 85%），反坦克弹按封顶的 70%
    slow = wid in ('agm114', 'akd10', 'ataka', 'shturm', 'vikhr', 'hot3', 'tow', 'hj8', 'agm65', 'kd88', 'yj83k', 'kh29')
    out['vG'] = round(vcap * 0.7, 1) if slow else round(min(vcap * 0.85, 2.2 * MACH), 1)
    # 对照用的几个数：从参考发射速度打出去，最大到多快、几秒到卡上的发射距离（到不了写 None）、10 秒 / 20 秒飞多远
    pulse = out.get('pulse')
    gt = c.get('gt', 60)
    rng = c.get('rng')
    tt, vpk, _, _, vd = fly(out['thr'], k, vcap, out.get('v0', v0), gt, rng * 1000.0 if rng else None, pulse)
    _, _, v10, x10, _ = fly(out['thr'], k, vcap, out.get('v0', v0), 10.0, None, pulse)
    _, _, v20, x20, _ = fly(out['thr'], k, vcap, out.get('v0', v0), min(20.0, gt), None, pulse)
    out['ref'] = {'vpk': vpk, 'tt': tt, 'vd': vd, 'x10': x10, 'v10': v10, 'x20': x20, 'v20': v20}
    return out


# ---------------------------------------------------------------- 写 Lua

def lua(v):
    if isinstance(v, bool):
        return 'true' if v else 'false'
    if isinstance(v, (int, float)):
        if isinstance(v, float) and v.is_integer():
            return str(int(v))
        return ('%.6g' % v)
    return '"' + str(v).replace('\\', '\\\\').replace('"', '\\"') + '"'


CARD_KEYS = ['n', 'kg', 'gd', 'asp', 'lockR', 'lockA', 'lock', 'rng', 'mach', 'v', 'g', 'gt', 'ex', 'tnt', 'exp', 'irccm', 'band', 'cal', 'est', 'like', 'base']


def card_lua(c):
    return '{ ' + ', '.join('%s = %s' % (k, lua(c[k])) for k in CARD_KEYS if k in c and c[k] is not None) + ' }'


def kin_lua(kn):
    parts = ['thr = { ' + ', '.join('{ %s, %s }' % (lua(t), lua(a)) for t, a in kn['thr']) + ' }', 'k = %s' % ('%.4g' % kn['k']), 'vG = %s' % lua(kn['vG'])]
    if kn.get('pulse'):
        p = kn['pulse']
        parts.append('pulse = { at = %s, t = %s, a = %s }' % (lua(p[0]), lua(p[1]), lua(round(p[2], 1))))
    if kn.get('cruise'):
        parts.append('cruise = true')
    # 对照用（测试 tools/mock/wtmissiles.lua 拿服务器真飞出来的数跟它比）：v0 参考发射速度、pk 那样打出去最快到多少（米 / 秒）
    parts.append('v0 = %s' % lua(round(kn.get('v0', 0), 1)))
    parts.append('pk = %s' % lua(round(kn['ref']['vpk'], 1)))
    return '{ ' + ', '.join(parts) + ' }'


def main():
    cards, variants = load_cards()
    kins = {}
    for wid in list(cards) + list(variants):
        c = cards.get(wid) or variants[wid]
        if wid not in KIN:
            raise SystemExit('KIN 里没有 ' + wid)
        kins[wid] = kin_of(wid, c, KIN[wid])
    # 对照表
    print('%-8s %-18s %-22s %4s %5s %5s %4s %5s | %-6s %-34s k(1/km) %6s %6s %6s %6s' % (
        '武器', '战雷的卡', '制导', 'kg', 'km', 'm/s', 'G', '秒', '定法', '推力段（秒, 米/秒²）', '最快', '到射程', '10秒', '20秒'))
    for wid in sorted(kins, key=lambda w: (w not in cards, w)):
        c = cards.get(wid) or variants[wid]
        kn = kins[wid]
        r = kn['ref']
        print('%-8s %-18s %-22s %4.0f %5s %5.0f %4s %5s | %-6s %-34s %6.3f %6.0f %6s %5.1fkm %5.1fkm%s' % (
            wid, c['n'][:18], c.get('gd', '')[:22], c.get('kg', 0), c.get('rng', '-'), c['v'], c.get('g', '-'), c.get('gt', '-'), kn['m'],
            ' '.join('(%g,%g)' % (t, a) for t, a in kn['thr'])[:34], kn['k'] * 1000, r['vpk'], ('%.1fs' % r['tt']) if r['tt'] else '-',
            r['x10'] / 1000, r['x20'] / 1000, '  估' if c.get('est') else ''))
    if len(sys.argv) > 1 and sys.argv[1] == 'check':
        return
    L = []
    L.append('--!optimize 2')
    L.append('-- 自动生成（tools/wt/missiles.py）——不要手改，改生成器再跑。用户 12-05「导弹还原不对 跟战雷全部对齐」')
    L.append('-- C[武器号] = 这枚弹的战雷资料卡（官方维基各载具页面上的数，原样）：')
    L.append('--   n 战雷里的名字、kg 质量、gd 制导方式、asp 红外弹的 all 全向 / rear 只能后半球、lockR / lockA 后半球 / 全向截获距离（公里）、')
    L.append('--   lock 雷达导引头的截获距离（公里）、rng 发射距离（公里）、mach 最大速度（马赫，卡上写米 / 秒的没有）、v 最大速度（米 / 秒）、')
    L.append('--   g 最大过载、gt 制导时间（秒）、ex 装药 / tnt 当量（公斤）、exp 炸药、irccm 抗红外干扰、band 雷达波段、cal 口径（毫米）；')
    L.append('--   est = true：战雷里没有这一型，照 like 那张卡 + 公开资料估的')
    L.append('-- K[武器号] = 飞行参数（卡上没有、战雷也没公开，按公开资料和卡上的数反推——估，怎么推的见生成器文件头）：')
    L.append('--   thr 几段推力 { 秒, 米 / 秒² }、k 阻力（每米：减速度 = k·v²）、vG 满过载要多快（米 / 秒）、pulse 第二脉冲、cruise 巡航弹；')
    L.append('--   v0 / pk 对照用：从 v0 米 / 秒打出去、直飞，最快到 pk 米 / 秒（测试拿服务器飞出来的数跟它比）')
    L.append('-- V[WtShells 的弹] = 地空弹换型的卡（base：哪具发射架）')
    L.append('local M = {}')
    L.append('M.C = {')
    for wid in sorted(cards):
        L.append('  %s = %s,' % (wid, card_lua(cards[wid])))
    L.append('}')
    L.append('M.K = {')
    for wid in sorted(kins):
        L.append('  %s = %s,' % (wid, kin_lua(kins[wid])))
    L.append('}')
    L.append('M.V = {')
    for key in sorted(variants):
        L.append('  %s = %s,' % (key, card_lua(variants[key])))
    L.append('}')
    L.append('return M')
    open(OUT, 'w', encoding='utf-8').write('\n'.join(L) + '\n')
    print('写了', OUT, '：%d 张卡、%d 个换型' % (len(cards), len(variants)))


if __name__ == '__main__':
    main()
