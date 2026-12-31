# 战雷官方维基的飞机 / 直升机页面 → 每种挂载武器的资料卡（tools/wt/airweapons.json）：
#   python3 -I tools/wt/airweapons.py fetch <缓存目录>     把 air.json 里那 62 架还没抓的页面抓下来（https://wiki.warthunder.com/unit/<id>，一秒一页）
#   python3 -I tools/wt/airweapons.py build <缓存目录>     解析 → tools/wt/airweapons.json
#   python3 -I tools/wt/airweapons.py show <缓存目录> <武器 id 或名字里的字>
# 用户 12-04「以及各种弹道 全部百分百还原战雷」：机载导弹 / 炸弹 / 火箭弹的质量、制导方式、锁定距离、发射距离、最大速度（马赫）、
#   最大过载、制导时间、装药 / TNT 当量——资料卡在每架飞机页面的挂载表里（按钮的 data-feature-popover，里面是一张卡），
#   同一种武器在各架飞机页面上是同一张卡（按 /collections/weapon/<id> 的 id 归并）。只取数，不取图标。
import html
import json
import os
import re
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, 'airweapons.json')
UA = 'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0 Safari/537.36'


def units():
    return sorted(json.load(open(os.path.join(HERE, 'air.json'), encoding='utf-8')).keys())


def fetch(cache):
    os.makedirs(cache, exist_ok=True)
    n = 0
    for uid in units():
        f = os.path.join(cache, uid + '.html')
        if os.path.exists(f) and os.path.getsize(f) > 60000:
            continue
        r = subprocess.run(['curl', '-sS', '-m', '40', '-A', UA, '-o', f, '-w', '%{http_code}', 'https://wiki.warthunder.com/unit/' + uid],
                           capture_output=True, text=True)
        print(uid, r.stdout.strip(), os.path.getsize(f) if os.path.exists(f) else 0)
        n += 1
        time.sleep(1.0)
    print('抓了 %d 页' % n)


def num(v):
    """'84.5 kg' → 84.5；'11 km' → 11；'2.5 M' → 2.5；'30 G' → 30；'60 s' → 60"""
    m = re.match(r'^\s*([\d.,]+)', v.replace('\xa0', ' '))
    if not m:
        return None
    try:
        return float(m.group(1).replace(',', ''))
    except ValueError:
        return None


FIELDS = {
    'Projectile Mass': 'kg', 'Mass': 'kg', 'Guidance': 'gd', 'Aspect': 'aspect', 'Lock range in rear-aspect': 'lockR', 'Lock range in all-aspect': 'lockA',
    'Lock range': 'lock', 'Launch range': 'rng', 'Maximum speed': 'mach', 'Maximum overload': 'g', 'Missile guidance time': 'gt',
    'Explosive Type': 'exp', 'Explosive Mass': 'ex', 'TNT equivalent': 'tnt', 'Armor penetration': 'pen', 'Fuse delay': 'fd', 'Fuse sensitivity': 'fs',
    'Caliber': 'cal', 'Projectile Speed': 'v', 'Projectile speed': 'v', 'ECCM': 'eccm', 'Firing range': 'rng', 'Range': 'rng',
    'IRCCM': 'irccm', 'Fuze Delay': 'fd', 'Fuze Sensitivity': 'fs', 'Band': 'band', 'Shoot down': 'shoot', 'Ammunition': 'ammo',
}
TEXT = {'gd', 'aspect', 'exp', 'eccm', 'irccm', 'band', 'shoot', 'ammo'}


