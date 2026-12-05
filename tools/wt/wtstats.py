# 战雷官方维基的资料卡（tools/wt/units.json）→ 每辆地面车的数（src/ReplicatedStorage/WtStats.lua）：
#   python3 -I tools/wt/wtstats.py [输出文件]        生成（默认写 src/ReplicatedStorage/WtStats.lua），打印对照报告
#   python3 -I tools/wt/wtstats.py report            只打印报告
# 用户 12-04「我需要这个游戏跟战雷的一致度提高一百倍」「我需要完美还原 完美还原 百分百还原 这是硬要求」：
#   每辆车的机动（前进 / 倒车极速、功率、重量）、乘员数、可见度、基础装甲、战斗等级、维修费、收益倍数，
#   每件武器的备弹 / 待发弹 / 弹链容量 / 射速 / 装填（基础乘员 → 王牌）/ 俯仰范围 / 水平和俯仰转速（原厂、满改 × 基础乘员、王牌），
#   炮长 / 车长 / 驾驶员的观瞄倍率和夜视 / 热像——都照战雷那辆车的资料卡（历史模式那一组数）。
# 战雷里没有同名车的（wikiunits.NEAR：借最接近的一辆排改装树）不抄人家的数：near = true，只写得上的那几项。
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, HERE)
import modtrees as MT   # noqa: E402  武器对武器（pair_weapons）、U / O
import wikiunits as WU  # noqa: E402  NEAR

U, O = MT.U, MT.O
OUT = os.path.join(ROOT, 'src', 'ReplicatedStorage', 'WtStats.lua')
REPORT = []


def lua(v):
    if v is None:
        return 'nil'
    if isinstance(v, bool):
        return 'true' if v else 'false'
    if isinstance(v, (int, float)):
        if float(v) == int(v):
            return str(int(v))
        return ('%.4f' % v).rstrip('0').rstrip('.')
    if isinstance(v, str):
        return '"' + v.replace('\\', '\\\\').replace('"', '\\"') + '"'
    if isinstance(v, (list, tuple)):
        return '{ ' + ', '.join(lua(x) for x in v) + ' }'
    if isinstance(v, dict):
        return '{ ' + ', '.join('%s = %s' % (k if re.match(r'^[A-Za-z_]\w*$', k) else '[' + lua(k) + ']', lua(x)) for k, x in v.items() if x is not None) + ' }'
    raise TypeError(v)


def zoom_of(z):
    """'4.0x–12.0x' → [4, 12]；'5.0x' → [5]；'—' → None"""
    if not z or z in ('—', '-'):
        return None
    out = [float(x) for x in re.findall(r'([\d.]+)x', z)]
    return out or None


DEV = {'Thermal imager': 'th', 'Night vision device': 'nv', 'Image intensifier': 'nv'}


def gun_stats(g, kind):
    """战雷的一块武器 → 我们要的数"""
    s = {}
    if g.get('rounds') is not None:
        s['rounds'] = g['rounds']
    if g.get('ready') is not None:
        s['ready'] = g['ready']
    if g.get('belt') is not None:
        s['belt'] = g['belt']
    if g.get('rof') is not None:
        s['rof'] = g['rof']
    if g.get('reload'):
        s['reload'] = g['reload']          # [基础乘员, 王牌]（自动装弹机两个数一样）
    if g.get('elev'):
        s['elev'] = g['elev']              # 俯仰范围（度）
    if g.get('trav'):
        s['trav'] = g['trav']              # 水平转速（度 / 秒）：[满改, 原厂, 王牌满改, 王牌原厂]
    if g.get('travV'):
        s['travV'] = g['travV']            # 俯仰转速
    feat = g.get('feat') or []
    if 'Two-plane stabilizer' in feat:
        s['stab'] = 2
    elif 'Vertical stabilizer' in feat or 'Horizontal stabilizer' in feat:
        s['stab'] = 1
    elif 'Shoulder stop' in feat:
        s['stab'] = 0.5
    elif kind in ('cannon', 'auto'):
        s['stab'] = 0
    if 'Autoloader' in feat:
        s['auto'] = True
    m = re.match(r'^(\d+) x ', g.get('title') or '')
    if m:
        s['n'] = int(m.group(1))           # 几管 / 几联装
    s['title'] = re.sub(r'^\d+ x ', '', g.get('title') or '')
    return s


