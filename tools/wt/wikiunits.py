# 战雷官方维基车辆页 → 每辆车的数据（观瞄、辅助系统、改装表、弹药、机动）。给「每辆坦克的改装科技树」「每型坦克的瞄准镜」「逐系统对照战雷」用。
#   python3 -I tools/wt/wikiunits.py fetch <缓存目录> [只抓这几辆：我们的键 …]     把还没抓过的页抓下来（https://wiki.warthunder.com/unit/<id>，带浏览器 UA，一秒一页）
#   python3 -I tools/wt/wikiunits.py build <缓存目录>                               解析缓存里的页，写 tools/wt/units.json
#   python3 -I tools/wt/wikiunits.py show <缓存目录> <我们的键>                     打印这一辆解析出来的东西（核对用）
# 只取数据（名字、层级、点数、倍率这些事实），不取网站上的图标图片。MAP：我们科技树的键 → 战雷的单位 id（id 表见 https://wiki.warthunder.com/ground 等列表页）。
#   战雷里没有的车（我们自己加的 / 改型）不写进 MAP：用到的地方按最接近的一辆并标「估」。
import html
import json
import os
import re
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, 'units.json')
UA = 'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Safari/537.36'

# 我们的键（TechTree.lua 第一项）→ 战雷单位 id。near：战雷里没有这一型，借最接近的（用它的数据时标「估」）
MAP = {
    # 中国
    'cn_59': 'cn_type_59', 'cn_69': 'cn_type_69', 'cn_96': 'cn_ztz_96', 'cn_96a': 'cn_ztz_96a', 'cn_96b': 'cn_ztz_96b', 'cn_99': 'cn_ztz_99', 'cn_99a': 'cn_ztz_99a',
    'cn_86': 'cn_type_86', 'cn_zbd04g': 'cn_zbd_04a', 'cn_pgz09': 'cn_pgz_09', 'cn_hq17': 'cn_hq_17', 'cn_pgl625': 'cn_pgz_625_fb10', 'cn_fk2000': 'cn_fk_2000',
    'cn_t3485': 'cn_t_34_85_zis_53_no215', 'cn_su100': 'cn_su_100_1945',
    # 德国
    'de_leo1': 'germ_leopard_i', 'de_leo1a1a1': 'germ_leopard_i_a1', 'de_leo1a5': 'germ_leopard_1a5', 'de_kpz70': 'germ_kpz_70', 'de_leo2a4': 'germ_leopard_2a4',
    'de_leo2a5': 'germ_leopard_2a5', 'de_leo2a6': 'germ_leopard_2a6', 'de_leo2a7v': 'germ_leopard_2a7v', 'de_marder1a3': 'germ_marder_1a3',
    'de_gepard': 'germ_flakpz_i_gepard', 'de_gepard1a2': 'germ_flakpz_1a2_gepard',
    # 美国
    'us_m60': 'us_m60', 'us_m60a1': 'us_m60a1', 'us_m60a1rise': 'us_m60a1_rise_passive_era', 'us_m60a3': 'us_m60a3_tts', 'us_m1': 'us_m1_abrams', 'us_m1ip': 'us_m1_ip_abrams',
    'us_m1a1': 'us_m1a1_abrams', 'us_m1a1hc': 'us_m1a1_hc_abrams', 'us_m1a2': 'us_m1a2_abrams', 'us_m1a2sep': 'us_m1a2_sep_abrams', 'us_m1a2sep2': 'us_m1a2_sep2_abrams',
    'us_m1a2sep3': 'us_m1a2_sep3_abrams', 'us_m551': 'us_m551',
    'us_m42': 'us_m42_duster', 'us_m163': 'us_m163_vulcan', 'us_adats': 'us_adats_bradley', 'us_nasams': 'us_nasams_launcher',
    # 日本
    'jp_type74': 'jp_type_74', 'jp_type74g': 'jp_type_74_mod_g_kai', 'jp_type10': 'jp_type_10', 'jp_type87rcv': 'jp_type_87_rcv',
    # 俄罗斯
    'ru_t72a': 'ussr_t_72a', 'ru_t72b': 'ussr_t_72b', 'ru_t90a': 'ussr_t_90a', 'ru_t72b3': 'ussr_t_72b3_2011', 'ru_t90m': 'ussr_t_90m_2020', 'ru_t64a': 'ussr_t_64a_1971',
    'ru_t64b': 'ussr_t_64_b_1984', 'ru_t80b': 'ussr_t_80b', 'ru_t80u': 'ussr_t_80u', 'ru_t80bvm': 'ussr_t_80bvm', 'ru_bmp1': 'ussr_bmp_1', 'ru_bmp2': 'ussr_bmp_2',
    'ru_bmp2m': 'ussr_bmp_2m', 'ru_bmpt': 'ussr_bmpt', 'ru_pantsir': 'ussr_pantsyr_s1',
}
# 战雷里没有同名的：借最接近的一辆（用它的数据时标「估」）
NEAR = {
    'cn_t80u': 'ussr_t_80u',            # 我们的「进口 T-80U」
    'us_m2': 'us_m3_bradley',           # 战雷里是 M3 Bradley（骑兵型，炮塔武器同 M2）
    'us_m2a2': 'us_m3_bradley',         # 战雷的 us_m2a2 是 1935 年的轻型坦克，不是布雷德利；M2A2 借 M3 布雷德利
    'us_m2a3': 'us_m3a3_bradley',
    'de_leo2a0': 'germ_leopard_2a4_pzbtl_123',   # 战雷没有叫 2A0 的；最接近的是「豹 2（第 123 装甲营）」——最早一批量产型（原来借原型车 2K：它有门 20 毫米并列机炮，不像）
    'ru_t72': 'ussr_t_72a',             # 战雷没有 T-72 乌拉尔
    'cn_pgz95': 'cn_pgz_04a',           # 战雷里是 PGZ04A（PGZ95 的改进型：同样四管 25 毫米 + 四发前卫-2）
    'cn_zbl08g': 'cn_zbd_04a',          # 战雷没有 08 式；武器站同 04A（30 毫米 ZPT-99 + 红箭-73）
    'ru_strela1': 'ussr_9a35_m2',       # 战雷没有箭-1（9P31）；最接近的是箭-10M2
    'us_mshorad': 'us_lav_ad',          # 战雷没有 M-SHORAD；最接近的是 LAV-AD（机炮 + 毒刺）
}