def parse_page(path):
    s = open(path, encoding='utf-8', errors='replace').read()
    out = []
    for m in re.finditer(r'data-feature-popover="([^"]*)"', s):
        pop = html.unescape(m.group(1))
        pop = re.sub(r'<svg.*?</svg>', '', pop, flags=re.S)
        mid = re.search(r'href="/collections/weapon/([^"]+)"', pop)
        mname = re.search(r'game-unit_popover-header">\s*<span>(.*?)</span>', pop, flags=re.S)
        if not mname:
            continue
        # 没有收藏页链接的（挂它的载具太少：天燕-90、鹰击-83K、R-98、LS-6……）也要——12-05 以前这里直接跳过，这些弹的卡就漏了；
        #   发动机的卡（WS-10B、AL-31F）没有制导 / 装药那几栏，不要
        if not mid and not re.search(r'>(Guidance|Explosive Mass|Explosive Type|TNT equivalent)<', pop):
            continue
        rec = {'id': mid.group(1) if mid else '-', 'n': html.unescape(re.sub(r'<[^>]+>', '', mname.group(1))).strip()}
        rec['n'] = re.sub(r'^\d+\s*[×x]\s*', '', rec['n'])   # 「2 × AIM-9M …」→「AIM-9M …」
        raw = {}
        for h, v in re.findall(r'game-unit_chars-header">(.*?)</div>\s*<div class="game-unit_chars-value">(.*?)</div>', pop, flags=re.S):
            h = html.unescape(re.sub(r'<[^>]+>', '', h)).strip()
            v = html.unescape(re.sub(r'<[^>]+>', '', v)).replace('\xa0', ' ').strip()
            raw[h] = v
            k = FIELDS.get(h)
            if k == 'mach':   # 最大速度：空空 / 空地导弹写马赫（2.5 M），反坦克导弹写米 / 秒（220 m/s）
                if re.search(r'm/s', v):
                    rec['spd'] = num(v)
                else:
                    rec['mach'] = num(v)
            elif k:
                rec[k] = v if k in TEXT else num(v)
        rec['raw'] = raw
        out.append(rec)
    return out


def build(cache):
    weapons, by_unit, unknown = {}, {}, {}
    for uid in units():
        f = os.path.join(cache, uid + '.html')
        if not os.path.exists(f) or os.path.getsize(f) < 60000:
            print('!! 没抓到', uid)
            continue
        ws = parse_page(f)
        ids = []
        for r in ws:
            r['id'] = r['id'] + '|' + r['n']   # 同一个收藏页 id 下有几型（红箭-8A / C / E / H）：连名字一起当键
            if r['id'] not in ids:
                ids.append(r['id'])
            for h in r['raw']:
                if h not in FIELDS:
                    unknown[h] = unknown.get(h, 0) + 1
            old = weapons.get(r['id'])
            if old is None:
                weapons[r['id']] = {k: v for k, v in r.items() if k != 'id'}
            else:
                for k, v in r.items():   # 同一种武器各页面上的卡应该一样：不一样的报出来
                    if k in ('id', 'raw', 'n'):
                        continue
                    if old.get(k) != v:
                        print('!! %s 的 %s 各页不一样：%s / %s（%s）' % (r['id'], k, old.get(k), v, uid))
        by_unit[uid] = ids
    json.dump({'weapons': weapons, 'units': by_unit}, open(OUT, 'w', encoding='utf-8'), ensure_ascii=False, indent=1, sort_keys=True)
    print('一共 %d 种武器、%d 架；没认的栏：%s' % (len(weapons), len(by_unit), unknown))


def show(cache, word):
    d = json.load(open(OUT, encoding='utf-8'))
    for wid, r in sorted(d['weapons'].items()):
        if word.lower() in wid.lower() or word.lower() in r['n'].lower():
            print(wid, json.dumps({k: v for k, v in r.items() if k != 'raw'}, ensure_ascii=False))


if __name__ == '__main__':
    cmd = sys.argv[1] if len(sys.argv) > 1 else ''
    if cmd == 'fetch':
        fetch(sys.argv[2])
    elif cmd == 'build':
        build(sys.argv[2])
    elif cmd == 'show':
        show(sys.argv[2], sys.argv[3])
    else:
        print(__doc__ or '用法见文件头')
