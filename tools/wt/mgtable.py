# 战雷官方维基车辆页里的机枪（tools/wt/units.json）→ src/ReplicatedStorage/WtMg.lua：每辆车每挺机枪的型号、射速、弹带容量、备弹、
#   换弹时间、默认弹带里哪几发是曳光弹、六个距离的穿深。
#   python3 -I tools/wt/mgtable.py            生成 WtMg.lua，打印对照
#   python3 -I tools/wt/mgtable.py report     只打印对照，不写文件
# 用户 12-06「现在机枪弹道不太真实 不太还原」：原来所有坦克共用一挺「并列机枪」（750 发 / 分、每发都是曳光弹）。战雷里每辆车的机枪各是各的：
#   M240 940 发 / 分、MG3A1 1200、PKT 700、74 式 700……默认弹带「AP/T」两发一颗曳光、74 式「AP/AP/T」三发一颗、M2HB「API-T/I/AP/API-T」。
# 对法：我们的 coax ↔ 战雷标「(coaxial)」的那挺（有 7.62 / 5.8 毫米的先用它：M1A2 SEP 还有一挺 12.7 毫米并列）；没标的取口径最小的；
#   hmg ↔ 12.7 / 14.5 毫米、不是并列的那挺（没有就用并列的大口径）；pkt（BMPT）↔ 并列的 PKT(M)。
#   一辆车（VehDefs 的 id）对着几棵科技树的，取第一棵（报告里列出来）。战雷没有这辆车（BRDM-2）的不写：照 VehDefs 原来的数。
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
U = json.load(open(os.path.join(HERE, 'units.json'), encoding='utf-8'))
O = json.load(open(os.path.join(HERE, 'ours.json'), encoding='utf-8'))
OUT = os.path.join(ROOT, 'src', 'ReplicatedStorage', 'WtMg.lua')


def cal(title):
    m = re.match(r'([\d.]+) mm', title)
    return float(m.group(1)) if m else 99.0


def short(title):
    t = re.sub(r'\s*machine gun', '', title)
    t = re.sub(r'\s*\(coaxial\)', '', t)
    return t.strip()


def default_row(g):
    rows = g.get('rows') or []
    d = [r for r in rows if r.get('name') == 'Default']
    return (d or rows[:1] or [None])[0]


def tracers(belt):
    # 弹带里每一发是不是曳光弹：名字以 -T 结尾（API-T、AP-T）或者就叫 T
    return ''.join('T' if (b == 'T' or b.endswith('-T') or '-T(' in b) else '.' for b in belt)


def rec(g):
    r = default_row(g)
    belt = (r or {}).get('belt') or []
    rl = g.get('reload') or []
    out = {
        'n': short(g['title']),
        'rof': g.get('rof'),
        'belt': g.get('belt'),
        'rounds': g.get('rounds'),
        'rl': [float(x) for x in rl] if rl else None,
        'tr': tracers(belt) if belt else None,
        'fill': '/'.join(belt) if belt else None,
        'pen': (r or {}).get('pen'),
    }
    return out


def pick(guns, want):
    mgs = [g for g in guns if 'machine gun' in g.get('title', '')]
    if not mgs:
        return None
    co = [g for g in mgs if '(coaxial)' in g['title']]
    if want == 'coax' or want == 'pkt':
        small = [g for g in co if cal(g['title']) < 10]
        if small:
            return small[0]
        if co:
            return co[0]
        return sorted(mgs, key=lambda g: cal(g['title']))[0]
    if want == 'hmg':
        big = [g for g in mgs if cal(g['title']) >= 12 and '(coaxial)' not in g['title']]
        if big:
            return big[0]
        big = [g for g in mgs if cal(g['title']) >= 12]
        return big[0] if big else None
    return None


def main():
    only_report = len(sys.argv) > 1 and sys.argv[1] == 'report'
    plays = {}
    for k in sorted(O):
        plays.setdefault(O[k]['play'], []).append(k)
    T = {}
    lines = []
    for vid in sorted(plays):
        keys = [k for k in plays[vid] if k in U]
        if not keys:
            lines.append('-- %-10s 战雷里没有（%s）：照 VehDefs' % (vid, ','.join(plays[vid])))
            continue
        k = keys[0]
        guns = U[k]['guns']
        ent = {}
        for want in ('coax', 'hmg', 'pkt'):
            if want == 'pkt' and vid != 'bmpt':
                continue
            if want == 'coax' and vid == 'bmpt':
                continue
            g = pick(guns, want)
            if g and g.get('rof'):
                ent[want] = rec(g)
        if ent:
            T[vid] = ent
            lines.append('-- %-10s ← %-14s %s' % (vid, k, '；'.join('%s=%s %s 发/分 %s' % (w, e['n'], int(e['rof']), e['tr']) for w, e in ent.items())))
        if len(keys) > 1:
            lines.append('--   （%s 也对着这辆车，取 %s）' % (','.join(keys[1:]), k))
    print('\n'.join(lines))
    if only_report:
        return

    def lua(v):
        if v is None:
            return 'nil'
        if isinstance(v, bool):
            return 'true' if v else 'false'
        if isinstance(v, (int, float)):
            return ('%d' % v) if float(v).is_integer() else ('%g' % v)
        if isinstance(v, str):
            return '"%s"' % v.replace('\\', '\\\\').replace('"', '\\"')
        if isinstance(v, list):
            return '{ ' + ', '.join(lua(x) for x in v) + ' }'
        raise TypeError(v)

    L = ['-- 自动生成（tools/wt/mgtable.py，数据是战雷官方维基各车型页：tools/wt/units.json）——不要手改，改生成器再跑',
         '-- 每辆车（VehDefs 的 id）每挺机枪（coax 并列、hmg 车长的大口径、pkt BMPT 的并列）照战雷那一辆车：',
         '--   n 型号、rof 射速（发 / 分）、belt 一条弹带几发、rounds 一共带几发、rl 换弹带（秒：基础乘员、王牌乘员）、',
         '--   tr 默认弹带每一发是不是曳光弹（T 是、. 不是，按顺序循环）、fill 默认弹带、pen 10 / 100 / 500 / 1000 / 1500 / 2000 米的穿深（毫米）',
         '--   用法：VehDefs.wOf(d, wid)（射速、弹带、备弹、换弹）、Ballistics.mgTracer（哪几发画曳光）']
    L.append('return {')
    for vid in sorted(T):
        parts = []
        for w in ('coax', 'pkt', 'hmg'):
            if w in T[vid]:
                e = T[vid][w]
                parts.append('%s = { n = %s, rof = %s, belt = %s, rounds = %s, rl = %s, tr = %s, fill = %s, pen = %s }' % (
                    w, lua(e['n']), lua(e['rof']), lua(e['belt']), lua(e['rounds']), lua(e['rl']), lua(e['tr']), lua(e['fill']), lua(e['pen'])))
        L.append('  %s = {\n    %s,\n  },' % (vid, ',\n    '.join(parts)))
    L.append('}')
    open(OUT, 'w', encoding='utf-8').write('\n'.join(L) + '\n')
    print('写好了 %s：%d 辆车' % (os.path.relpath(OUT, ROOT), len(T)))


if __name__ == '__main__':
    main()