def page_path(cache, uid):
    return os.path.join(cache, uid + '.html')


def fetch(cache, keys):
    os.makedirs(cache, exist_ok=True)
    todo = []
    for k, uid in sorted({**MAP, **NEAR}.items()):
        if keys and k not in keys:
            continue
        if uid not in todo and not (os.path.exists(page_path(cache, uid)) and os.path.getsize(page_path(cache, uid)) > 100000):
            todo.append(uid)
    for n, uid in enumerate(todo):
        url = 'https://wiki.warthunder.com/unit/' + uid
        r = subprocess.run(['curl', '-sS', '-L', '-m', '60', '-A', UA, '-o', page_path(cache, uid), '-w', '%{http_code}', url], capture_output=True, text=True)   # -L：有几个 id 会跳到大小写不同的地址
        code = r.stdout.strip()
        size = os.path.getsize(page_path(cache, uid)) if os.path.exists(page_path(cache, uid)) else 0
        print('%3d / %d  %s  %s  %d 字节' % (n + 1, len(todo), uid, code, size))
        if code != '200':
            os.remove(page_path(cache, uid))
        time.sleep(1.0)
    print('抓完了：缓存里 %d 页' % len([f for f in os.listdir(cache) if f.endswith('.html')]))


def text_of(s):
    s = re.sub(r'<script.*?</script>', ' ', s, flags=re.S)
    s = re.sub(r'<style.*?</style>', ' ', s, flags=re.S)
    s = re.sub(r'<[^>]+>', '\n', s)
    return [x.strip() for x in html.unescape(s).split('\n') if x.strip()]