def mg_pairs(key):
    """机枪：并列的对并列（coax / pkt），车顶的对车顶（hmg / kpvt）；我们没有的那挺不写"""
    d, o = U[key], O[key]
    ours = [w['wid'] for w in o['weapons'] if w['kind'] == 'gun']
    coax = [w for w in ours if w in ('coax', 'pkt')]
    roof = [w for w in ours if w not in ('coax', 'pkt')]
    out = []
    for g in d.get('guns', []):
        if g['preset'] != 0 or MT.wt_kind(g) != 'mg':
            continue
        t = g['title']
        if '(coaxial)' in t:
            # 一辆车两挺并列（M1A2 SEP V2 的 12.7 + 7.62）：我们只有一挺——对口径小的那挺（7.62）
            if coax and not any(w == coax[0] for _, w in out):
                if t.startswith('12.7') and any('(coaxial)' in g2['title'] and not g2['title'].startswith('12.7') for g2 in d['guns'] if g2['preset'] == 0):
                    continue
                out.append((g, coax[0]))
        else:
            # 车顶上两挺（M1 的 12.7 + 7.62）：我们那一挺对口径大的
            if roof and not any(w == roof[0] for _, w in out):
                out.append((g, roof[0]))
    return out


def build(key):
    d, o = U[key], O[key]
    vid = o['play']
    near = key in WU.NEAR
    st, mb, eco, op = d.get('stats') or {}, d.get('mobility') or {}, d.get('eco') or {}, d.get('optics') or {}
    v = {'unit': d.get('unit'), 'key': key}
    if near:
        v['near'] = True
    if mb.get('fwd'):
        v['kmh'] = mb['fwd'][0]
    if mb.get('rev'):
        v['rev'] = mb['rev'][0]
    if st.get('hp'):
        v['hp'] = st['hp']                 # [满改, 原厂]
    if mb.get('t') is not None:
        v['t'] = mb['t']
    if mb.get('pw'):
        v['pw'] = mb['pw']
    if st.get('crew') is not None:
        v['crew'] = st['crew']
    if st.get('vis') is not None:
        v['vis'] = st['vis']
    if d.get('armor'):
        v['arm'] = d['armor']              # 基础装甲：车体 / 炮塔 [正面, 侧面, 后面]（毫米）
    for a, b in (('br', 'br'), ('repair', 'repair'), ('rpMul', 'rpMul'), ('crewSl', 'crewSl'), ('expertSl', 'expertSl')):
        if eco.get(a) is not None:
            v[b] = eco[a]
    if eco.get('slMul'):
        v['slMul'] = eco['slMul'][1]       # 银狮收益倍数：历史模式那一个
    zs = op.get('zoom') or []
    dv = op.get('device') or []
    zoom, dev = {}, {}
    for i, who in enumerate(('g', 'c', 'd')):
        if i < len(zs) and zoom_of(zs[i]):
            zoom[who] = zoom_of(zs[i])
        if i < len(dv) and DEV.get(dv[i]):
            dev[who] = DEV[dv[i]]
    if zoom:
        v['zoom'] = zoom
    if dev:
        v['dev'] = dev
    if op:
        v['lrf'] = bool(op.get('lrf'))
    sup = d.get('support') or []
    flags = {}
    for word, k in (('Smoke grenades', 'smoke'), ('ESS', 'ess'), ('Self-entrenching equipment', 'dozer'), ('LWS', 'lws'), ('Hydropneumatic suspension', 'hydro'),
                    ('Amphibious', 'amph'), ('Scouting', 'scout'), ('Dual control', 'dual'), ('Scout UAV', 'uav'), ('IRCM', 'ircm'), ('Hard-kill APS', 'aps'),
                    ('Soft-kill APS', 'saps'), ('Artillery support', 'arty'), ('Mine clearing', 'mine')):
        if any(x == word or x.startswith(word) for x in sup):
            flags[k] = True
    if flags:
        v['sup'] = flags
    unknown = [x for x in sup if not any(x == w or x.startswith(w) for w in ('Smoke grenades', 'ESS', 'Self-entrenching equipment', 'LWS', 'Hydropneumatic suspension',
               'Amphibious', 'Scouting', 'Dual control', 'Scout UAV', 'IRCM', 'Hard-kill APS', 'Soft-kill APS', 'Artillery support', 'Mine clearing'))]
    if unknown:
        REPORT.append('   %s：没认出的辅助系统 %s' % (key, unknown))
    # 武器
    w = {}
    pairs, lost, _extra = MT.pair_weapons(key)
    for g, wid, kind in pairs:
        w[wid] = gun_stats(g, kind)
    for g, wid in mg_pairs(key):
        w[wid] = gun_stats(g, 'mg')
    if w:
        v['w'] = w
    if lost:
        REPORT.append('   %s：战雷有、我们没有的武器 %s' % (key, [g['title'] for g in lost]))
    have = {x for x in w}
    miss = [x['wid'] for x in o['weapons'] if x['wid'] not in have]
    if miss:
        REPORT.append('   %s：我们有、没对上战雷的武器 %s' % (key, miss))
    return vid, v


