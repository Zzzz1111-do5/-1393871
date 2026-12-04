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
    'ru_bmp2m': 'ussr_bmp_2m', 'ru_bmpt': 'ussr_bmpt',
}
# 战雷里没有同名的：借最接近的一辆（用它的数据时标「估」）
NEAR = {
    'cn_t80u': 'ussr_t_80u',            # 我们的「进口 T-80U」
    'us_m2': 'us_m3_bradley',           # 战雷里是 M3 Bradley（骑兵型，炮塔武器同 M2）
    'us_m2a2': 'us_m3_bradley',         # 战雷的 us_m2a2 是 1935 年的轻型坦克，不是布雷德利；M2A2 借 M3 布雷德利
    'us_m2a3': 'us_m3a3_bradley',
    'de_leo2a0': 'germ_leopard_2k',     # 战雷没有 2A0；最接近的是原型 2K / 量产型 2A4
    'ru_t72': 'ussr_t_72a',             # 战雷没有 T-72 乌拉尔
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
    # 弹药：Available ammunition 后面的表（名字、类型、六个距离的穿深）
    ammo = []
    for i in [k for k, x in enumerate(L) if x == 'Available ammunition']:
        k = i + 1
        while k < len(L) and L[k] != '2000 m':
            k += 1
        k += 1
        while k + 7 < len(L):
            row = L[k:k + 8]
            if all(num(v) is not None for v in row[2:8]) and num(row[0]) is None:
                ammo.append({'name': row[0], 'type': row[1], 'pen': [num(v) for v in row[2:8]]})
                k += 8
            else:
                break
    if ammo:
        d['ammo'] = ammo
    # 机动：前进 / 倒车速度（历史模式那一列是第二个数）、重量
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