def num(x):
    try:
        return float(x.replace(',', ''))
    except ValueError:
        return None


def parse(s):
    """一页 → { name, optics, support, mods, ammo, mobility … }；解析不出的那一项不写"""
    d = {}
    m = re.search(r'<title>(.*?)</title>', s, flags=re.S)
    if m:
        d['title'] = html.unescape(re.sub(r'\s+', ' ', m.group(1))).strip()
    L = text_of(s)

    def idx(word, start=0):
        for i in range(start, len(L)):
            if L[i] == word:
                return i
        return -1
    # 这辆车自己的研究点 / 购买价（数在标签前面一行）、历史模式的战斗等级、改装整套的研究点 / 银狮
    def before(word):
        i0 = idx(word)
        return num(L[i0 - 1]) if i0 > 0 else None
    eco = {'rp': before('Research'), 'sl': before('Purchase')}
    i0 = idx('Rank')
    if i0 >= 0 and L[i0 + 3:i0 + 4] == ['RB']:
        eco['br'] = num(L[i0 + 4])
    i0 = idx('Total cost of modifications')
    if i0 >= 0:
        eco['modRp'], eco['modSl'] = num(L[i0 + 1]), num(L[i0 + 2])
    d['eco'] = {k: v for k, v in eco.items() if v is not None}
    # 辅助系统：Support systems 到 Mobility 之间的每一行
    i, j = idx('Support systems'), idx('Mobility')
    if 0 <= i < j:
        d['support'] = L[i + 1:j]
    # 观瞄：Optics …（Laser rangefinder）… Gunner Commander Driver / Optics zoom a b c / Optical device a b c
    i = idx('Optics')
    if i >= 0:
        k = idx('Armaments', i)
        seg = L[i + 1:k if k > 0 else i + 20]
        o = {'lrf': 'Laser rangefinder' in seg}
        if 'Optics zoom' in seg:
            z = seg.index('Optics zoom')
            o['zoom'] = seg[z + 1:z + 4]
        if 'Optical device' in seg:
            z = seg.index('Optical device')
            o['device'] = seg[z + 1:z + 4]
        o['raw'] = seg
        d['optics'] = o
    # 改装表：<table class="game-unit_mods-table">，thead = 栏，每个 tr = 一级
    mods = []
    for tb in re.findall(r'<table class="game-unit_mods-table">(.*?)</table>', s, flags=re.S):
        hm = re.search(r'<thead>.*?<div>(.*?)</div>', tb, flags=re.S)
        cat = html.unescape(re.sub(r'<[^>]+>', '', hm.group(1))).strip() if hm else '?'
        body = tb.split('<tbody>', 1)[1] if '<tbody>' in tb else ''   # 页面里 tbody 没有闭合标签
        tiers = []
        for tr in re.findall(r'<tr>(.*?)</tr>', body, flags=re.S):
            row = []
            for td in re.findall(r'<td>(.*?)</td>', tr, flags=re.S):
                bm = re.search(r'data-mod-id="([^"]*)"', td)
                if not bm:
                    continue
                pop = html.unescape(re.search(r'data-feature-popover="([^"]*)"', td).group(1)) if 'data-feature-popover' in td else ''
                name = re.search(r'<span>(.*?)</span>\s*</button>', td, flags=re.S)
                rp = re.search(r'Research:</span><span>([\d,]+)', pop)
                sl = re.search(r'Purchase:</span><span>([\d,]+)', pop)
                desc = re.search(r'game-unit_popover-content"><div>(.*?)</div>', pop, flags=re.S)
                row.append({'id': bm.group(1), 'name': html.unescape(re.sub(r'<[^>]+>', '', name.group(1))).strip() if name else bm.group(1),
                            'rp': int(rp.group(1).replace(',', '')) if rp else None, 'sl': int(sl.group(1).replace(',', '')) if sl else None,
                            'desc': re.sub(r'\s+', ' ', re.sub(r'<[^>]+>', ' ', desc.group(1))).strip() if desc else ''})
            tiers.append(row)
        mods.append({'cat': cat, 'tiers': tiers})
    if mods:
        d['mods'] = mods
    # 弹药：每件武器一张 <table class="game-unit_belt-list">（炮弹表：名字、类型、六个距离的穿深；机炮 / 机枪是弹链表）。
    #   每一行的名字按钮上带一张资料卡（data-feature-popover，转义了两层）：弹的全称、口径、弹重、初速、引信、装药、TNT 当量、
    #   导弹的制导方式 / 射程 / 速度 / 制导时间；里面再套一张穿深表（0° / 30° / 60° × 六个距离；破甲弹是射流穿深、榴弹是高爆穿深）
    ammo, guns = [], []
    # 武器按「预设」分页（weapon-preset-N：有的车装了某项改装换一套武器，比如 BMP-1 → BMP-1P）；每件武器一块 game-unit_weapon：
    #   标题（型号）、备弹、弹链 / 弹匣容量、装填（基础乘员 → 王牌）、射速、俯仰范围，后面跟它的弹药表
    presets = re.split(r'<div id="weapon-preset-(\d+)"', s)
    blocks = []
    if len(presets) > 1:
        for q in range(1, len(presets), 2):
            blocks.append((int(presets[q]), presets[q + 1]))
    else:
        blocks.append((0, s))
    for pi, body in blocks:
        for wb in body.split('<div class="game-unit_weapon">')[1:]:
            tm = re.search(r'game-unit_weapon-title">(.*?)</span>', wb, flags=re.S)
            sm = re.search(r'href="/collections/weapon/([^"]*)"', tm.group(1)) if tm else None
            g = {'preset': pi, 'title': re.sub(r'\s+', ' ', html.unescape(re.sub(r'<[^>]+>', ' ', tm.group(1)))).strip() if tm else '?', 'slug': sm.group(1) if sm else None}
            head = wb.split('<table class="game-unit_belt-list">')[0]
            hl = [x.replace('\xa0', ' ') for x in text_of(re.sub(r'data-feature-popover="[^"]*"', '', head))]
            def after(word):
                return hl[hl.index(word) + 1] if word in hl and hl.index(word) + 1 < len(hl) else None
            v = after('Ammunition')
            if v:
                g['rounds'] = num(v.split()[0])
            v = after('Belt capacity')
            if v:
                g['belt'] = num(v.split()[0])
            v = after('First-order')
            if v:
                g['ready'] = num(v.split()[0])
            v = after('Fire rate')
            if v:
                g['rof'] = num(v.split()[0])
            v = after('Vertical guidance')
            if v:
                mm = re.match(r'(-?[\d.]+) / (-?[\d.]+)', v)
                if mm:
                    g['elev'] = [float(mm.group(1)), float(mm.group(2))]
            mm = re.search(r'([\d.]+) → ([\d.]+) s', ' '.join(hl))
            if mm:
                g['reload'] = [float(mm.group(1)), float(mm.group(2))]
            else:   # 自动装弹机：只有一个数（乘员练不练都一样）
                v = after('Reload')
                mm = re.match(r'([\d.]+) s$', v or '')
                if mm:
                    g['reload'] = [float(mm.group(1)), float(mm.group(1))]
            # 这件武器自己的转速（主炮：炮塔；车顶机枪：枪架）：水平 / 俯仰各八个数——
            #   基础乘员 [历史满改, 历史原厂, 街机满改, 街机原厂] → 王牌乘员 [同样四个]；这里留历史模式的 [满改, 原厂, 王牌满改, 王牌原厂]
            def rot(word):
                if 'Turret Rotation Speed' not in hl or word not in hl:
                    return None
                z = hl.index(word, hl.index('Turret Rotation Speed'))
                seg = hl[z + 1:z + 10]
                if len(seg) >= 9 and seg[4] == '→':
                    a = [num(x) for x in seg[0:4]]
                    b = [num(x) for x in seg[5:9]]
                    if None not in a and None not in b:
                        return [a[0], a[1], b[0], b[1]]
                return None
            v = rot('Horizontal')
            if v:
                g['trav'] = v
            v = rot('Vertical')
            if v:
                g['travV'] = v
            for f in ('Two-plane stabilizer', 'Vertical stabilizer', 'Horizontal stabilizer', 'Shoulder stop', 'Autoloader'):
                if f in hl:
                    g.setdefault('feat', []).append(f)
            tb = re.search(r'<table class="game-unit_belt-list">(.*?)</table>', wb, flags=re.S)
            rows = []
            belts = False
            if tb:
                tb = tb.group(1)
                belts = '>Type<' not in tb.split('</thead>')[0]
                for tr in re.findall(r'<tr>(.*?)</tr>', tb.split('<tbody>', 1)[1] if '<tbody>' in tb else tb, flags=re.S):
                    pm = re.search(r'data-feature-popover="([^"]*)"', tr)
                    cells = [re.sub(r'\s+', ' ', html.unescape(re.sub(r'<[^>]+>', ' ', re.sub(r'data-feature-popover="[^"]*"', '', c)))).strip()
                             for c in re.findall(r'<td[^>]*>(.*?)</td>', tr, flags=re.S)]
                    if not cells:
                        continue
                    a = {'name': cells[0]}
                    nums = [num(c) for c in cells[1:]]
                    if len(cells) >= 8 and all(v is not None for v in nums[-6:]):
                        a['pen'] = nums[-6:]
                        if nums[0] is None:
                            a['type'] = cells[1]
                    if pm:
                        p1 = html.unescape(pm.group(1))
                        inner = re.search(r'data-bs-content="([^"]*)"', p1)
                        card = [c.replace('\xa0', ' ') for c in text_of(re.sub(r'data-bs-content="[^"]*"', '', p1))]
                        if len(card) > 1 and card[1] not in ('Armor penetration (max.)',):
                            a['full'] = card[1]
                        kv = {}
                        for i2 in range(len(card) - 1):
                            if card[i2] in ('Caliber', 'Projectile Mass', 'Muzzle Velocity', 'Fuze Delay', 'Fuze Sensitivity', 'Explosive Type', 'Explosive Mass',
                                            'TNT equivalent', 'Guidance', 'Launch range', 'Maximum speed', 'Missile guidance time', 'Armor penetration (max.)',
                                            'Arming distance', 'Trigger radius', 'Ricochet', 'Maximum overload', 'Aspect', 'Lock range', 'Lock range in rear-aspect',
                                            'Seeker', 'Guidance time', 'Self-destruction time', 'Fire on the move', 'Speed', 'Range', 'Launch range in all-aspect',
                                            'Lock range in all-aspect', 'Flight range', 'ECCM', 'Type'):
                                kv[card[i2]] = card[i2 + 1]
                        if kv:
                            a['card'] = kv
                        a['raw'] = card
                        fill = [c for c in card if c.startswith('Belt filling:')]
                        if fill:
                            a['belt'] = fill[0].split(':', 1)[1].strip().split('/')
                            a['beltNames'] = {c.split(':', 1)[0].strip(): c.split(':', 1)[1].strip() for c in card if ':' in c and not c.startswith('Belt filling')}
                        if inner:
                            it = [c.replace('\xa0', ' ') for c in text_of(html.unescape(inner.group(1)))]
                            pt = {}
                            if 'Cumulative jet' in it:
                                z = it.index('Cumulative jet')
                                pt['jet'] = [num(v.replace(' mm', '')) for v in it[z + 4:z + 7]]
                            if 'High-explosive fragmentation' in it:
                                z = it.index('High-explosive fragmentation')
                                pt['he'] = num(it[z + 1].replace(' mm', ''))
                            for z, c in enumerate(it):
                                if c == '10 m' and z + 3 < len(it):
                                    pt['ke'] = [[num(v) for v in it[z + q * 4 + 1:z + q * 4 + 4]] for q in range(6)]   # 六个距离 × [0°, 30°, 60°]
                                    break
                            a['pt'] = pt
                    rows.append(a)
            g['belts'] = bool(belts)
            g['rows'] = rows
            guns.append(g)
            if not belts and pi == 0:
                ammo.extend(rows)
    if ammo:
        d['ammo'] = ammo
    if guns:
        d['guns'] = guns
    # 原厂 / 满改两套数（历史模式）：页面上同一格里放了四个数，类名 show-char-rb-mod-ref（历史模式、改装全装上）、
    #   show-char-rb-mod-basic（历史模式、原厂）、show-char-ab-mod-*（街机，不要）。发动机功率、炮塔转速（水平 / 俯仰，基础乘员那一组在前）
    def two(label, start=0):
        j = s.find(label, start)
        if j < 0:
            return None
        seg = s[j:j + 900]
        a = re.search(r'show-char-rb-mod-ref[^>]*>([\d.,]+)<', seg)
        b = re.search(r'show-char-rb-mod-basic[^>]*>([\d.,]+)<', seg)
        return [num(a.group(1)), num(b.group(1))] if a and b else None
    st = {}
    v = two('<span>Engine power</span>')
    if v:
        st['hp'] = v
    j = s.find('Turret Rotation Speed')
    if j >= 0:
        v = two('<span>Horizontal</span>', j)
        if v:
            st['trav'] = v
        v = two('<span>Vertical</span>', j)
        if v:
            st['elev'] = v
    m = re.search(r'Reload</span>\s*<span class="game-unit_chars-info">basic crew → aces</span>\s*</div>\s*<div class="game-unit_chars-subline">\s*<span></span>\s*<span class="game-unit_chars-value">\s*([\d.]+) → ([\d.]+) s', s)
    if m:
        st['reload'] = [float(m.group(1)), float(m.group(2))]
    m = re.search(r'Crew</span>\s*<span class="game-unit_chars-value">\s*(\d+) persons', s)
    if m:
        st['crew'] = int(m.group(1))
    # 主炮（第一件武器）的装填：上面那条正则碰到自动装弹机的车会抓到后面机枪的「6.5 → 5 s」——照第一件武器那一块里解析出来的
    if guns and guns[0].get('reload'):
        st['reload'] = guns[0]['reload']
    elif guns:
        st.pop('reload', None)
    # 基础装甲（资料卡上的「车体 / 炮塔：正面 / 侧面 / 后面」，钢板厚度，不是复合装甲的等效）、可见度
    i = idx('front / side / back')
    if i >= 0:
        seg = L[i:i + 8]
        arm = {}
        for word, key in (('Hull', 'hull'), ('Turret', 'tur')):
            if word in seg:
                mm = re.match(r'([\d.]+) / ([\d.]+) / ([\d.]+)\s*mm', seg[seg.index(word) + 1].replace('\xa0', ' '))
                if mm:
                    arm[key] = [float(mm.group(1)), float(mm.group(2)), float(mm.group(3))]
        if arm:
            d['armor'] = arm
    i = idx('Visibility')
    if i >= 0:
        mm = re.match(r'([\d.]+) %', L[i + 1])
        if mm:
            st['vis'] = float(mm.group(1))
    if st:
        d['stats'] = st
    # 经济：维修费（历史模式：原厂 → 满改）、乘员训练 / 专家 / 王牌、收益倍数（银狮：街机 / 历史 / 全真，研发点）
    i = idx('Repair cost')
    if i >= 0:
        seg = L[i:i + 40]
        ec = d.setdefault('eco', {})
        if 'RB' in seg:
            mm = re.match(r'([\d,]+) → ([\d,]+)', seg[seg.index('RB') + 1])
            if mm:
                ec['repair'] = [num(mm.group(1)), num(mm.group(2))]
        for word, key in (('Crew training', 'crewSl'), ('Experts', 'expertSl'), ('Aces', 'aceGe'), ('Research Aces', 'aceRp')):
            if word in seg:
                v = num(seg[seg.index(word) + 1])
                if v is not None:
                    ec[key] = v
        if 'Reward multiplier' in seg:
            z = seg.index('Reward multiplier')
            mm = re.match(r'(\d+) / (\d+) / (\d+) %', seg[z + 2] if z + 2 < len(seg) else '')
            if mm:
                ec['slMul'] = [int(mm.group(1)), int(mm.group(2)), int(mm.group(3))]
            mm = re.match(r'(\d+) %', seg[z + 3] if z + 3 < len(seg) else '')
            if mm:
                ec['rpMul'] = int(mm.group(1))
    # 机动：前进 / 倒车速度（两个数：历史模式、街机——街机的快一成，取第一个）、重量
    i = idx('Max speed')
    if i >= 0:
        seg = L[i:i + 30]
        mob = {}
        if 'Forward' in seg:
            z = seg.index('Forward')
            mob['fwd'] = [num(seg[z + 1]), num(seg[z + 2])]
        if 'Backward' in seg:
            z = seg.index('Backward')
            mob['rev'] = [num(seg[z + 1]), num(seg[z + 2])]
        if 'Weight' in seg:
            z = seg.index('Weight')
            mob['t'] = num(seg[z + 1])
        if 'Power-to-weight ratio' in seg:   # 功重比（马力 / 吨）：[历史满改, 历史原厂]
            z = seg.index('Power-to-weight ratio')
            mob['pw'] = [num(seg[z + 1]), num(seg[z + 2])]
        d['mobility'] = mob
    return d