def main():
    out = {}
    for key in sorted(O):
        if key in U:
            vid, v = build(key)
            if vid in out:
                REPORT.append('!! %s 和 %s 用同一个车型 %s' % (key, out[vid]['key'], vid))
            out[vid] = v
    print('\n'.join(REPORT))
    print('一共 %d 辆' % len(out))
    if len(sys.argv) > 1 and sys.argv[1] == 'report':
        return
    path = sys.argv[1] if len(sys.argv) > 1 else OUT
    L = ['--!optimize 2',
         '-- 生成的文件（tools/wt/wtstats.py），不要手改：每辆地面车照战雷官方维基那辆车资料卡的数（历史模式）。',
         '--   V[车型] = { unit 战雷的单位 id, key 科技树的键, near 借的最接近的一辆（它的数只当参考），',
         '--     kmh / rev 前进 / 倒车极速（公里 / 时）、hp 功率 { 满改, 原厂 }、t 重量（吨）、pw 功重比、crew 乘员数、vis 可见度（%）、',
         '--     arm 基础装甲 { hull = { 正面, 侧面, 后面 }, tur = … }（毫米）、br 战斗等级、repair 维修费 { 原厂, 满改 }、slMul / rpMul 收益倍数（%）、',
         '--     zoom 观瞄倍率 { g 炮长, c 车长, d 驾驶员 }、dev 夜视 { th 热像 / nv 夜视 }、lrf 激光测距、sup 辅助系统、',
         '--     w[武器] = { title 战雷里的名字, rounds 备弹, ready 待发弹, belt 弹链 / 弹匣容量, rof 射速（发 / 分）, reload 装填 { 基础乘员, 王牌 }（秒）,',
         '--       elev 俯仰范围, trav / travV 水平 / 俯仰转速 { 满改, 原厂, 王牌满改, 王牌原厂 }（度 / 秒）, stab 稳定器（2 双向 / 1 单向 / 0.5 肩托 / 0 没有）, auto 自动装弹机, n 几联装 } }',
         'local S = {}',
         'S.V = {']
    for vid in sorted(out):
        v = out[vid]
        w = v.pop('w', None)
        L.append('  %s = { %s,' % (vid, ', '.join('%s = %s' % (k, lua(x)) for k, x in v.items())))
        if w:
            L.append('    w = {')
            for wid, s in w.items():
                L.append('      %s = %s,' % (wid if re.match(r'^[A-Za-z_]\w*$', wid) else '[' + lua(wid) + ']', lua(s)))
            L.append('    } },')
        else:
            L[-1] = L[-1].rstrip(',') + ' },'
    L.append('}')
    L.append('return S')
    open(path, 'w', encoding='utf-8').write('\n'.join(L) + '\n')
    print('写好了', path)


if __name__ == '__main__':
    main()
