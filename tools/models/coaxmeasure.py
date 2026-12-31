# 并列机枪口照原模型量（用户 11-29「机枪开火位置不对」）：
#   导入的原模型改了炮塔转轴、炮耳轴（ImportedMeta 的 tur、gun），手写的并列机枪口（VehDefs 的 coax）却还是按原来零件拼的炮塔写的，
#   没跟着挪——机枪从车上一个不对的地方打出来。这里在原模型上量：从炮耳轴往旁边挪手写的那段（右 / 左多少、高低），
#   在炮塔、炮（防盾）那几块网格上从后往前打一排射线，最前面打到的那个面就是防盾正面上机枪伸出来的地方
#   用法（仓库根目录）：python3 -I tools/models/coaxmeasure.py [--write]   （--write：把 coax = { x, y, z } 写进 ImportedMeta.lua 各模型那一行）
#   坐标同 ImportedMeta（格，原点车底中心，X 右、Y 上、−Z 朝前）
import os, re, sys
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import glbio   # noqa: E402

META = 'src/ReplicatedStorage/ImportedMeta.lua'
# 模型键 → 手写的并列机枪口相对原来炮耳轴的偏移（右为正、上为正、前为负；VehDefs 的 coax − gun.pivot0，模拟器里导出的）
OFF = {
    'bmp1': (0.50, -0.04, -0.18), 'bmp2': (0.52, -0.21, 0.25), 'leclerc': (1.00, -0.06, -0.02), 'leo1': (-0.90, -0.09, -0.16),
    'leo2a6': (-1.00, 0.0, 0.02), 'leo2a7v': (-0.97, 0.0, 0.27), 'm1a1i': (1.20, 0.0, -0.10), 'm1a2dc': (1.20, 0.0, -0.10),
    'm2a3': (0.90, 0.0, -0.10), 'm551': (0.60, -0.17, 0.14), 'm60a3': (-1.00, -0.06, -0.15), 'marder': (-2.39, -0.16, -0.33),
    'mbt70': (1.00, -0.19, 0.88), 't3485': (0.70, -0.10, -0.37), 't64': (1.10, 0.0, -0.28), 't72b3': (1.00, 0.05, 0.11),
    't80u': (1.10, 0.0, -0.37), 't90m': (1.00, -0.38, -0.69), 'type10': (1.01, -0.09, 0.48), 'type59': (0.80, -0.06, -0.49),
    'type74': (-0.90, 0.0, 0.22), 'type87rcv': (0.67, 0.24, -0.61), 'zbl08g': (0.70, -0.09, 0.27), 'ztz99a2': (1.10, 0.0, -0.20),
}
GROUPS = ('Turret', 'TurretL', 'Gun', 'Mantlet')   # 跟着炮塔 / 炮转的外壳（车内饰 Int、遥控站 Rws 不算）
# 原模型的防盾上看不到并列机枪（Blender 里挨个放大看过：勒克莱尔那里是炮长瞄准镜的盒子，T-90M、T-34-85 的防盾光的）——
#   用户 11-29「有的坦克没有机枪就别弄了」：写 coax = false，VehDefs 把这几型的并列机枪那一栏去掉（T-90M 车顶的遥控站照旧有）
NOMG = ('leclerc', 't90m', 't3485')


def meta_line(src, key):
    m = re.search(r'^    %s = \{.*$' % re.escape(key), src, re.M)
    return m


def vec(line, field):
    m = re.search(r'\b%s = \{ (-?[\d.]+), (-?[\d.]+), (-?[\d.]+) \}' % field, line)
    return np.array([float(m.group(i)) for i in (1, 2, 3)]) if m else None


def tris_of(key):
    J, BIN = glbio.read_glb(os.path.join('models', 'veh', key + '.glb'))
    out = []
    for m in glbio.meshes(J, BIN):
        nm = glbio.part_name(m.node)
        grp = re.sub(r'_\d+$', '', nm)
        if grp in GROUPS:
            out.append(m.P[m.idx])
    return np.concatenate(out) if out else np.zeros((0, 3, 3))


def ray_hits(T, o, d):
    """一条射线打一堆三角形（Möller–Trumbore）：返回 t（> 0）"""
    e1, e2 = T[:, 1] - T[:, 0], T[:, 2] - T[:, 0]
    p = np.cross(d, e2)
    det = (e1 * p).sum(1)
    ok = np.abs(det) > 1e-9
    inv = np.where(ok, 1.0 / np.where(ok, det, 1), 0)
    s = o - T[:, 0]
    u = (s * p).sum(1) * inv
    q = np.cross(s, e1)
    v = (q * d).sum(1) * inv
    t = (e2 * q).sum(1) * inv
    hit = ok & (u >= 0) & (v >= 0) & (u + v <= 1) & (t > 0)
    return t[hit]


def measure(key, src):
    ml = meta_line(src, key)
    if not ml:
        return None, '元数据里没有这个模型'
    G = vec(ml.group(0), 'gun')
    if G is None:
        return None, '没有炮耳轴'
    T = tris_of(key)
    if len(T) == 0:
        return None, '没找到炮塔 / 炮的网格'
    dx, dy, dz = OFF[key]
    back = 3.0
    zs = []
    for ox in (-0.12, 0, 0.12):
        for oy in (-0.12, 0, 0.12):
            o = G + np.array([dx + ox, dy + oy, back])
            t = ray_hits(T, o, np.array([0.0, 0.0, -1.0]))
            z = o[2] - t
            z = z[(z > G[2] - 6.0) & (z < G[2] + back)]   # 炮耳轴前 6 格以内（防盾），别打到炮管远处、车体前面
            if len(z):
                zs.append(z.min())
    if not zs:
        p = G + np.array([dx, dy, dz - 1.0])
        return p, '没打到防盾：按手写的往前一格'
    zf = float(np.median(zs))
    return np.array([G[0] + dx, G[1] + dy, zf]), '%d / 9 条射线打到防盾正面（离炮耳轴 %.2f 格）' % (len(zs), G[2] - zf)


def main():
    write = '--write' in sys.argv
    src = open(META, encoding='utf-8').read()
    res = {}
    for key in sorted(OFF):
        p, why = measure(key, src)
        res[key] = p
        print('%-10s %s  %s' % (key, ('{ %.3f, %.3f, %.3f }' % tuple(p)) if p is not None else '-', why))
    if write:
        for key, p in res.items():
            if p is None:
                continue
            ml = meta_line(src, key)
            line = ml.group(0)
            new = re.sub(r' coax = (\{ [^}]* \}|false),', '', line)
            val = 'false' if key in NOMG else '{ %.3f, %.3f, %.3f }' % tuple(p)
            new = new.replace(', gun = {', ', coax = %s, gun = {' % val, 1)
            if new == line or 'coax = ' not in new:
                print('写不进去：', key)
                continue
            src = src[:ml.start()] + new + src[ml.end():]
        open(META, 'w', encoding='utf-8').write(src)
        print('写好', META)


if __name__ == '__main__':
    main()