def build(cache):
    out = {}
    miss = []
    for k, uid in sorted({**MAP, **NEAR}.items()):
        p = page_path(cache, uid)
        if not os.path.exists(p):
            miss.append(k + '=' + uid)
            continue
        d = parse(open(p, encoding='utf-8', errors='replace').read())
        d['unit'] = uid
        if k in NEAR:
            d['near'] = True
        out[k] = d
    json.dump(out, open(OUT, 'w', encoding='utf-8'), ensure_ascii=False, indent=1, sort_keys=True)
    print('写好了 %s：%d 辆；没抓到的 %d：%s' % (OUT, len(out), len(miss), ' '.join(miss)))


def show(cache, key):
    uid = MAP.get(key) or NEAR.get(key) or key
    d = parse(open(page_path(cache, uid), encoding='utf-8', errors='replace').read())
    print(uid, d.get('title'))
    print('辅助系统', d.get('support'))
    o = d.get('optics') or {}
    print('观瞄 激光测距', o.get('lrf'), '倍率（炮长 / 车长 / 驾驶员）', o.get('zoom'), '设备', o.get('device'))
    for c in d.get('mods', []):
        print('改装 ·', c['cat'])
        for t, row in enumerate(c['tiers']):
            print('   %s  %s' % (['I', 'II', 'III', 'IV', 'V'][t], '、'.join('%s（%s RP）' % (m['name'], m['rp']) for m in row)))
    for a in d.get('ammo', []):
        print('弹', a['name'], a['type'], a['pen'])
    print('机动', d.get('mobility'))


if __name__ == '__main__':
    cmd = sys.argv[1] if len(sys.argv) > 1 else ''
    if cmd == 'fetch':
        fetch(sys.argv[2], set(sys.argv[3:]))
    elif cmd == 'build':
        build(sys.argv[2])
    elif cmd == 'show':
        show(sys.argv[2], sys.argv[3])
    else:
        print(__doc__ or '用法见文件头')
