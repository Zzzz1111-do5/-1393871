# 弹药栏的写实弹种图（用户 11-27「我需要你完全按照战雷的风格去做设计 而不是这种卡通风格……更拟真」）：Blender 无界面渲染
#   /opt/blender/blender -b --factory-startup -P tools/models/ammopics_blender.py -- <输出目录> [only=m829a3,of26] [samples=64] [ss=8] [ss1=3] [threads=2]
#   每一发都按真弹的结构程序化建模（不用网上的模型）：回转体（弹体、弹托、药筒、引信……按毫米写的外形轮廓车出来）+ 非回转件
#     （尾翼、弹托瓣的缝、折叠翼、弹链），涂装照实物（北约：穿甲类黑、含高爆黄字；苏 / 俄：灰弹体黑模板字、125 毫米棕色可燃筒……）。
#   摆法（同一套，整排像一张弹药识别图）：横放、弹头朝右，正交相机略俯 6°、偏 10°（弹头略朝镜头：圆盘、尾翼不再只是一条侧线）；
#     同一口径的弹一个毫米 → 像素比例（真的长短粗细）：
#     比例 = 86 像素 ÷ 这一口径最长的「可见段」（带药筒的：露出药筒的弹丸 + 0.15 倍药筒长；125 毫米分装弹：整发，从 x = 1 画起），
#     弹尖压在图的 x = 90（1 倍像素），药筒往左伸出图外（弹药栏给左边 16 像素「先压暗、后透明」，WtTank.lua）；
#     机枪弹链、机炮弹、导弹按框塞满、弹尖也压在 x = 90（整排右边一条线；太长的导弹、火箭只画前段，同药筒那样往左伸出去）；
#     工具格（烟幕弹、扳手、望远镜……）六件一个机位：偏航 30°、俯 20°，都不斜放，高不超过 24 像素（比弹种图小一号，主次分明）。
#     右边对齐按画面上最靠右的那一点（平头的 M1028：圆盘远侧那一圈），不按弹轴上的弹尖——偏了 10° 以后平头会多出 r·sin10°
#   光（11-27 美术审查两轮）：大柔光箱左上主光、右前补光、后上方轮廓光（主光的六成：强了金属上全是火花点、黑件上沿一道亮线）；
#     环境是带两条大横向柔光条的影棚（金属上一条长长的横向高光），下后方那条很弱（0.12）、反光再垫一层很淡的底（0.03）；
#     不要下后方的轮廓光（第二轮复审：它和下光条在每发弹的下沿掠射出一道亮边，缩小后读成一圈描边——规范禁止描边）；
#     金属件（Light Linking 只照金属）另有一盏前下方的补光（主光的 15%）：黄铜、钢药筒的下半截不再是一片黑（「黑金」），
#     又因为在镜头这一侧，亮的是下半截的正面、不是轮廓边；
#     没有地面、没有投影；AgX Base Contrast；64 采样 + OIDN 降噪 + 限亮点（clamp）；透明背景；工具格曝光 +0.15（弹种图 −0.3：工具大多是暗色的东西）。
#     输出 <输出目录>/<名字>.png（显示尺寸的 ss 倍）+ meta.json（每张多大、要不要左边渐隐）；
#     有模板字的另出一张不带字的 <名字>_nt.png（ss1 倍，默认 3）：1 倍那套图用它（1 倍下字只有 2.5 像素高，缩成 1 像素的竖点）
#   材质：金属的粗糙度不加细噪声（只有顺着弹轴的低频拉伸痕），非金属的颜色这里先降饱和一成（打包时不再统一降：黄铜不会被洗成土黄）
#   尺寸、外形依据：厂家资料（诺格 M829A3 / M830A1、GD-OTS M1028 / M456A2）、FAS 剖面图、乌克兰弹药识别手册、NGIC 苏式弹药图、实物照片；
#     没找到实物的（DM12、BR-412D、3BM60、中国 125 毫米弹的颜色……）按同族、按涂装通则推（注释里写了）
import bpy, bmesh, json, math, os, sys
from mathutils import Matrix, Vector

argv = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
pos = [a for a in argv if '=' not in a]
opt = dict(a.split('=', 1) for a in argv if '=' in a)
OUT = pos[0] if pos else '/tmp/ammopics'
ONLY = set(opt['only'].split(',')) if opt.get('only') else None
SAMPLES = int(opt.get('samples', 64))
SS = int(opt.get('ss', 8))
SS1 = int(opt.get('ss1', 3))   # 不带字的那张（给 1 倍那套）渲几倍
THREADS = int(opt.get('threads', 2))
EV = {'ammo': float(opt.get('ev', -0.3)), 'tool': float(opt.get('evtool', 0.15))}   # 曝光：弹种图一套、工具格一套（工具大多是暗色的东西）
MM = 0.001
os.makedirs(OUT, exist_ok=True)
# 机位：弹种图略俯 6°、偏 10°（弹头朝镜头）；工具格俯 20°、偏 30°（render() 按种类设 CAM，stencil 按它把字转向镜头）
CAM_AMMO = dict(elev=math.radians(float(opt.get('elev', 6))), yaw=math.radians(float(opt.get('yaw', 10))))
CAM_TOOL = dict(elev=math.radians(20.0), yaw=math.radians(30.0))
CAM = dict(CAM_AMMO)
CUR = {'k': None}   # 这一张的比例（1 倍像素 / 毫米，口径定了的才有）：模板字按它保证 2 倍图上字高 ≥ 5 像素

# 图的大小（1 倍像素，同 WtTank.lua）：弹种 / 机枪格 96 × 60 里 x 0～92、y 10～50 一块；工具格 60 × 60 里 56 × 40
IMG = {'ammo': (92, 40), 'tool': (56, 40)}
NOSE_PX, LEFT_PX = 90, 4   # 弹尖压在 x = 90，可见段从 x = 4 起（125 毫米分装弹不切药筒：从 x = 1 起）
LEFT_PX_FULL = 1
TOOL_H = 24                # 工具格的图最高 24 像素（1 倍）


def lin(c):
    """sRGB 0～255 → Blender 线性"""
    out = []
    for v in c[:3]:
        v = v / 255.0
        out.append(v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4)
    return (out[0], out[1], out[2], 1.0)


DESAT = 0.10   # 非金属（漆、可燃药筒、塑料）降饱和一成；金属不降（原来打包时整张图一起降，黄铜被洗成土黄偏橄榄）


def desat(c, k=DESAT):
    l = 0.299 * c[0] + 0.587 * c[1] + 0.114 * c[2]
    return tuple(v + (l - v) * k for v in c[:3])


################################################################ 场景
MATS = {}
FONT = None
CREATED = []


def reset(kind='ammo'):
    global FONT
    bpy.ops.wm.read_factory_settings(use_empty=True)
    MATS.clear()   # 换了场景，原来的材质、字体都没了
    FONT = None
    CREATED.clear()
    s = bpy.context.scene
    s.render.engine = 'CYCLES'
    s.cycles.device = 'CPU'
    s.cycles.samples = SAMPLES
    s.cycles.use_adaptive_sampling = True
    s.cycles.adaptive_threshold = 0.02
    # 64 采样 + OIDN 降噪（11-27 美术审查：原来 28 采样不降噪，黄铜、铝像砂纸，铜弹头上有火花点）
    s.cycles.use_denoising = opt.get('denoise', '1') != '0'
    try:
        s.cycles.denoiser = 'OPENIMAGEDENOISE'
        s.cycles.denoising_input_passes = 'RGB_ALBEDO_NORMAL'
        s.cycles.denoising_prefilter = 'ACCURATE'
    except Exception:
        pass
    s.cycles.sample_clamp_direct = 12.0     # 限亮点：灯在金属上打出的单个超亮采样不再成火花点
    s.cycles.sample_clamp_indirect = 3.0
    s.cycles.max_bounces = 6
    s.cycles.glossy_bounces = 4
    s.cycles.transparent_max_bounces = 4
    s.cycles.blur_glossy = 1.0
    s.cycles.caustics_reflective = False
    s.cycles.caustics_refractive = False
    s.render.threads_mode = 'FIXED'
    s.render.threads = THREADS
    s.render.film_transparent = True
    s.render.image_settings.file_format = 'PNG'
    s.render.image_settings.color_mode = 'RGBA'
    s.render.image_settings.color_depth = '8'
    vt = [v.identifier for v in s.view_settings.bl_rna.properties['view_transform'].enum_items]
    s.view_settings.view_transform = 'AgX' if 'AgX' in vt else 'Filmic'
    try:   # 原来 Medium High Contrast：浅色药筒亮成一团白雾
        s.view_settings.look = opt.get('look', 'AgX - Base Contrast') if 'AgX' in vt else 'None'
    except Exception:
        pass
    # 曝光：弹种图整体压暗一点（浅色药筒、浅灰弹体不发白，所有弹种图同一个曝光）；工具格亮一档（第二轮复审：望远镜、测距仪、
    #   话筒都是暗底上的一团暗色，中位亮度 71～86，弹种图多在 100～150）
    s.view_settings.exposure = EV.get(kind, EV['ammo'])
    # 环境：暗影棚 + 两条顺着弹轴（X）的大横向柔光条——头顶略靠前一条（金属上半截一条长长的横向高光）、
    #   下后方一条很弱的（0.55 → 0.12：第二轮复审——它在每发弹的下沿掠射出一道亮边，缩小后读成描边）；
    #   反光另垫一层很淡的底（只给 Glossy 光线 0.03：金属不至于只剩一亮一黑；再高下沿又亮起来）；
    #   画面上看不见（透明背景）。坐标跟着相机偏航转（同一套光对着镜头）
    w = bpy.data.worlds.new('W')
    s.world = w
    w.use_nodes = True
    nt = w.node_tree
    bg = nt.nodes['Background']
    tc = nt.nodes.new('ShaderNodeTexCoord')
    mp = nt.nodes.new('ShaderNodeMapping')
    mp.inputs['Rotation'].default_value = (0, 0, -CAM['yaw'])
    nt.links.new(tc.outputs['Generated'], mp.inputs['Vector'])
    sep = nt.nodes.new('ShaderNodeSeparateXYZ')
    nt.links.new(mp.outputs['Vector'], sep.inputs[0])

    def node_math(op, a, b=None, clamp=False):
        n = nt.nodes.new('ShaderNodeMath')
        n.operation = op
        n.use_clamp = clamp
        for i, v in enumerate((a, b)):
            if v is None:
                continue
            if isinstance(v, (int, float)):
                n.inputs[i].default_value = v
            else:
                nt.links.new(v, n.inputs[i])
        return n.outputs[0]

    def band(comp, c, half, soft):
        """comp 在 c ± half 里为 1，往外 soft 内平滑落到 0"""
        d = node_math('ABSOLUTE', node_math('SUBTRACT', comp, c))
        mr = nt.nodes.new('ShaderNodeMapRange')
        mr.interpolation_type = 'SMOOTHSTEP'
        mr.inputs['From Min'].default_value = half + soft
        mr.inputs['From Max'].default_value = half
        mr.inputs['To Min'].default_value = 0.0
        mr.inputs['To Max'].default_value = 1.0
        nt.links.new(d, mr.inputs['Value'])
        return mr.outputs['Result']

    def above(comp, lo, soft):
        mr = nt.nodes.new('ShaderNodeMapRange')
        mr.interpolation_type = 'SMOOTHSTEP'
        mr.inputs['From Min'].default_value = lo
        mr.inputs['From Max'].default_value = lo + soft
        nt.links.new(comp, mr.inputs['Value'])
        return mr.outputs['Result']
    X, Y, Z = sep.outputs['X'], sep.outputs['Y'], sep.outputs['Z']
    negZ = node_math('MULTIPLY', Z, -1.0)
    stripA = node_math('MULTIPLY', band(Y, -0.12, 0.16, 0.12), above(Z, 0.35, 0.2))      # 头顶略靠前
    stripB = node_math('MULTIPLY', band(Y, 0.38, 0.12, 0.12), above(negZ, 0.25, 0.2))    # 下后方
    amb = node_math('ADD', node_math('MULTIPLY', Z, 0.02), 0.03, clamp=True)             # 很暗的底（上亮一点）
    strips = node_math('ADD', node_math('MULTIPLY', stripA, float(opt.get('stripA', 1.6))),
                       node_math('MULTIPLY', stripB, float(opt.get('stripB', 0.12))))
    # 柔光条主要给反光用（金属上的长高光）：漫反射只拿一成多——不然哑光的药筒、漆面被头顶那一大条照得发白
    lp = nt.nodes.new('ShaderNodeLightPath')
    gk = node_math('ADD', node_math('MULTIPLY', lp.outputs['Is Glossy Ray'], 1.0 - float(opt.get('stripDiff', 0.12))), float(opt.get('stripDiff', 0.12)))
    v = node_math('ADD', node_math('MULTIPLY', strips, gk), amb)
    v = node_math('ADD', v, node_math('MULTIPLY', lp.outputs['Is Glossy Ray'], float(opt.get('gamb', 0.03))))   # 反光的淡底
    nt.links.new(v, bg.inputs['Color'])
    bg.inputs['Strength'].default_value = float(opt.get('world', 1.0))
    return s


################################################################ 材质
def mat(name, col, metal=0.0, rough=0.5, noise=0.04, fiber=False, bump=0.0, spec_tint=None):
    """Principled：col 是 sRGB（非金属在这里降饱和一成）；
       金属：粗糙度不加细噪声（细噪声在小图上就是一层砂纸），只有顺着弹轴拉长的低频起伏（拉伸痕，Mapping (2, 40, 40)、±0.03）；
       非金属：noise 颜色 / 粗糙度的细微起伏（不要纯平的塑料感）；
       fiber 可燃药筒（毡质）：顺着弹轴的纤维纹（Mapping (12, 200, 200)，按 0.12～0.17 像素 / 毫米的渲染精度看得见）+ 大块的污痕"""
    key = (name, tuple(col), metal, rough, noise, fiber, bump, spec_tint)
    if key in MATS:
        return MATS[key]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    p = nt.nodes['Principled BSDF']
    base = lin(col if metal >= 0.5 else desat(col))
    p.inputs['Metallic'].default_value = metal
    p.inputs['Roughness'].default_value = rough
    if spec_tint is not None:
        try:
            p.inputs['Specular Tint'].default_value = tuple(spec_tint) + (1.0,)
        except Exception:
            pass
    tc = nt.nodes.new('ShaderNodeTexCoord')

    def noise_tex(scale, detail=4.0):
        mp = nt.nodes.new('ShaderNodeMapping')
        nt.links.new(tc.outputs['Object'], mp.inputs['Vector'])
        mp.inputs['Scale'].default_value = scale
        nz = nt.nodes.new('ShaderNodeTexNoise')
        nz.inputs['Scale'].default_value = 1.0
        nz.inputs['Detail'].default_value = detail
        nt.links.new(mp.outputs['Vector'], nz.inputs['Vector'])
        return nz.outputs['Fac']

    def color_var(fac, k):
        mix = nt.nodes.new('ShaderNodeMix')
        mix.data_type = 'RGBA'
        mix.inputs[6].default_value = tuple(max(0, c * (1 - k * 2)) for c in base[:3]) + (1,)
        mix.inputs[7].default_value = tuple(min(1, c * (1 + k * 2)) for c in base[:3]) + (1,)
        nt.links.new(fac, mix.inputs['Factor'])
        return mix.outputs[2]

    def rough_var(fac, d):
        rr = nt.nodes.new('ShaderNodeMapRange')
        rr.inputs['To Min'].default_value = max(0.02, rough - d)
        rr.inputs['To Max'].default_value = min(1.0, rough + d)
        nt.links.new(fac, rr.inputs['Value'])
        nt.links.new(rr.outputs['Result'], p.inputs['Roughness'])

    if metal >= 0.5:
        if noise > 0:   # 拉伸痕：顺着弹轴拉长的低频起伏（颜色只动 2%）
            f = noise_tex((2, 40, 40), 2.0)
            nt.links.new(color_var(f, 0.02), p.inputs['Base Color'])
            rough_var(f, 0.03)
        else:
            p.inputs['Base Color'].default_value = base
    elif fiber:
        f = noise_tex((12, 200, 200), 6.0)    # 纤维：顺着弹轴拉长（沿轴约 80 毫米、横向约 5 毫米一道）
        stain = noise_tex((5, 14, 14), 3.0)   # 污痕：大块的深浅
        mx = nt.nodes.new('ShaderNodeMath')
        mx.operation = 'MULTIPLY_ADD'
        nt.links.new(f, mx.inputs[0])
        mx.inputs[1].default_value = 0.45
        nt.links.new(stain, mx.inputs[2])
        cm = nt.nodes.new('ShaderNodeMath')   # 两张合起来约 0～1.45：缩回 0～1
        cm.operation = 'MULTIPLY'
        cm.use_clamp = True
        nt.links.new(mx.outputs[0], cm.inputs[0])
        cm.inputs[1].default_value = 0.69
        nt.links.new(color_var(cm.outputs[0], max(noise, 0.06)), p.inputs['Base Color'])
        rough_var(f, 0.04)
        bp = nt.nodes.new('ShaderNodeBump')
        bp.inputs['Strength'].default_value = bump if bump > 0 else 0.2
        bp.inputs['Distance'].default_value = 0.0015
        nt.links.new(f, bp.inputs['Height'])
        nt.links.new(bp.outputs['Normal'], p.inputs['Normal'])
    elif noise > 0:
        f = noise_tex((260, 260, 260), 6.0)
        nt.links.new(color_var(f, noise), p.inputs['Base Color'])
        rough_var(f, 0.06)
        if bump > 0:
            bp = nt.nodes.new('ShaderNodeBump')
            bp.inputs['Strength'].default_value = bump
            bp.inputs['Distance'].default_value = 0.0004
            nt.links.new(f, bp.inputs['Height'])
            nt.links.new(bp.outputs['Normal'], p.inputs['Normal'])
    else:
        p.inputs['Base Color'].default_value = base
    MATS[key] = m
    return m


class M:
    """常用材质（颜色照实物照片取，sRGB）"""


def oc(key, dflt):
    """命令行改颜色（试渲用）：key=r,g,b"""
    return tuple(int(v) for v in opt[key].split(',')) if key in opt else dflt


def of(key, dflt):
    return float(opt[key]) if key in opt else dflt


def init_mats():
    # 颜色、粗糙度：11-27 美术审查两轮给的值（每条后面注了原来的）
    M.black_paint = mat('BlackPaint', (24, 24, 24), rough=of('blackr', 0.6))    # 原 0.42：上下沿的掠射反光太集中（读成描边）
    M.black_sabot = mat('BlackSabot', (26, 26, 26), rough=of('sabotr', 0.55))   # 黑色复合 / 铝弹托（#1A1A1A，不要纯黑；原 0.35）
    M.us_comb = mat('UsComb', (118, 122, 106), rough=0.9, fiber=True, bump=0.2)   # 美 120 可燃药筒：哑光、毡质、中等明度（原 150,158,142 亮成白雾）
    M.tan_comb = mat('TanComb', (150, 132, 96), rough=0.9, fiber=True, bump=0.25)  # 152 毫米可燃药筒：土黄（原来太平：加纤维纹）
    M.seal = mat('Seal', oc('seal', (148, 144, 126)), rough=0.7, noise=0.02)   # 药筒口密封环：灰象牙（原 226,226,214 → 186,180,160 还是整发最亮的一块，
    #   四个 120 格左边排成一列浅色竖条，正好在键位框下面）
    M.rubber = mat('Rubber', (16, 16, 16), rough=0.75)
    M.stub = mat('Stub', (116, 104, 74), metal=1.0, rough=0.55)          # 钢底座：暗青铜 / 橄榄灰的磷化钢
    M.du = mat('DU', (66, 68, 70), metal=0.85, rough=0.45)               # 贫铀杆：深灰近黑
    M.wha = mat('WHA', (150, 152, 156), metal=1.0, rough=0.35)           # 钨合金杆：钢灰
    M.steel = mat('Steel', (196, 198, 202), metal=1.0, rough=0.26)      # 钢尖、亮钢件
    M.steel_dk = mat('SteelDk', (120, 122, 126), metal=1.0, rough=0.38)  # 探针、开关
    # 125 破甲弹的尾管、尾翼：缎面暗钢，金属感压到三成半（原来共用亮钢 → 镜面线轴；第一轮 0.8 / 0.5 还是 168 / 8 的黑亮线轴）
    M.tail = mat('Tail', oc('tailc', (78, 82, 76)), metal=of('tailm', 0.35), rough=of('tailr', 0.62))
    M.alu = mat('Alu', (208, 208, 212), metal=1.0, rough=0.3)
    # PGU-14 铝药筒：平整的哑光银灰（第一轮 176,178,180 / 0.42 还是 214 / 54 / 228 的镀铬亮暗条）；也是 125 裸弹丸的铝弹托
    M.alu_matte = mat('AluMatte', oc('aluc', (160, 162, 164)), metal=1.0, rough=of('alur', 0.55), noise=0)
    M.gold = mat('Gold', (214, 172, 80), metal=1.0, rough=0.25)
    M.copper = mat('Copper', (190, 116, 76), metal=1.0, rough=0.3)       # 铜弹带
    M.gilding = mat('Gilding', (186, 112, 74), metal=1.0, rough=0.30)    # 枪弹的铜被甲（原 204,132,90 / 0.26）
    M.brass = mat('Brass', oc('brassc', (206, 168, 96)), metal=1.0, rough=of('brassr', 0.32))   # 黄铜（原 0.24：顶上白、下半截黑的「黑金」）
    M.link = mat('Link', (58, 60, 56), metal=0.7, rough=0.55)            # 弹链链节：磷化钢
    M.od = mat('OD', (88, 92, 58), rough=0.55)                           # 美军橄榄绿漆
    M.yellow = mat('Yellow', (232, 190, 40), rough=0.5, noise=0.01)
    M.yellow_body = mat('YellowBody', (196, 160, 48), rough=0.45)        # 黄色弹体（机炮榴弹）
    M.white = mat('White', (226, 226, 218), rough=0.55, noise=0.01)
    M.lt_green = mat('LtGreen', (118, 150, 100), rough=0.5, noise=0.01)  # 发烟弹的浅绿环（原 140,190,110：工具组里最艳）
    M.ru_grey = mat('RuGrey', (150, 160, 160), rough=0.5)                # 苏 / 俄弹丸：浅灰
    M.ru_grey2 = mat('RuGrey2', (124, 132, 130), rough=0.38)             # 3OF32（BMP-3）：灰漆带一点光泽（原来同浅灰，像瓷器）
    M.ru_gg = mat('RuGG', (88, 102, 90), rough=0.5)                      # 灰绿
    M.ru_dkgrey = mat('RuDkGrey', (92, 100, 100), rough=0.5)
    M.ru_brown = mat('RuBrown', (112, 74, 46), rough=0.9, fiber=True, bump=0.25)   # 125 可燃筒：棕（原 152,78,34 像橙色塑料管）
    M.ru_tan = mat('RuTan', (146, 116, 80), rough=0.9, fiber=True, bump=0.25)      # 老一点的可燃筒：浅褐（原 176,120,72）
    M.ru_sabot = mat('RuSabot', (192, 196, 196), rough=0.42)             # 浅灰漆的铝弹托（只有装填形态那几张还用）
    M.ru_sabot2 = mat('RuSabot2', (162, 168, 170), rough=0.5)            # 3BM60 的浅灰漆多瓣弹托（压一档：不当整张最亮的一块）
    M.ru_rod = mat('RuRod', (128, 138, 142), rough=0.45)                 # 灰漆钢套杆
    M.ru_slate = mat('RuSlate', (116, 128, 136), rough=0.45)             # 3BM42 / 3BM60 杆、尾翼：石板蓝灰漆（2022 军队展 BM44、美军手册照片）
    M.cream = mat('Cream', (176, 160, 126), rough=0.6)                   # 3BM42 弹托后段的乳白塑料锥（美军手册照片）
    M.obt_blk = mat('ObtBlk', (20, 20, 20), rough=0.62)                  # 弹托上的黑色闭气带
    M.anod = mat('Anod', (116, 124, 106), metal=1.0, rough=0.55)         # 阳极氧化尾管：缎面（原 168,178,156 / 0.35 是镜面）
    M.redbrown = mat('RedBrown', (110, 62, 40), rough=0.6)               # 尾翼、后环（原 150,70,40）
    M.obtur = mat('Obtur', (122, 74, 46), rough=0.65)                    # 塑料闭气环：哑光（原 176,88,42 / 0.42 像一枚铜币）
    M.ru_case = mat('RuCase', (112, 118, 96), metal=0.6, rough=0.42)     # 苏式钢药筒：灰绿漆
    M.us_case = mat('UsCase', (102, 102, 90), metal=0.85, rough=of('uscaser', 0.42))   # 美 105 钢药筒：磷化灰橄榄（0.5 像哑光塑料、0.35 上沿一道亮线；原色偏黄像黄铜）
    M.missile = mat('Missile', (112, 108, 72), rough=0.5)                # 导弹：橄榄 / 卡其
    M.missile_nose = mat('MissileNose', (84, 82, 52), rough=0.45)
    M.mgreen = mat('MGreen', (74, 92, 62), rough=0.4)                    # 苏式导弹的绿（原 0.5：通体平涂像塑料模型）
    M.band_black = mat('BandBlack', (22, 22, 22), rough=0.5, noise=0.01)
    M.band_purple = mat('BandPurple', (92, 72, 108), rough=0.6, noise=0.06)   # 色环降饱和 + 起伏（原 112,64,140 像糖纸）
    M.band_green = mat('BandGreen', (66, 98, 70), rough=0.6, noise=0.06)      # 原 44,124,64
    M.band_red = mat('BandRed', (132, 54, 44), rough=0.6, noise=0.06)         # 原 176,42,36
    M.band_white = mat('BandWhite', (206, 204, 192), rough=0.65, noise=0.06)  # 可燃筒上的白环
    M.red_tip = mat('RedTip', (190, 46, 34), rough=0.45, noise=0.01)
    M.orange_tip = mat('OrangeTip', (214, 96, 36), rough=0.45, noise=0.01)   # M62 曳光弹（7.62）的橙尖
    M.violet_tip = mat('VioletTip', (112, 60, 132), rough=0.45, noise=0.01)  # БЗТ-44 穿甲燃烧曳光弹（14.5）的紫尖
    M.glass = mat('Glass', (20, 30, 34), rough=0.04, noise=0)
    M.coated = mat('Coated', (26, 22, 40), rough=0.05, noise=0, spec_tint=(0.75, 0.55, 1.0))   # 镀膜物镜：带一点紫的反光
    M.red_paint = mat('RedPaint', (150, 40, 34), rough=0.5)              # 灭火器（原 176,30,26 / 0.35 正红）
    M.chrome = mat('Chrome', (222, 224, 228), metal=1.0, rough=0.2)
    M.forged = mat('Forged', (140, 142, 146), metal=1.0, rough=0.45)     # 扳手：哑光锻钢（原来亮镀铬）
    M.grip_od = mat('GripOD', (74, 82, 56), rough=0.7)                   # 扳手柄上的橄榄绿浸塑
    M.plastic_blk = mat('PlasticBlk', (30, 30, 30), rough=0.45)
    M.handset = mat('Handset', oc('handc', (46, 46, 46)), rough=0.45)   # 电台话筒的黑塑料：比 PlasticBlk 亮一档（暗底上一团黑认不出；9M119 的黑翼不跟着变）
    M.rubber_od = mat('RubberOD', (62, 68, 50), rough=0.72)              # 望远镜、测距仪的橄榄色橡胶
    M.cn_olive = mat('CnOlive', (96, 104, 74), rough=0.5)                # 中国弹丸：橄榄灰（没查到实物彩照，△）
    M.label = mat('Label', (210, 208, 196), rough=0.6, noise=0.02)
    M.de_green = mat('DeGreen', (74, 80, 54), rough=0.55)                # 德军高爆弹的橄榄绿（RAL 6007 一带）
    M.brass_st = mat('BrassSt', (172, 142, 92), metal=1.0, rough=0.42)   # 钢药筒镀铜：比黄铜暗、哑
    M.jp_yellow = mat('JpYellow', (190, 156, 60), rough=0.6, noise=0.05)   # 日军弹体的黄环


################################################################ 几何
def link(ob):
    bpy.context.scene.collection.objects.link(ob)
    CREATED.append(ob)
    return ob


def rot_x(v, a):
    x, y, z = v
    c, s = math.cos(a), math.sin(a)
    return (x, y * c - z * s, y * s + z * c)


def finish(bm, name, m, sharp=32, smooth=True):
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-7)
    if bm.faces and all(e.is_manifold for e in bm.edges):   # 封闭的：法线一律朝外（布尔要用）
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    if smooth:
        for p in me.polygons:
            p.use_smooth = True
        try:
            me.set_sharp_from_angle(angle=math.radians(sharp))
        except Exception:
            pass
    ob = bpy.data.objects.new(name, me)
    me.materials.append(m)
    return link(ob)


def mark():
    return len(CREATED)


def xform(i0, mx):
    """从第 i0 个起新建的物体都乘上 mx（摆位置、整组转）"""
    for ob in CREATED[i0:]:
        ob.matrix_world = mx @ ob.matrix_world


def T(x=0.0, y=0.0, z=0.0):
    return Matrix.Translation((x * MM, y * MM, z * MM))


def R(deg, axis):
    return Matrix.Rotation(math.radians(deg), 4, axis)


def lathe(prof, m, seg=96, a0=None, a1=None, name='L', sharp=32, dr=0.0):
    """回转体：prof = [(x 毫米, 半径 毫米), …] 从后往前（弹头在 +X）；a0 / a1（度，0 = 朝镜头那面、往上为正）只车一段弧（弹托缝、色条）"""
    bm = bmesh.new()
    part = a0 is not None
    if part:
        n = max(2, int(seg * (a1 - a0) / 360) + 1)
        angs = [math.radians(a0 + (a1 - a0) * i / (n - 1)) for i in range(n)]
    else:
        n = seg
        angs = [2 * math.pi * i / seg for i in range(seg)]
    pts = []
    for x, r in prof:
        if pts and abs(pts[-1][0] - x) < 1e-9 and abs(pts[-1][1] - r) < 1e-9:
            continue
        pts.append((x, r))
    rings = []
    for x, r in pts:
        r = r + dr
        if r <= 1e-6 and not part:
            rings.append([bm.verts.new((x * MM, 0, 0))])
        else:   # 角度 0 朝镜头（−Y），往上（+Z）为正
            rr = max(r, 1e-4) * MM
            rings.append([bm.verts.new((x * MM, -rr * math.cos(a), rr * math.sin(a))) for a in angs])
    for A, B in zip(rings, rings[1:]):
        if len(A) == 1 and len(B) == 1:
            continue
        if len(A) == 1:
            for i in range(n):
                bm.faces.new((A[0], B[i], B[(i + 1) % n]))
        elif len(B) == 1:
            for i in range(n):
                bm.faces.new((A[(i + 1) % n], A[i], B[0]))
        else:
            for i in (range(n - 1) if part else range(n)):
                j = (i + 1) % n
                try:
                    bm.faces.new((A[j], A[i], B[i], B[j]))
                except ValueError:
                    pass
    if not part:   # 两头封口
        for ring in (rings[0], rings[-1]):
            if len(ring) > 2:
                try:
                    bm.faces.new(ring)
                except ValueError:
                    pass
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return finish(bm, name, m, sharp=sharp)


def band(x0, x1, r, m, lift=0.3):
    """色环 / 色带：贴在弹体外面一点点的一圈"""
    return lathe([(x0, r + lift), (x1, r + lift)], m, name='band')


def plate(poly, t, m, ang=0.0, name='P'):
    """平板（尾翼、弹链的板）：poly 是 (x, r) 毫米的轮廓（翼平面里：x 沿弹轴、r 径向），厚 t 毫米，绕弹轴转 ang 度（0 = 竖着朝上）"""
    bm = bmesh.new()
    a = math.radians(ang)
    f, b = [], []
    for x, r in poly:
        f.append(bm.verts.new(rot_x((x * MM, -t / 2 * MM, r * MM), a)))
        b.append(bm.verts.new(rot_x((x * MM, t / 2 * MM, r * MM), a)))
    n = len(poly)
    bm.faces.new(f)
    bm.faces.new(list(reversed(b)))
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new((f[i], f[j], b[j], b[i]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return finish(bm, name, m, sharp=30)


def fins(n, poly, t, m, rot0=45.0, name='F'):
    return [plate(poly, t, m, rot0 + 360.0 * i / n, name) for i in range(n)]


def sleeve(x0, x1, r_in, r_out, a0, a1, m, name='S', seg=96):
    """一段弧形的壳（折叠翼、带缺口的环）：x0～x1、半径 r_in～r_out、角度 a0～a1（度，0 朝镜头）"""
    bm = bmesh.new()
    n = max(2, int(seg * (a1 - a0) / 360) + 1)
    angs = [math.radians(a0 + (a1 - a0) * i / (n - 1)) for i in range(n)]

    def v(x, r, a):
        return bm.verts.new((x * MM, -r * MM * math.cos(a), r * MM * math.sin(a)))
    o0 = [v(x0, r_out, a) for a in angs]
    o1 = [v(x1, r_out, a) for a in angs]
    i0 = [v(x0, r_in, a) for a in angs]
    i1 = [v(x1, r_in, a) for a in angs]
    for k in range(n - 1):
        bm.faces.new((o0[k], o0[k + 1], o1[k + 1], o1[k]))
        bm.faces.new((i0[k + 1], i0[k], i1[k], i1[k + 1]))
        bm.faces.new((o0[k + 1], o0[k], i0[k], i0[k + 1]))
        bm.faces.new((o1[k], o1[k + 1], i1[k + 1], i1[k]))
    bm.faces.new((o0[0], o1[0], i1[0], i0[0]))
    bm.faces.new((o1[-1], o0[-1], i0[-1], i1[-1]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return finish(bm, name, m, sharp=30)


def box(c, size, m, rot=(0, 0, 0), name='B', bevel=0.0):
    """方块（毫米）：中心 c、尺寸 size、绕 XYZ 转（度）；bevel 倒角（毫米）"""
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        v.co = Vector((v.co.x * size[0] * MM, v.co.y * size[1] * MM, v.co.z * size[2] * MM))
    if bevel > 0:
        bmesh.ops.bevel(bm, geom=list(bm.edges) + list(bm.verts), offset=bevel * MM, segments=3, affect='EDGES', profile=0.5)
    ob = finish(bm, name, m, sharp=35)
    ob.matrix_world = T(*c) @ (R(rot[2], 'Z') @ R(rot[1], 'Y') @ R(rot[0], 'X'))
    return ob


def cyl(c, r, h, m, axis='Y', seg=64, name='C', bevel=0.0):
    """圆柱（毫米）：中心 c、半径 r、长 h，轴向 axis"""
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=seg, radius1=r * MM, radius2=r * MM, depth=h * MM)
    if bevel > 0:
        cap = [e for e in bm.edges if not e.is_manifold or all(abs(abs(v.co.z) - h * MM / 2) < 1e-7 for v in e.verts)]
        bmesh.ops.bevel(bm, geom=cap, offset=bevel * MM, segments=3, affect='EDGES', profile=0.5)
    ob = finish(bm, name, m, sharp=40)
    rot = {'X': R(90, 'Y'), 'Y': R(90, 'X'), 'Z': Matrix.Identity(4)}[axis]
    ob.matrix_world = T(*c) @ rot
    return ob


def curve_to_mesh(ob, m):
    dg = bpy.context.evaluated_depsgraph_get()
    me = bpy.data.meshes.new_from_object(ob.evaluated_get(dg))
    CREATED.remove(ob)
    bpy.data.objects.remove(ob)
    ob2 = bpy.data.objects.new('CurveMesh', me)
    if not me.materials:
        me.materials.append(m)
    for p in me.polygons:
        p.use_smooth = True
    return link(ob2)


def tube(pts, r, m, name='Tube'):
    """沿折线（毫米）的圆管：软管、电线"""
    cu = bpy.data.curves.new(name, 'CURVE')
    cu.dimensions = '3D'
    sp = cu.splines.new('NURBS')
    sp.points.add(len(pts) - 1)
    for p, q in zip(sp.points, pts):
        p.co = (q[0] * MM, q[1] * MM, q[2] * MM, 1)
    sp.use_endpoint_u = True
    sp.order_u = min(4, len(pts))
    cu.bevel_depth = r * MM
    cu.bevel_resolution = 4
    cu.use_fill_caps = True
    ob = bpy.data.objects.new(name, cu)
    link(ob)
    return curve_to_mesh(ob, m)


def font():
    global FONT
    if FONT is None:
        FONT = False
        for p in ('/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf', '/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf'):
            if os.path.exists(p):
                FONT = bpy.data.fonts.load(p)
                break
    return FONT or None


def stencil(txt, x, r, h, m, ang=0.0, narrow=0.82, spacing=1.15):
    """模板字：照实物「绕着弹体一圈写」（弹立起来时字是横的）——横放、弹头朝右时字竖着、从上往下读，字头朝弹头。
       x = 这几行字的中心在弹轴上的位置，r 弹体半径，h 字高（毫米，约 0.1 倍口径），ang 字中心在圆周上的角度（0 朝镜头）
       图标版只写一行型号（11-27 美术审查：小号的几行字缩到 1 倍只剩 2～3 像素的脏点），口径定了比例的，字高至少是 2 倍图上 5 像素"""
    if CUR['k']:
        h = max(h, 5.2 / (2 * CUR['k']))
    cu = bpy.data.curves.new('T', 'FONT')
    cu.body = txt
    f = font()
    if f:
        cu.font = f
    cu.size = h * 1.37 * MM   # 字号 → 大写字母的高（DejaVu 大写约 0.73 倍字号）
    cu.align_x = 'CENTER'
    cu.align_y = 'CENTER'
    cu.space_line = spacing
    ob = bpy.data.objects.new('T', cu)
    bpy.context.scene.collection.objects.link(ob)
    dg = bpy.context.evaluated_depsgraph_get()
    me = bpy.data.meshes.new_from_object(ob.evaluated_get(dg))
    bpy.data.objects.remove(ob)
    rr = r + 0.3
    a_c = CAM['elev'] + math.radians(ang)
    for v in me.vertices:
        tx, ty = v.co.x / MM * narrow, v.co.y / MM   # 字的横（沿圆周往下）、竖（朝弹头）
        a = a_c - tx / rr
        v.co = Vector(((x + ty) * MM, -rr * MM * math.cos(a), rr * MM * math.sin(a)))
    me.update()
    ob2 = bpy.data.objects.new('Txt', me)
    me.materials.append(m)
    return link(ob2)


################################################################ 共用的部件
def case_us120(mouth=570, seal=True):
    """北约 120 毫米：钢底座（暗青铜）+ 黑胶圈 + 浅灰可燃药筒（略带青绿）+ 口部白色密封环（M829A3 / M830A1 厂家图）"""
    lathe([(0, 0), (0, 70), (2, 76), (20, 76), (22, 73), (25, 73), (27, 75), (56, 75), (58, 73)], M.stub, name='stub')
    lathe([(58, 72.6), (60, 73.6), (70, 73.6), (72, 72.4)], M.rubber, name='rubber')
    lathe([(72, 72.2), (440, 70.6), (478, 66.5), (500, 64.2)] + ([] if seal else [(545, 63.8), (545, 40)]), M.us_comb, name='comb')
    if seal:
        lathe([(500, 64.0), (502, 64.6), (mouth - 2, 64.4), (mouth, 62), (mouth, 30)], M.seal, name='seal')


def case_rim(rim_r, body_r0, body_r1, shoulder_x, neck_r, neck_x, mouth, m, name='case'):
    """整装弹的金属药筒（带底缘）：底缘、筒身（略锥）、肩、颈、口"""
    lathe([(0, 0), (0, rim_r - 2), (1.5, rim_r), (8, rim_r), (9, body_r0 - 1.5), (11, body_r0), (shoulder_x, body_r1),
           (neck_x, neck_r), (mouth - 1.5, neck_r), (mouth, neck_r - 1.2), (mouth, neck_r - 6)], m, name=name)


def case_105(m):
    case_rim(74, 67.5, 63.5, 520, 57, 548, 617, m)


def case_100(m):
    case_rim(71, 66, 62, 626, 53.5, 652, 695, m)


def seams(prof, angs, m, w=1.4):
    """弹托的瓣缝：沿外形轮廓的细黑线（比表面高一点点）"""
    for a in angs:
        lathe(prof, m, a0=a - w / 2, a1=a + w / 2, dr=0.25, name='seam')


def lens(x, r):
    """镜片：镜筒口上一片微凸的深色镀膜玻璃"""
    lathe([(x - 2, 0), (x - 2, r), (x + 0.3, r), (x + 1.0, r * 0.7), (x + 1.4, 0)], M.glass, name='lens')


def tip(x0, x1, r, m):
    """钢尖：一小段圆柱接卵形"""
    L = x1 - x0
    lathe([(x0, r), (x0 + L * 0.3, r), (x0 + L * 0.55, r * 0.84), (x0 + L * 0.78, r * 0.52), (x1 - L * 0.04, r * 0.12), (x1, 0)], m, name='tip')


def apfsds_spool(rod_x1, tip_x, nose_x, rod_r=12.5, rod_m=None, sabot_x=570, disc_x=748, disc_r=57):
    """北约 120 尾翼稳定脱壳穿甲弹（M829A3 那种线轴形黑弹托：细腰、前端外扩成带缺口的圆盘；细长杆、钢尖）"""
    rod_m = rod_m or M.du
    prof = [(sabot_x - 6, 36), (sabot_x + 14, 34), (sabot_x + 30, 23.5), (disc_x - 50, 21.5), (disc_x - 26, 27),
            (disc_x - 12, 40), (disc_x - 4, 51), (disc_x, disc_r - 3)]
    lathe(prof, M.black_sabot, name='sabot')
    lathe([(disc_x, disc_r - 3), (disc_x + 1, disc_r - 1), (disc_x + 7, disc_r - 1), (disc_x + 7, 46), (disc_x + 13, 46),
           (disc_x + 15, 30), (disc_x + 18, 18), (disc_x + 20, rod_r + 2)], M.black_sabot, name='disc')
    for i in range(12):   # 圆盘前缘 12 个齿（缺口）
        a = i * 30.0 + 6
        sleeve(disc_x + 6.5, disc_x + 13, 45, disc_r - 1, a, a + 19, M.black_sabot, name='tooth')
    seams(prof, (24.0, 144.0, 264.0), M.band_black, w=1.2)
    lathe([(disc_x + 18, rod_r), (rod_x1, rod_r)], rod_m, name='rod')
    tip(rod_x1, nose_x, rod_r, M.steel)


def apfsds_105(rod_m, nose, ring_x=700, rod_x1=None, rod_r=11.0, mouth=617):
    """105 尾翼稳定脱壳穿甲弹（M900 / M833 / DM33）：三瓣铝弹托（黑）、口部尼龙闭气带（白）、前端钢定心环（三道剪切槽）、长杆、钢尖"""
    prof = [(mouth - 5, 52), (ring_x, 52)]
    lathe(prof, M.black_sabot, name='sabot')
    seams(prof, (26.0, 146.0, 266.0), M.band_black, w=1.2)
    band(mouth + 2, mouth + 16, 52, M.seal, lift=0.4)
    lathe([(ring_x, 51.5), (ring_x + 34, 51.5)], M.steel_dk, name='ring')
    for g in (8, 17, 26):
        lathe([(ring_x + g - 1, 51.6), (ring_x + g, 50.0), (ring_x + g + 1, 51.6)], M.band_black, name='groove')
    lathe([(ring_x + 34, 50), (ring_x + 38, 46), (ring_x + 62, 24), (ring_x + 70, rod_r + 2.5), (ring_x + 72, rod_r + 1)], M.black_sabot, name='front')
    rod_x1 = rod_x1 or (nose - 52)
    lathe([(ring_x + 70, rod_r), (rod_x1, rod_r)], rod_m, name='rod')
    tip(rod_x1, nose, rod_r, M.steel)


def apds(mouth, nose, m_sabot, txt=None, txt_m=None):
    """脱壳穿甲弹（M392A2 / DM13，英国 L52 那一族）：全口径的铝弹托（黑）包着碳化钨弹芯，前面露出弹芯的风帽"""
    prof = [(mouth - 5, 52), (mouth + 100, 52), (mouth + 108, 50.5), (mouth + 122, 43), (mouth + 133, 34), (mouth + 135, 30)]
    lathe(prof, m_sabot, name='sabot')
    seams(prof, (26.0, 146.0, 266.0), M.band_black, w=1.2)
    band(mouth + 3, mouth + 15, 52, M.seal, lift=0.4)
    L = nose - (mouth + 133)
    lathe([(mouth + 133, 26), (mouth + 133 + L * 0.3, 24), (mouth + 133 + L * 0.6, 18), (mouth + 133 + L * 0.85, 9), (nose - 2, 2.5), (nose, 0)], M.black_paint, name='cap')
    if txt:
        stencil(txt, mouth + 55, 52, 8, txt_m or M.white)


def heat_spike(mouth, r_body, body_x1, spike_x0, spike_r, spike_x1, nose, m_body, cal):
    """北约破甲弹（M456 / M830 / DM12）：全口径黑弹体、卵形头、细长钢探针、探针头的碰炸开关"""
    L = spike_x0 - body_x1
    lathe([(mouth - 10, r_body), (body_x1, r_body), (body_x1 + L * 0.25, r_body * 0.95), (body_x1 + L * 0.55, r_body * 0.82),
           (body_x1 + L * 0.8, r_body * 0.6), (spike_x0, r_body * 0.42)], m_body, name='body')
    lathe([(spike_x0 - 2, r_body * 0.42 + 1), (spike_x0 + 10, r_body * 0.42 + 1), (spike_x0 + 12, spike_r + 2)], M.steel_dk, name='sw1')
    lathe([(spike_x0 + 12, spike_r), (spike_x1, spike_r * 0.92)], M.steel_dk, name='spike')
    hr = spike_r * 1.55
    lathe([(spike_x1, spike_r * 0.92), (spike_x1, hr), (spike_x1 + 4, hr + 1), (nose - 18, hr + 1), (nose - 13, hr * 0.85),
           (nose - 6, hr * 0.5), (nose, 0)], M.steel, name='sw2')


################################################################ 每一发
ITEMS = {}


def item(name, fam=None, kind='ammo', case=None, nose=None, full=None, vis=None, dia=None, hmax=None, noscale=False, extra=False):
    """登记一发：fam 口径（同一口径一个比例尺）；case 药筒长、nose 弹尖 x（毫米，带药筒的）；full 不带药筒的整发长；
       vis 不归口径的：只画前面这么长（毫米，太长的导弹 / 火箭），不给就整个塞进框；dia 最粗的地方（毫米，比例尺还要让它竖着放得下）；
       hmax 按框塞满的最高几像素（弹链、机炮弹：比主炮弹种图小一号）；
       noscale 这一发不参与定口径比例（太长的：按口径比例放不下就自己缩一点塞进框——尾翼不能切）；
       extra 平时不渲、不打包（only= 点名才渲）：125 穿甲弹的装填形态（棕色可燃筒），留给以后配弹界面的大图"""
    def deco(fn):
        ITEMS[name] = dict(fn=fn, fam=fam, kind=kind, case=case, nose=nose, full=full, vis=vis, dia=dia, hmax=hmax, noscale=noscale, extra=extra)
        return fn
    return deco


# ======== 北约 120 毫米（M256 / Rh-120）：可燃药筒 570 毫米
@item('m829a3', fam='120', case=570, nose=982)
def _():   # 诺格资料：全长 982，弹丸 924；黑色线轴形复合弹托、贫铀杆、钢尖（尾翼在药筒里）
    case_us120()
    apfsds_spool(878, 905, 982)


@item('m830', fam='120', case=570, nose=982)
def _():   # FAS 剖面图：近全口径黑弹体、卵形头、细长钢探针 + 碰炸开关；黑底黄字
    case_us120()
    heat_spike(570, 58.5, 700, 790, 11.5, 952, 982, M.black_paint, 120)
    stencil('M830', 640, 58.5, 16, M.yellow)


@item('m830a1', fam='120', case=570, nose=981)
def _():   # 诺格资料：全长 981；黑色三瓣铝弹托（前端台阶），黑锥形弹头上两道银色近炸开关环、金色小尖
    case_us120()
    prof = [(560, 50), (724, 50), (726, 59), (808, 59), (811, 42)]
    lathe(prof, M.black_sabot, name='sabot')
    seams(prof, (30.0, 150.0, 270.0), M.band_black, w=1.2)
    lathe([(810, 36), (900, 21)], M.black_paint, name='cone1')
    lathe([(900, 21), (906, 20)], M.steel, name='ring1')
    lathe([(906, 20), (935, 13)], M.black_paint, name='cone2')
    lathe([(935, 13), (941, 11.8)], M.steel, name='ring2')
    lathe([(941, 11.8), (962, 6.5)], M.black_paint, name='cone3')
    lathe([(962, 6.5), (976, 2.5), (981, 0)], M.gold, name='tip')
    stencil('M830A1', 640, 50, 16, M.yellow)


@item('m1028', fam='120', case=570, nose=780)
def _():   # GD-OTS：全长 780；橄榄绿平头霰弹罐 + 白字，罐尾白色闭气环、暗青铜环
    case_us120(seal=False)
    lathe([(545, 63.6), (547, 64.2), (556, 64.2), (558, 63.2)], M.rubber, name='ring_dk')
    lathe([(558, 62.6), (568, 62.6)], M.white, name='obt')
    lathe([(568, 61.2), (580, 61.2)], M.stub, name='bronze')
    lathe([(580, 59.6), (774, 59.6), (777, 58.6), (780, 56), (780, 0)], M.od, name='can')
    stencil('M1028', 690, 59.6, 16, M.white)   # 实物是两行「CARTRIDGE, 120MM: / Canister, M1028」：图标版只留型号


@item('jet120', fam='120', case=570, nose=990)
def _():   # 「金属射流弹」（游戏里的串联破甲弹）：M830 式黑弹体 + 带前级装药的粗探针，黄环 = 含高爆
    case_us120()
    lathe([(560, 58.5), (700, 58.5), (722, 56), (748, 49), (770, 39), (786, 28.5)], M.black_paint, name='body')
    band(688, 702, 58.5, M.yellow)
    lathe([(786, 27), (787, 25), (798, 25), (800, 16)], M.steel_dk, name='sw1')
    lathe([(800, 15), (900, 14.5)], M.steel_dk, name='probe')
    lathe([(900, 20), (904, 24), (944, 24), (950, 20), (952, 12)], M.black_paint, name='pre')   # 前级装药
    lathe([(950, 12), (972, 11), (972, 15), (980, 15), (985, 9), (990, 0)], M.steel, name='fz')
    stencil('HEAT-T', 640, 58.5, 16, M.yellow)


@item('dm53', fam='120', case=570, nose=990)
def _():   # 豹 2A6：钨合金长杆（更长更细）、黑弹托（同北约动能弹「黑弹托白字」，△）
    case_us120()
    apfsds_spool(924, 945, 990, rod_r=11.5, rod_m=M.wha, disc_x=742, disc_r=58)


@item('dm33', fam='120', case=570, nose=950)
def _():   # 豹 2A4：钨合金杆比 DM53 短粗（△）
    case_us120()
    apfsds_spool(890, 908, 950, rod_r=13.5, rod_m=M.wha, disc_x=736, disc_r=58)


@item('dm12', fam='120', case=570, nose=982)
def _():   # DM12：M830 就是照它造的，外形相同；黑色系（没找到德军实物彩照，△）
    case_us120()
    heat_spike(570, 58.5, 700, 790, 11.5, 952, 982, M.black_paint, 120)
    stencil('DM12', 640, 58.5, 16, M.yellow)


# ======== 北约 105 毫米（M68 / L7）：整装弹，美军 M148 钢药筒（灰橄榄磷化），德军黄铜药筒（△）
@item('m900', fam='105', case=617, nose=1003)
def _():   # bulletpicker：「round is black with white markings」；三瓣铝弹托、钢定心环三道剪切槽、尼龙闭气带、贫铀杆钢尖
    case_105(M.us_case)
    apfsds_105(M.du, 1003)
    stencil('M900', 660, 52, 15, M.white)


@item('m833', fam='105', case=617, nose=955)
def _():   # M60A3：贫铀杆，比 M900 短（按同族，△）
    case_105(M.us_case)
    apfsds_105(M.du, 955, ring_x=690)
    stencil('M833', 655, 52, 15, M.white)


@item('m392', fam='105', case=617, nose=862)
def _():   # M392A2 脱壳穿甲弹：黑，白字
    case_105(M.us_case)
    apds(617, 862, M.black_sabot, 'M392A2')


@item('m456', fam='105', case=617, nose=1006)
def _():   # GD-OTS M456A2：全长 1005.8；近全口径黑弹体、细长探针、压电鼻帽、塑料闭气环；黑底黄字
    case_105(M.us_case)
    band(622, 636, 52.4, M.seal, lift=0.3)
    heat_spike(617, 52.4, 690, 788, 10.5, 975, 1006, M.black_paint, 105)
    stencil('M456A2', 662, 52.4, 15, M.yellow)


@item('jet105', fam='105', case=617, nose=1010)
def _():   # 「金属射流弹」105：M456 式 + 带前级装药的粗探针、黄环
    case_105(M.us_case)
    band(622, 636, 52.4, M.seal, lift=0.3)
    lathe([(607, 52.4), (690, 52.4), (712, 50), (740, 44), (765, 33), (782, 22), (788, 18)], M.black_paint, name='body')
    band(676, 688, 52.4, M.yellow)
    lathe([(788, 14), (900, 13.5)], M.steel_dk, name='probe')
    lathe([(900, 18), (904, 21), (946, 21), (952, 16), (954, 11)], M.black_paint, name='pre')
    lathe([(952, 11), (990, 10), (990, 14), (998, 14), (1004, 8), (1010, 0)], M.steel, name='fz')
    stencil('HEAT-T', 662, 52.4, 15, M.yellow)


@item('dm13', fam='105', case=617, nose=870)
def _():   # 豹 1：DM13 脱壳穿甲弹（L52 那一族），黄铜药筒（△）
    case_105(M.brass)
    apds(617, 870, M.black_sabot, 'DM13')


@item('dm33l7', fam='105', case=617, nose=995)
def _():   # 豹 1A5：DM33（105）尾翼稳定脱壳穿甲弹，钨合金杆，黄铜药筒（△）
    case_105(M.brass)
    apfsds_105(M.wha, 995, ring_x=698, rod_r=12)
    stencil('DM33', 660, 52, 15, M.white)


@item('dm12h', fam='105', case=617, nose=1006)
def _():   # 豹 1：DM12（105）破甲弹 = M456 的许可生产型，外形同 M456；黑底黄字，黄铜药筒（△）
    case_105(M.brass)
    band(622, 636, 52.4, M.seal, lift=0.3)
    heat_spike(617, 52.4, 690, 788, 10.5, 975, 1006, M.black_paint, 105)
    stencil('DM12', 662, 52.4, 15, M.yellow)


# ======== 苏 / 俄 / 中 125 毫米（分装：只画弹丸）
#   穿甲弹画裸弹丸（11-27 美术审查第二轮：装填形态「棕色可燃筒里只露出弹托前缘和长杆」缩到 16 × 70 像素正好是注射器的轮廓，
#   浅灰弹托就是注射器的接头——规范本来就留了「认不出就退回画裸弹丸」）：长杆 + 弹托 + 尾翼，一眼就是尾翼稳定脱壳穿甲弹，
#   和旁边的 M829A3 读成同一类。装填形态那几张留着（*_lf，extra：平时不渲、不打包），以后配弹界面的大图用
def fins_swept(x_le, x_tip0, x_tip1, r_root, r_tip, t, m, n=5, rot0=0.0):
    """后掠尾翼（翼平面里 x 沿弹轴、r 径向）：根弦 0～x_le 贴着杆，前缘从 (x_le, 根) 斜到 (x_tip1, 翼尖)，翼尖弦 x_tip0～x_tip1，后缘竖回根部"""
    return fins(n, [(0, r_root), (x_le, r_root), (x_tip1, r_tip), (x_tip0, r_tip)], t, m, rot0=rot0)


@item('bm42', fam='125', full=570)
def _():   # 3BM42「芒果」裸弹丸（美军手册照片：全长 569.62、弹托 Ø129.06、弹尖到弹托前端 193.42；2022 军队展 BM44：杆是石板蓝灰漆）：
    #   钢套长杆 + 暗钢风帽；环形铝弹托——前段银灰（三瓣、三道缝），中间一道黑闭气带，后面收细一段黑的、再接一个乳白塑料锥；
    #   五片全口径后掠尾翼（同族 3BM15 图纸：72° 间隔、翼展 Ø125），同杆一个颜色
    lathe([(0, 12.6), (218, 14.6), (374, 15.0), (512, 14.2)], M.ru_slate, name='rod')
    lathe([(374, 18.2), (396, 16.4), (424, 14.6)], M.ru_slate, name='collar')   # 弹托前面杆略粗的一段（照片上看得出）
    lathe([(510, 14.2), (520, 13.4), (546, 8.0), (563, 3.0), (568, 1.1), (570, 0)], M.steel_dk, name='cap')
    prof = [(311, 63.6), (366, 63.6), (370, 63.0), (373, 61.4), (374, 58.5), (374, 18)]
    lathe(prof, M.alu_matte, name='sabot')
    seams(prof[:4], (35.0, 155.0, 275.0), M.band_black, w=1.4)
    lathe([(283, 64.3), (311, 64.3)], M.obt_blk, name='obt')               # 闭气带 Ø128.6
    lathe([(248, 36.5), (283, 42.5), (283, 64.0)], M.obt_blk, name='rear')  # 收细的一段（黑）
    lathe([(216, 15.5), (220, 24), (248, 35)], M.cream, name='cone')         # 乳白塑料锥
    fins_swept(102, 4, 38, 12.0, 62.0, 3.5, M.ru_slate)


@item('bm60', fam='125', full=735, noscale=True)
def _():   # 3BM60「铅-2」（3VBM23）裸弹丸（△：只有文字资料——钨合金长杆、铝合金多瓣弹托）：弹托照 2022 军队展同代的 BM66
    #   （浅灰漆，前端一圈宽「杯口」、中间细腰、后面喇叭口 + 闭气带，四瓣），杆近尖处几道环槽；六片小翼展的尾翼（△）。
    #   比 9M119（695）还长：按口径比例放不下，它自己缩一点塞进框（尾翼不能切，见 render）
    lathe([(0, 10.2), (700, 11.2)], M.ru_slate, name='rod')
    for x in (682, 690):   # 环槽
        band(x, x + 3, 11.2, M.band_black, lift=0.1)
    tip(700, 735, 11.2, M.steel_dk)
    prof = [(292, 14), (298, 34), (308, 54), (318, 61.5), (330, 62.6), (348, 62.6), (356, 58), (372, 50), (400, 45.5), (430, 44.5),
            (452, 46.5), (468, 52), (476, 58), (482, 60.5), (500, 61), (503, 59.5), (505, 52), (508, 36), (511, 20), (513, 13)]
    lathe(prof, M.ru_sabot2, name='sabot')   # 细腰不要掐太狠（掐深了像一根狗骨头）
    seams(prof[1:-3], (45.0, 135.0, 225.0, 315.0), M.band_black, w=1.6)
    lathe([(332, 64.0), (344, 64.0)], M.obt_blk, name='obt')
    fins_swept(88, 2, 30, 9.5, 46.0, 3.0, M.ru_slate, n=6)


@item('bm22', fam='125', full=560)
def _():   # 3BM22「别针」裸弹丸（△：同 3BM15 一族——钢弹体 + 碳化钨芯、短铝弹托、细长尾杆、五片全口径尾翼；弹托前面一段灰绿锥面
    #   （乌克兰识别手册照片：装填形态露出的就是这段锥面 + 弹头），弹体比 3BM15 细长；灰绿漆、黑字）
    body = M.ru_gg
    lathe([(0, 12.2), (8, 13.4), (100, 13.8), (318, 17.0)], body, name='boom')
    lathe([(318, 62.6), (352, 62.6), (353, 60)], M.alu_matte, name='sabot')
    seams([(318, 62.6), (352, 62.6)], (20.0, 140.0, 260.0), M.band_black, w=1.4)
    lathe([(328, 64.1), (338, 64.1)], M.obt_blk, name='obt')
    lathe([(352, 61), (360, 58), (404, 26), (410, 19.5)], body, name='ramp')   # 弹托前端的锥面
    lathe([(408, 19), (462, 18.4), (470, 17.6)], body, name='body')
    band(450, 454, 18.5, M.band_black, lift=0.1)
    lathe([(470, 17.6), (500, 12.8), (502, 12.2)], body, name='nose')
    lathe([(502, 12), (540, 5.2), (556, 1.6), (560, 0)], M.steel_dk, name='cap')
    stencil('БМ22', 428, 18.6, 20, M.band_black)
    fins_swept(100, 0, 24, 12.0, 62.6, 3.5, body)


@item('bm15', fam='125', full=547)
def _():   # 3BM15 裸弹丸（БМ-15 图纸：全长 547.38，弹托 Ø125.18、闭气带 Ø128.15，尾翼翼展 Ø125.18、五片 72°、前缘后掠 37°）：
    #   钢弹体（前部内有碳化钨芯）+ 长锥形头、风帽（Ø27.45 处一道接缝）；短的三瓣铝弹托，前端一圈齿；弹体根部 43° 喇叭口；
    #   细长尾杆（Ø35.65 → 27.94）；灰漆（乌克兰识别手册照片：露出的弹头浅灰）、黑字「БМ-15」
    body = M.ru_grey
    lathe([(0, 12.2), (8, 13.6), (98, 14.0), (325, 17.8)], body, name='boom')
    prof = [(325, 62.6), (358, 62.6), (359, 61.0), (359, 50.0)]
    lathe(prof, M.alu_matte, name='sabot')
    lathe([(335, 64.1), (344, 64.1)], M.obt_blk, name='obt')
    for i in range(9):     # 前端一圈齿（三瓣、每瓣三个）
        a = i * 40.0 + 8
        sleeve(358.5, 378, 50, 62.0, a, a + 24, M.alu_matte, name='tooth')
    seams(prof[:2], (20.0, 140.0, 260.0), M.band_black, w=1.4)
    lathe([(358, 34), (379, 31.5), (392, 21.2)], body, name='flare')
    lathe([(392, 21.2), (444, 20.9), (478, 13.9)], body, name='body')
    lathe([(478, 13.7), (482, 12.4), (541, 3.8), (544.5, 2.6), (547, 0)], M.steel_dk, name='cap')
    stencil('БМ15', 418, 21.0, 20, M.band_black)
    fins_swept(98, 0, 21, 12.0, 62.6, 3.5, body)


@item('dtc10', fam='125', full=640)
def _():   # DTC10-125（99A）裸弹丸（△：外形、颜色都没查到实物——按同代长杆穿甲弹画）：钨合金长杆 + 钢尖、前后两段锥面的三瓣铝弹托
    #   （中间一道黑闭气带）、六片小翼展的后掠尾翼
    lathe([(0, 11.6), (606, 12.5)], M.wha, name='rod')
    tip(606, 640, 12.5, M.steel)
    prof = [(250, 15), (262, 30), (290, 56), (300, 62.6), (392, 62.6), (402, 58), (450, 24), (462, 15)]
    lathe(prof, M.alu_matte, name='sabot')
    seams(prof[1:-1], (20.0, 140.0, 260.0), M.band_black, w=1.4)
    lathe([(330, 64.0), (346, 64.0)], M.obt_blk, name='obt')
    fins_swept(96, 2, 30, 11.0, 48.0, 3.0, M.steel_dk, n=6)


# ---- 装填形态（extra：平时不渲、不打包；only=bm42_lf 这样点名才渲）——棕色可燃筒里露出弹托前缘和长杆，留给配弹界面的大图
@item('bm42_lf', fam='125', full=621, extra=True)
def _():   # 3BM42「芒果」（BM44 装填组件，621）：棕色可燃筒（白、绿色环，黑字「БМ44 125-Д-81」），露出灰色弹托前缘和钢套长杆
    lathe([(0, 0), (0, 58), (3, 62.5), (390, 62.5), (390, 40)], M.ru_brown, name='case')
    band(52, 80, 62.5, M.band_green)
    band(96, 108, 62.5, M.band_white)
    stencil('БМ44', 250, 62.5, 20, M.band_black)   # 实物还有一行「125-Д-81」：图标版只留型号
    lathe([(390, 62.9), (399, 62.9), (399, 45)], M.band_black, name='obt')
    lathe([(399, 63.6), (438, 63.6), (440, 61), (444, 46), (450, 27), (455, 17)], M.ru_sabot, name='sabot')
    seams([(399, 63.6), (438, 63.6), (440, 61), (444, 46)], (35.0, 155.0, 275.0), M.band_black, w=1.4)
    lathe([(454, 13.5), (588, 13.5)], M.ru_rod, name='rod')
    tip(588, 621, 13.5, M.ru_rod)


@item('bm60_lf', fam='125', full=735, noscale=True, extra=True)
def _():   # 3BM60「铅-2」（3VBM23，735）装填形态（△）：棕色可燃筒（素筒：筒上的色环、字查不到实物照片），露出大号多瓣浅灰弹托、细长弹头
    lathe([(0, 0), (0, 58), (3, 62.5), (378, 62.5), (378, 40)], M.ru_brown, name='case')
    lathe([(378, 62.9), (394, 62.9), (394, 45)], M.band_white, name='wb')
    lathe([(394, 62.9), (410, 62.9), (410, 45)], M.band_black, name='bb')
    prof = [(410, 63.5), (448, 63.5), (454, 52), (468, 39), (520, 36), (545, 40), (565, 48), (580, 54), (588, 54.5), (590, 48), (593, 30), (596, 17)]
    lathe(prof, M.ru_sabot, name='sabot')
    seams(prof[:-2], (45.0, 135.0, 225.0, 315.0), M.band_black, w=1.6)
    lathe([(595, 16), (603, 15), (603, 12)], M.ru_sabot, name='collar')
    lathe([(602, 11.8), (712, 11.2)], M.ru_sabot, name='rod')
    tip(712, 735, 11.2, M.ru_sabot)


@item('bm22_lf', fam='125', full=610, extra=True)
def _():   # 3BM22「别针」（BM23 装填组件，610）：浅褐可燃筒、红环、黑字「БМ23 125-Д-81」；灰绿锥形弹托前缘 + 弹头（乌克兰识别手册照片）
    lathe([(0, 0), (0, 58), (3, 62.5), (440, 62.5), (440, 40)], M.ru_tan, name='case')
    band(18, 62, 62.5, M.band_red)
    stencil('БМ23', 270, 62.5, 20, M.band_black)
    lathe([(440, 61), (448, 59), (500, 24), (506, 20)], M.ru_gg, name='sabot')
    lathe([(505, 17), (556, 16.2)], M.ru_gg, name='body')
    lathe([(556, 16.2), (580, 12.5), (600, 5), (610, 0)], M.ru_gg, name='nose')


@item('bm15_lf', fam='125', full=600, extra=True)
def _():   # 3BM15（BM18 装填组件）：褐色可燃筒、红色标记（乌克兰识别手册照片），灰色弹头
    lathe([(0, 0), (0, 58), (3, 62.5), (430, 62.5), (430, 40)], M.ru_brown, name='case')
    band(20, 58, 62.5, M.band_red)
    stencil('БМ18', 265, 62.5, 20, M.band_black)
    lathe([(430, 61), (438, 58), (478, 30), (486, 22)], M.ru_grey, name='sabot')
    lathe([(485, 19), (552, 18)], M.ru_grey, name='body')
    lathe([(552, 18), (575, 13), (592, 5), (600, 0)], M.ru_grey, name='nose')


@item('dtc10_lf', fam='125', full=640, extra=True)
def _():   # DTC10-125 装填形态（△）：浅褐可燃筒、白环，灰弹托前缘、深灰钨合金杆
    lathe([(0, 0), (0, 58), (3, 62.5), (402, 62.5), (402, 40)], M.ru_tan, name='case')
    band(70, 86, 62.5, M.band_white)
    lathe([(402, 62.9), (411, 62.9), (411, 45)], M.band_black, name='obt')
    lathe([(411, 63.6), (446, 63.6), (448, 61), (452, 46), (458, 27), (463, 16)], M.ru_sabot, name='sabot')
    seams([(411, 63.6), (446, 63.6), (448, 61), (452, 46)], (35.0, 155.0, 275.0), M.band_black, w=1.4)
    lathe([(462, 12.5), (606, 12.5)], M.wha, name='rod')
    tip(606, 640, 12.5, M.steel)


def heatfs125(body_m, L=660, tandem=False, txt=None, txt2=None, fin_m=None):
    """125 尾翼稳定破甲弹（3BK18M，乌克兰识别手册照片）：钢尾管 + 折叠尾翼、后环，弹体两道凸起定心带，
       前锥接 V-15 细长引信（小金属尖）；tandem：前锥接细探针、前级装药（3BK31 / 射流弹）"""
    fin_m = fin_m or M.tail   # 尾管、尾翼单独一种缎面暗钢（原来共用探针的亮钢：黑白条纹的镜面线轴）
    lathe([(0, 0), (0, 26), (160, 26)], M.tail, name='boom')
    lathe([(0, 30), (0, 55), (1, 57), (10, 57), (11, 54), (11, 30)], M.redbrown, name='ring')   # 后环：哑光红棕（原来亮橙，像一枚铜币）
    for i in range(6):   # 折叠尾翼：顺着尾管贴着的六片（中间露出尾管）
        a = i * 60.0 + 12
        sleeve(15, 142, 40, 46, a, a + 38, fin_m, name='fin')
    lathe([(150, 26), (160, 32), (172, 48), (185, 58), (195, 60.5), (400, 61)], body_m, name='body')
    band(214, 226, 61, body_m, lift=1.4)
    band(244, 256, 61, body_m, lift=1.4)
    if not tandem:
        lathe([(400, 61), (430, 57), (470, 42), (500, 26), (505, 22)], body_m, name='front')
        lathe([(505, 21), (515, 20), (560, 15), (610, 11), (640, 9.5)], M.alu, name='fuze')
        lathe([(640, 9.5), (642, 11), (650, 11), (652, 8), (L - 2, 3.5), (L, 0)], M.steel, name='cap')
    else:
        lathe([(400, 61), (430, 56), (460, 40), (476, 26), (480, 20)], body_m, name='front')
        lathe([(479, 13), (L - 92, 12.5)], M.steel_dk, name='probe')
        lathe([(L - 92, 16), (L - 88, 23), (L - 52, 23), (L - 46, 16), (L - 44, 11)], body_m, name='pre')   # 前级装药
        lathe([(L - 45, 10), (L - 14, 9.5), (L - 14, 12), (L - 8, 12), (L - 4, 6), (L, 0)], M.steel, name='fz')
    if txt:   # 图标版只写一行型号（实物还有引信、炸药代号）
        stencil(txt, 320, 61, 20, M.band_black)


@item('bk18m', fam='125', full=660)
def _():   # 3BK18M：带引信 660；灰绿弹体，黑字「БК18М В-15」、炸药代号
    heatfs125(M.ru_gg, 660, txt='БК18М')


@item('bk31', fam='125', full=690)
def _():   # 3BK31 串联破甲弹：长探针上一节前级装药（按同族画，△）
    heatfs125(M.ru_grey, 690, tandem=True, txt='БК31')


@item('heat125', fam='125', full=660)
def _():   # 99A 的 125 破甲弹：外形照苏式（3BK18M），颜色没查到（△）——橄榄灰
    heatfs125(M.cn_olive, 660)


@item('jet125', fam='125', full=690)
def _():   # 「金属射流弹」125：串联破甲（同 3BK31 外形），深灰弹体
    heatfs125(M.ru_dkgrey, 690, tandem=True)


def hefrag125(body_m, txt=None):
    """125 杀爆弹（3OF26，乌克兰识别手册 + NGIC）：橙褐塑料后环、阳极氧化浅绿尾段（折叠尾翼的黑缝）、两道凸起定心带、
       长卵形头、V-429E 引信"""
    lathe([(0, 0), (0, 56), (2, 61), (28, 61), (30, 56), (30, 0)], M.obtur, name='obt')
    lathe([(30, 56.5), (232, 56.5), (236, 60), (245, 61)], M.anod, name='tail')
    for i in range(6):   # 折叠尾翼的缝（±3.5°：看得出是六片翼）
        a = i * 60.0 + 20
        lathe([(46, 56.5), (214, 56.5)], M.band_black, a0=a - 3.5, a1=a + 3.5, dr=0.2, name='slot')
    lathe([(245, 61), (440, 61), (480, 59.5), (520, 54), (560, 45), (590, 35), (612, 24), (618, 20)], body_m, name='body')
    band(252, 264, 61, body_m, lift=1.4)
    band(276, 288, 61, body_m, lift=1.4)
    lathe([(618, 20), (622, 19), (645, 15), (660, 10.5), (664, 9)], M.steel_dk, name='fuze')
    lathe([(664, 9), (668, 6.5), (671, 0)], M.black_paint, name='fz_tip')
    if txt:
        stencil(txt, 370, 61, 20, M.band_black)


@item('of26', fam='125', full=671)
def _():   # 3OF26：带引信 671；浅灰弹体，黑字「А-IX-2」「ОФ26」（图标版只写「ОФ26」）
    hefrag125(M.ru_grey, 'ОФ26')


@item('he125', fam='125', full=671)
def _():   # 99A 的 125 杀爆弹：外形照苏式（3OF26），颜色没查到（△）
    hefrag125(M.cn_olive)


@item('refleks', fam='125', full=695)
def _():   # 9M119「反射」：橄榄卡其弹体、黑色环带，前部黑色折叠鸭翼、尾部黑色折叠尾翼（收拢）；头罩深一些（乌克兰识别手册照片）
    lathe([(0, 0), (0, 50), (4, 58), (14, 60), (120, 60)], M.plastic_blk, name='rear')
    for i in range(4):
        a = i * 90.0 + 10
        sleeve(16, 118, 60, 63.4, a, a + 68, M.plastic_blk, name='tailfin')
    lathe([(120, 60), (124, 62.4), (455, 62.5)], M.missile, name='body')
    band(250, 262, 62.5, M.band_black)
    band(330, 338, 62.5, M.band_black)
    lathe([(455, 62.5), (500, 61), (545, 56), (590, 46), (630, 32), (665, 17), (688, 6), (695, 0)], M.missile_nose, name='nose')
    for i in range(4):   # 鸭翼（收拢）：长一点、厚一点（原来 1 倍下只剩两个点）
        a = i * 90.0 + 30
        sleeve(458, 520, 60.4, 64.6, a, a + 30, M.plastic_blk, name='canard')
    stencil('9М119', 395, 62.5, 20, M.band_black)


# ======== 100 毫米（D-10T：59 式 / 69-II 式）：整装弹，灰绿漆钢药筒
@item('br412d', fam='100', case=695, nose=1000)
def _():   # BR-412D 被帽穿甲弹：灰绿弹体、被帽外再套风帽（风帽和被帽、被帽和弹体两道接缝），黑字，不加色环（没找到彩照，按苏式通则，△）
    #   D-10T 是线膛炮：药筒口前面露出一道铜弹带；风帽短一点、圆一点（原来又长又素，缩小后读成一根锥子）
    case_100(M.ru_case)
    lathe([(688, 49.6), (698, 49.6)], M.ru_gg, name='b0')
    lathe([(698, 50.2), (712, 50.2)], M.copper, name='dband')
    lathe([(712, 49.6), (800, 49.6), (812, 48.8)], M.ru_gg, name='body')
    band(810, 814, 48.9, M.band_black, lift=0.1)
    lathe([(812, 48.8), (850, 46), (872, 42.5), (874, 41.6)], M.ru_gg, name='cap')
    band(871, 875, 41.8, M.band_black, lift=0.1)
    lathe([(874, 41.4), (900, 38), (930, 31), (955, 22.5), (975, 13.5), (990, 5.5), (997, 1.5), (1000, 0)], M.ru_gg, name='ws')
    stencil('БР-412Д', 750, 49.6, 16, M.band_black)


@item('of412', fam='100', case=695, nose=1035)
def _():   # OF-412 杀爆弹（NGIC）：灰绿钢弹体、药筒口前面一道铜弹带（原来画成深灰钢带）、定心部涂清漆（露钢）、卵形头、RGM 引信，黑字
    case_100(M.ru_case)
    lathe([(688, 49.6), (698, 49.6)], M.ru_gg, name='b0')
    lathe([(698, 50.2), (712, 50.2)], M.copper, name='dband')
    lathe([(712, 49.6), (748, 49.6)], M.ru_gg, name='b1')
    lathe([(748, 49.9), (762, 49.9)], M.steel_dk, name='bourrelet')
    lathe([(762, 49.6), (772, 49.6), (805, 47), (850, 40), (895, 29), (922, 21)], M.ru_gg, name='body')
    lathe([(922, 20.5), (926, 20), (960, 17), (1000, 12.5), (1028, 9.5), (1033, 8), (1035, 0)], M.alu, name='fuze')
    stencil('ОФ-412', 730, 49.6, 16, M.band_black)


@item('bk5m', fam='100', case=695, nose=1090)
def _():   # BK-5M 破甲弹：灰绿弹体、前锥接细长的引信头，黑字（照 BK16M / BK5 的样子，△）
    case_100(M.ru_case)
    lathe([(688, 49), (830, 49), (870, 37), (903, 21)], M.ru_gg, name='body')
    lathe([(902, 18.5), (1050, 12.5)], M.ru_gg, name='nose')
    lathe([(1050, 12.5), (1068, 12.5), (1082, 8.5), (1090, 0)], M.alu, name='fz')
    stencil('БК-5М', 760, 49, 16, M.band_black)


@item('apfsds69', fam='100', case=695, nose=1140)
def _():   # 69-II 式的 100 毫米尾翼稳定脱壳穿甲弹（照 3BM24 / 3UBM10：全长 1140），弹托灰绿、钨合金杆（颜色△）
    case_100(M.ru_case)
    prof = [(688, 49.5), (790, 49.5), (800, 46.5), (826, 25), (832, 16)]
    lathe(prof, M.ru_gg, name='sabot')
    seams(prof, (30.0, 150.0, 270.0), M.band_black, w=1.3)
    lathe([(704, 50.1), (716, 50.1)], M.alu, name='ring')
    lathe([(830, 10), (1095, 9.6)], M.wha, name='rod')
    tip(1095, 1140, 9.6, M.steel)


# ======== 152 毫米（M551 的 M81）：M409 多用途破甲弹，可燃药筒
@item('m409', fam='152', case=400, nose=733, dia=166)
def _():   # M409：土黄可燃药筒 + 钢底座，黑弹体（黄字）、前面探针 + 引信（按北约破甲弹通则，△）
    lathe([(0, 0), (0, 80), (2, 83), (14, 83), (16, 80)], M.stub, name='base')
    lathe([(16, 80), (380, 78), (392, 77), (400, 76.5), (400, 40)], M.tan_comb, name='comb')
    lathe([(392, 76.6), (400, 76.6), (400, 70)], M.seal, name='seal')
    heat_spike(400, 75.5, 515, 628, 12.5, 708, 733, M.black_paint, 152)
    stencil('M409', 455, 75.5, 16, M.yellow)


# ======== 二战坦克炮（用户 12-28 截三号 J 的弹药窗口「太卡通」：这十来门炮的弹一直没有图，窗口里退回线条小图标、动作栏整排退回剪影）
#   药筒按「口径 × 筒长」的公开尺寸（底缘半径、筒身后 / 前半径、肩起点、颈半径、颈起点、筒长）；弹形按弹种（被帽 + 风帽、尖头实心、次口径箭形 / 线轴形、卵形榴弹 + 引信）
#   涂装照各国当年的通则：德——穿甲黑弹体白弹尖、次口径全黑、高爆橄榄绿；美——穿甲黑底白字、高爆橄榄绿黄字；苏——灰绿、次口径红尖；日——黑弹体加白 / 黄色环
WW2 = {'45': (27.2, 25.4, 24.2, 270, 23.6, 284, 310), '50l60': (39.0, 36.3, 33.6, 318, 26.6, 352, 419), '57l18': (32.0, 30.0, 29.6, 100, 29.3, 106, 121),
       '75m3': (44.0, 41.2, 39.9, 318, 38.9, 326, 350), '75l48': (55.6, 50.4, 47.2, 372, 39.4, 424, 495), '75t3': (43.5, 41.4, 40.0, 380, 38.9, 392, 424),
       '76f34': (45.0, 42.6, 40.6, 346, 39.5, 360, 385), '88l56': (56.0, 52.3, 49.8, 462, 45.6, 494, 571), '90m3': (55.0, 52.6, 50.0, 500, 46.8, 528, 602)}


def ogv(x0, x1, r0, r1=0.0, p=1.9, q=0.92, n=16):
    """卵形头：底部和圆柱相切、到尖上收成锥（r1 = 尖上剩多粗：平头、接引信）"""
    return [(x0 + (x1 - x0) * i / n, r1 + (r0 - r1) * max(0.0, 1 - (i / n) ** p) ** q) for i in range(n + 1)]


def ww2(cal, mouth_m, r, body_m, band_m=None, bands=1):
    """药筒 + 筒口前面那一截弹体和弹带；返回弹带前沿的 x"""
    case_rim(*WW2[cal], mouth_m)
    c = WW2[cal][6]
    lathe([(c - 8, r - 0.5), (c + 3, r - 0.5)], body_m, name='seat')
    x = c + 3
    for i in range(bands):
        w = r * 0.24
        lathe([(x, r - 0.4), (x + 0.8, r + 0.8), (x + w - 0.8, r + 0.8), (x + w, r - 0.4)], band_m or M.copper, name='dband')
        lathe([(x + w, r - 0.4), (x + w + r * 0.16, r - 0.4)], body_m, name='gap')
        x += w + r * 0.16
    return x


def capped(x, r, cyl, cap, nose, m, tip_m=None, tip_f=0.3, blunt=0.9):
    """被帽穿甲弹：圆柱弹体 → 被帽（一道接缝）→ 薄风帽（又一道接缝）；tip_m 弹尖识别色涂多长（风帽的几成）"""
    lathe([(x, r - 0.4), (x + cyl, r - 0.4)], m, name='body')
    band(x + cyl - 1.2, x + cyl + 1.2, r - 0.5, M.band_black, lift=0.15)
    ce = x + cyl + cap
    lathe([(x + cyl, r - 0.4), (x + cyl + cap * 0.5, r * (1 + blunt) / 2), (ce, r * blunt)], m, name='cap')
    band(ce - 1.0, ce + 1.0, r * blunt, M.band_black, lift=0.15)
    ws = ogv(ce, nose, r * blunt, p=1.7, q=0.95)
    lathe(ws, m, name='ws')
    if tip_m:
        coat(ws, nose - (nose - ce) * tip_f, nose, tip_m, 0.25, name='tipc', n=14)


def hefrag(x, r, cyl, fz0, fz1, fr, m, fuze_m, ring=None):
    """榴弹：圆柱 → 长卵形头 → 引信（铝 / 钢，一圈滚花的台阶）"""
    lathe([(x, r - 0.4), (x + cyl * 0.86, r - 0.4)], m, name='body')
    lathe([(x + cyl * 0.86, r - 0.1), (x + cyl, r - 0.1)], M.steel_dk, name='bourrelet')
    lathe(ogv(x + cyl, fz0, r - 0.4, fr, p=1.75, q=1.0), m, name='ogive')
    L = fz1 - fz0
    lathe([(fz0, fr + 0.4), (fz0 + L * 0.16, fr + 0.2), (fz0 + L * 0.18, fr * 0.9), (fz0 + L * 0.7, fr * 0.6), (fz0 + L * 0.74, fr * 0.46), (fz1 - 1, fr * 0.36), (fz1, 0)], fuze_m, name='fuze')
    if ring:
        for x0, w, rm in ring:
            band(x0, x0 + w, r - 0.4, rm, lift=0.3)


def arrow(x, r, waist, wl, head, nose, m, tip_m=None, tip_f=0.3):
    """次口径弹（箭形）：后弹带 → 细腰 → 前面一圈导向凸缘 → 尖锥风帽"""
    lathe([(x, r - 0.4), (x + 4, waist + 2), (x + 6, waist), (x + wl, waist), (x + wl + 3, waist + 2)], m, name='waist')
    h0 = x + wl + 3
    lathe([(h0, waist + 1), (h0 + 2, r - 0.4), (h0 + head, r - 0.4)], m, name='flange')
    ws = ogv(h0 + head, nose, r - 0.4, p=1.35, q=1.0)
    lathe(ws, m, name='cone')
    if tip_m:
        coat(ws, nose - (nose - h0 - head) * tip_f, nose, tip_m, 0.25, name='tipc', n=14)


def spike57(x, r, m, x1, nose, fuze_m):
    """早期破甲弹：短圆柱 + 圆钝的卵形头 + 头部引信"""
    lathe([(x, r - 0.4), (x1, r - 0.4)], m, name='body')
    lathe(ogv(x1, nose - r * 0.55, r - 0.4, r * 0.34, p=2.1, q=1.0), m, name='head')
    lathe([(nose - r * 0.55, r * 0.36), (nose - r * 0.4, r * 0.35), (nose - r * 0.36, r * 0.26), (nose - 1, r * 0.16), (nose, 0)], M.steel_dk, name='fuze')


@item('pzgr39_50', fam='50l60', case=419, nose=571)
def _():   # 5 厘米 Pzgr.39：黑弹体、白弹尖
    x = ww2('50l60', M.brass, 25.0, M.black_paint)
    capped(x, 25.0, 50, 18, 571, M.black_paint, M.white, 0.34)


@item('sprgr38_50', fam='50l60', case=419, nose=588)
def _():   # 5 厘米 Sprgr.38：橄榄绿，AZ 39 引信（铝）
    x = ww2('50l60', M.brass, 25.0, M.de_green)
    hefrag(x, 25.0, 60, 558, 588, 10.0, M.de_green, M.alu)


@item('pzgr40_50', fam='50l60', case=419, nose=537)
def _():   # 5 厘米 Pzgr.40：钨芯，箭形，全黑
    x = ww2('50l60', M.brass, 25.0, M.black_paint)
    arrow(x, 25.0, 15.0, 26, 11, 537, M.black_paint)


@item('pzgr39_75', fam='75l48', case=495, nose=748)
def _():   # 7.5 厘米 KwK 40 的 Pzgr.39：钢药筒镀铜、软铁弹带
    x = ww2('75l48', M.brass_st, 37.5, M.black_paint, M.steel_dk)
    capped(x, 37.5, 84, 32, 748, M.black_paint, M.white, 0.32)


@item('sprgr34_75', fam='75l48', case=495, nose=779)
def _():   # Sprgr.34：橄榄绿，KlAZ 23 引信
    x = ww2('75l48', M.brass_st, 37.5, M.de_green, M.steel_dk)
    hefrag(x, 37.5, 118, 738, 779, 12.5, M.de_green, M.alu)


@item('pzgr40_75', fam='75l48', case=495, nose=700)
def _():   # Pzgr.40：钨芯次口径，全黑
    x = ww2('75l48', M.brass_st, 37.5, M.black_paint, M.steel_dk)
    arrow(x, 37.5, 25.0, 46, 20, 700, M.black_paint)


@item('pzgr39_88', fam='88l56', case=571, nose=873)
def _():   # 8.8 厘米 KwK 36 的 Pzgr.39：两道弹带
    x = ww2('88l56', M.brass, 44.0, M.black_paint, M.steel_dk, bands=2)
    capped(x, 44.0, 88, 38, 873, M.black_paint, M.white, 0.32)


@item('sprgr_88', fam='88l56', case=571, nose=932)
def _():   # Sprgr. L/4.5：橄榄绿，两道弹带，AZ 23/28
    x = ww2('88l56', M.brass, 44.0, M.de_green, M.steel_dk, bands=2)
    hefrag(x, 44.0, 142, 888, 932, 13.5, M.de_green, M.alu)


@item('pzgr40_88', fam='88l56', case=571, nose=826)
def _():   # Pzgr.40：钨芯，全黑
    x = ww2('88l56', M.brass, 44.0, M.black_paint, M.steel_dk)
    arrow(x, 44.0, 32.0, 62, 26, 826, M.black_paint)


@item('m61apcbc', fam='75m3', case=350, nose=634)
def _():   # M61 被帽风帽穿甲弹：黑底白字
    x = ww2('75m3', M.brass, 37.5, M.black_paint)
    capped(x, 37.5, 104, 34, 634, M.black_paint)
    stencil('M61', x + 52, 37.2, 14, M.white)


@item('m48he', fam='75m3', case=350, nose=662)
def _():   # M48 榴弹：橄榄绿黄字，M48 引信
    x = ww2('75m3', M.brass, 37.5, M.od)
    hefrag(x, 37.5, 146, 612, 662, 13.5, M.od, M.alu)
    stencil('75 HE', x + 60, 37.2, 14, M.yellow)


@item('m72ap', fam='75m3', case=350, nose=536)
def _():   # M72 实心穿甲弹：整块尖头，黑底白字
    x = ww2('75m3', M.brass, 37.5, M.black_paint)
    lathe([(x, 37.1), (x + 62, 37.1)] + ogv(x + 62, 536, 37.1, p=1.8, q=0.9)[1:], M.black_paint, name='body')
    stencil('M72', x + 34, 37.2, 14, M.white)


@item('m82apcbc', fam='90m3', case=602, nose=954)
def _():   # 90 毫米 M82：黑底白字
    x = ww2('90m3', M.brass, 45.0, M.black_paint)
    capped(x, 45.0, 140, 42, 954, M.black_paint)
    stencil('M82', x + 72, 44.7, 16, M.white)


@item('m71he', fam='90m3', case=602, nose=942)
def _():   # 90 毫米 M71 榴弹：橄榄绿黄字
    x = ww2('90m3', M.brass, 45.0, M.od)
    hefrag(x, 45.0, 152, 890, 942, 15.0, M.od, M.alu)
    stencil('90 HE', x + 74, 44.7, 16, M.yellow)


@item('m304hvap', fam='90m3', case=602, nose=925)
def _():   # 90 毫米 M304 高速穿甲弹：钢底座 + 铝弹体、长风帽（露铝）
    x = ww2('90m3', M.brass, 45.0, M.black_paint)
    lathe([(x, 44.6), (x + 96, 44.6), (x + 112, 43.5)], M.black_paint, name='body')
    band(x + 111, x + 113, 43.6, M.band_black, lift=0.1)
    lathe(ogv(x + 112, 925, 43.5, p=1.75, q=0.96), M.alu_matte, name='ws')
    stencil('HVAP', x + 48, 44.7, 16, M.white)


@item('br240', fam='45', case=310, nose=438)
def _():   # 45 毫米 БР-240：钝头弹芯 + 风帽，灰绿
    x = ww2('45', M.brass, 22.5, M.ru_dkgrey)
    capped(x, 22.5, 46, 14, 438, M.ru_dkgrey, blunt=0.93)


@item('o240', fam='45', case=310, nose=462)
def _():   # 45 毫米 О-240 杀爆弹：КТМ-1 引信
    x = ww2('45', M.brass, 22.5, M.ru_gg)
    hefrag(x, 22.5, 62, 434, 462, 9.5, M.ru_gg, M.steel_dk)


@item('br240p', fam='45', case=310, nose=404)
def _():   # 45 毫米 БР-240П：次口径，红尖
    x = ww2('45', M.brass, 22.5, M.ru_dkgrey)
    arrow(x, 22.5, 13.5, 22, 10, 404, M.ru_dkgrey, M.red_tip, 0.42)


@item('br350a', fam='76f34', case=385, nose=607)
def _():   # 76 毫米 БР-350А
    x = ww2('76f34', M.brass, 38.1, M.ru_dkgrey)
    capped(x, 38.1, 80, 22, 607, M.ru_dkgrey, blunt=0.92)
    stencil('БР-350', x + 42, 37.8, 14, M.band_black)


@item('of350m', fam='76f34', case=385, nose=648)
def _():   # 76 毫米 ОФ-350М 杀爆弹
    x = ww2('76f34', M.brass, 38.1, M.ru_gg)
    hefrag(x, 38.1, 112, 606, 648, 13.5, M.ru_gg, M.steel_dk)
    stencil('ОФ', x + 48, 37.8, 14, M.band_black)


@item('br350b', fam='76f34', case=385, nose=621)
def _():   # 76 毫米 БР-350Б：两道定位槽、风帽长一点
    x = ww2('76f34', M.brass, 38.1, M.ru_gg)
    capped(x, 38.1, 88, 22, 621, M.ru_gg, blunt=0.9)
    for g in (30, 42):
        band(x + g, x + g + 2.4, 37.7, M.band_black, lift=0.15)


@item('br350p', fam='76f34', case=385, nose=543)
def _():   # 76 毫米 БР-350П：线轴形次口径，红尖
    x = ww2('76f34', M.brass, 38.1, M.ru_dkgrey)
    arrow(x, 38.1, 22.0, 38, 16, 543, M.ru_dkgrey, M.red_tip, 0.42)


@item('t1aphe57', fam='57l18', case=121, nose=266)
def _():   # 九七式 57 毫米的一式彻甲弹：黑弹体，白、黄色环
    x = ww2('57l18', M.brass, 28.5, M.black_paint)
    lathe([(x, 28.1), (x + 56, 28.1)] + ogv(x + 56, 266, 28.1, p=1.8, q=0.85)[1:], M.black_paint, name='body')
    band(x + 16, x + 23, 28.1, M.band_white)
    band(x + 30, x + 37, 28.1, M.jp_yellow)


@item('t90he57', fam='57l18', case=121, nose=288)
def _():   # 九〇式榴弹：黑弹体，黄、白环，红色弹头环，八八式引信（黄铜）
    x = ww2('57l18', M.brass, 28.5, M.black_paint)
    hefrag(x, 28.5, 68, 256, 288, 10.5, M.black_paint, M.brass, ring=((x + 14, 7, M.band_white), (x + 28, 7, M.jp_yellow)))
    band(250, 256, 11.6, M.band_red)


@item('t3heat57', fam='57l18', case=121, nose=272)
def _():   # 三式破甲弹（△）
    x = ww2('57l18', M.brass, 28.5, M.black_paint)
    spike57(x, 28.5, M.black_paint, x + 72, 272, M.steel_dk)
    band(x + 20, x + 27, 28.1, M.jp_yellow)


@item('t1aphe75', fam='75t3', case=424, nose=628)
def _():   # 三式战车炮的一式彻甲弹
    x = ww2('75t3', M.brass, 37.5, M.black_paint)
    lathe([(x, 37.1), (x + 78, 37.1)] + ogv(x + 78, 628, 37.1, p=1.8, q=0.86)[1:], M.black_paint, name='body')
    band(x + 20, x + 29, 37.1, M.band_white)
    band(x + 38, x + 47, 37.1, M.jp_yellow)


@item('t90he75', fam='75t3', case=424, nose=712)
def _():   # 九〇式尖锐榴弹：细长
    x = ww2('75t3', M.brass, 37.5, M.black_paint)
    hefrag(x, 37.5, 104, 672, 712, 13.0, M.black_paint, M.brass, ring=((x + 20, 9, M.band_white), (x + 38, 9, M.jp_yellow)))
    band(664, 672, 14.4, M.band_red)


@item('t2heat75', fam='75t3', case=424, nose=646)
def _():   # 二式破甲弹（△）
    x = ww2('75t3', M.brass, 37.5, M.black_paint)
    spike57(x, 37.5, M.black_paint, x + 104, 646, M.steel_dk)
    band(x + 26, x + 35, 37.1, M.jp_yellow)


@item('hlgr38b', fam='75l48', case=495, nose=716)
def _():   # 7.5 厘米 Gr.38 HL/B 破甲弹：灰绿，圆钝头
    x = ww2('75l48', M.brass_st, 37.5, M.de_green, M.steel_dk)
    spike57(x, 37.5, M.de_green, x + 100, 716, M.alu)


@item('hlgr39', fam='88l56', case=571, nose=850)
def _():   # 8.8 厘米 Gr.39 HL 破甲弹
    x = ww2('88l56', M.brass, 44.0, M.de_green, M.steel_dk)
    spike57(x, 44.0, M.de_green, x + 128, 850, M.alu)


################################################################ 机枪、机炮
def prof_r(prof, x):
    """回转体轮廓（[(x, r), …]，x 递增）在 x 处的半径（同 lathe 一样按折线连）"""
    if x <= prof[0][0]:
        return prof[0][1]
    for (xa, ra), (xb, rb) in zip(prof, prof[1:]):
        if xa <= x <= xb:
            return ra if xb - xa < 1e-9 else ra + (rb - ra) * (x - xa) / (xb - xa)
    return prof[-1][1]


def coat(prof, x0, x1, m, dr, name='coat', n=10):
    """贴着回转体外形的一层漆（弹尖识别色、色环）：沿同一条轮廓取样，半径 + dr（11-27 美术审查：原来涂层外形自己写，比弹头还细，整个埋在弹头里）"""
    pts = [(x0 + (x1 - x0) * i / (n - 1), prof_r(prof, x0 + (x1 - x0) * i / (n - 1)) + dr) for i in range(n)]
    if x1 >= prof[-1][0] - 1e-6:   # 涂到弹尖：盖住尖
        pts[-1] = (x1 + dr, 0.0)
    lathe(pts, m, name=name)


def cartridge(spec, case_m, bullet_m, tip=None, proj=None):
    """枪弹 / 炮弹（无底缘瓶形药筒）：spec = (药筒长, 底缘半径, 筒身半径, 肩 x, 肩半径, 颈 x, 颈半径, 弹头半径, 全长)；
       tip = (弹尖色, 涂多长, [色环, 离尖多远起, 到多远]) ——曳光、穿甲燃烧弹的识别色"""
    cl, rim, body, sx, sr, nx, nr, br, oal = spec
    lathe([(0, 0), (0, rim - 0.3), (0.4, rim), (cl * 0.025, rim), (cl * 0.03, rim * 0.86), (cl * 0.065, rim * 0.86),
           (cl * 0.085, body), (sx, sr), (nx, nr), (cl, nr), (cl, br * 0.8)], case_m, name='case')
    L = oal - cl
    if proj:
        proj(cl, br, oal)
        return
    bp = [(cl - 2, br), (cl + L * 0.35, br), (cl + L * 0.55, br * 0.9), (cl + L * 0.75, br * 0.66), (cl + L * 0.92, br * 0.3), (oal, 0)]
    lathe(bp, bullet_m, name='bullet')
    if tip:
        coat(bp, oal - tip[1], oal, tip[0], 0.15, name='tipc')   # 弹头半径 + 0.15 毫米
        if len(tip) > 2:
            coat(bp, oal - tip[4], oal - tip[3], tip[2], 0.2, name='ring', n=4)   # 色环：弹头半径 + 0.2 毫米


def belt(n, pitch, tilt, build, loops=None):
    """弹链：n 发并排（沿 −Z 排开、一发挨一发不重叠：pitch = 药筒直径 × 1.08），整排绕弹轴倒 tilt 度（平放在桌上从斜前方看）；
       loops = (单数发的卡位 x 们, 双数发的卡位 x 们, 链节宽, 药筒半径)：窄的冲压薄钢链节，相邻两发错开卡位
       （一发卡前后两圈、下一发卡中间一圈，同 M13 / M9 那种可散弹链），两发之间一片窄连接片"""
    i0 = mark()
    for i in range(n):
        j = mark()
        build(i)
        if loops:
            xa, xb, w, r = loops
            for x in (xa if i % 2 == 0 else xb):
                lathe([(x - w / 2, r + 0.1), (x - w / 2 + 0.3, r + 0.5), (x + w / 2 - 0.3, r + 0.5), (x + w / 2, r + 0.1)], M.link, name='link')
            if i < n - 1:   # 连接片：两发之间的谷里一片窄薄钢片（不是实心方块）
                xm = xb[0]
                gap = pitch - 2 * r
                box((xm, -r * 0.72, -pitch / 2), (w * 0.7, 0.6, gap + r * 0.9), M.link, name='linkbar')
        xform(j, T(0, 0, -i * pitch))
    xform(i0, R(tilt, 'X'))


@item('coax', hmax=26)
def _():   # 7.62×51 NATO：M13 链节（3.5 毫米宽）、黄铜药筒、铜被甲弹头；四发 M80 普通弹配一发 M62 曳光弹（橙尖）——画中间一段三发
    spec = (51.2, 6.0, 5.97, 39.5, 5.75, 43.5, 4.4, 3.91, 71.1)
    tips = [None, (M.orange_tip, 7.0), None]
    belt(3, 5.97 * 2 * 1.08, 20, lambda i: cartridge(spec, M.brass, M.gilding, tips[i]), ((9.0, 31.0), (20.0,), 3.5, 5.97))


@item('hmg', hmax=26)
def _():   # 12.7×99（M2）：M9 链节（4 毫米宽）；四发 M8 穿甲燃烧弹（银尖）配一发 M20 穿甲燃烧曳光弹（红尖、银环）——画三发
    spec = (99.0, 10.2, 10.2, 76.0, 9.1, 82.0, 7.1, 6.5, 138.0)
    tips = [(M.alu, 13.0), (M.red_tip, 13.0, M.alu, 13.0, 18.0), (M.alu, 13.0)]
    belt(3, 10.2 * 2 * 1.08, 20, lambda i: cartridge(spec, M.brass, M.gilding, tips[i]), ((18.0, 60.0), (39.0,), 4.0, 10.2))


@item('kpvt', hmax=26)
def _():   # 14.5×114（KPVT）：灰绿漆钢药筒；四发 Б-32 穿甲燃烧弹（黑尖、红环）配一发 БЗТ-44 穿甲燃烧曳光弹（紫尖、红环）——画三发
    spec = (114.0, 13.4, 13.4, 88.0, 12.6, 98.0, 8.2, 7.45, 156.0)
    tips = [(M.band_black, 16.0, M.red_tip, 16.0, 22.0), (M.violet_tip, 16.0, M.red_tip, 16.0, 22.0), (M.band_black, 16.0, M.red_tip, 16.0, 22.0)]
    belt(3, 13.4 * 2 * 1.08, 20, lambda i: cartridge(spec, M.ru_case, M.gilding, tips[i]), ((20.0, 70.0), (45.0,), 4.0, 13.4))


def proj_he(m_body, m_fuze, band_m=None, ring_m=None):
    """机炮榴弹：弹带 + 弹体 + 头部引信"""
    def f(cl, br, oal):
        L = oal - cl
        lathe([(cl - 3, br * 0.97), (cl + L * 0.08, br * 0.97)], band_m or M.copper, name='band')
        lathe([(cl + L * 0.08, br), (cl + L * 0.5, br), (cl + L * 0.62, br * 0.92), (cl + L * 0.7, br * 0.78)], m_body, name='body')
        lathe([(cl + L * 0.7, br * 0.78), (cl + L * 0.84, br * 0.56), (cl + L * 0.95, br * 0.34), (oal - 0.5, br * 0.2), (oal, 0)], m_fuze, name='fuze')
        if ring_m:
            band(cl + L * 0.4, cl + L * 0.46, br, ring_m)
    return f


def proj_ap(m_body, m_tip):
    """机炮穿甲弹：弹带 + 弹体 + 黑 / 红弹尖"""
    def f(cl, br, oal):
        L = oal - cl
        lathe([(cl - 3, br * 0.97), (cl + L * 0.1, br * 0.97)], M.copper, name='band')
        lathe([(cl + L * 0.1, br), (cl + L * 0.45, br), (cl + L * 0.62, br * 0.88)], m_body, name='body')
        lathe([(cl + L * 0.62, br * 0.88), (cl + L * 0.82, br * 0.58), (cl + L * 0.95, br * 0.24), (oal, 0)], m_tip, name='tipc')
    return f


def proj_apds(m_sabot, m_core):
    """机炮脱壳穿甲弹：塑料 / 铝弹托 + 露出的钨芯尖"""
    def f(cl, br, oal):
        L = oal - cl
        lathe([(cl - 3, br), (cl + L * 0.42, br), (cl + L * 0.5, br * 0.7), (cl + L * 0.54, br * 0.45)], m_sabot, name='sabot')
        lathe([(cl + L * 0.53, br * 0.42), (cl + L * 0.8, br * 0.38), (cl + L * 0.95, br * 0.16), (oal, 0)], m_core, name='core')
    return f


def ac_pair(spec, case_m, projs):
    """机炮弹：两发并排、不重叠（原来两三发上下叠三分之一，缩小后像一发很粗的弹）——同弹链一样 pitch = 药筒直径 × 1.08、倒 20°"""
    belt(len(projs), spec[1] * 2 * 1.08, 20, lambda i: cartridge(spec, case_m, None, proj=projs[i]))


@item('ac25', hmax=24)
def _():   # 25×137（87 式的 KBA）：钢药筒；脱壳穿甲曳光（黑弹托）+ 榴弹（黄弹体）
    spec = (137.0, 21.6, 21.6, 105.0, 18.9, 112.0, 13.4, 12.5, 223.0)
    ac_pair(spec, M.us_case, [proj_apds(M.black_sabot, M.wha), proj_he(M.yellow_body, M.steel_dk)])


@item('ac30', hmax=24)
def _():   # 30×165（2A42 / 2A38）：灰绿漆钢药筒；3UOF8 杀爆燃烧（引信 + 灰绿弹体）、3UBR6 穿甲曳光（黑尖）
    spec = (165.0, 21.8, 21.8, 128.0, 19.5, 140.0, 15.3, 15.0, 285.0)
    ac_pair(spec, M.ru_case, [proj_he(M.ru_gg, M.steel_dk, ring_m=M.band_red), proj_ap(M.ru_gg, M.black_paint)])


@item('ac35', hmax=24)
def _():   # 35×228（猎豹的厄利空）：黄铜药筒；榴弹（黄弹体、引信）
    spec = (228.0, 30.5, 30.5, 175.0, 28.0, 190.0, 19.0, 17.5, 387.0)
    ac_pair(spec, M.brass, [proj_he(M.yellow_body, M.steel_dk), proj_he(M.yellow_body, M.steel_dk)])


@item('vulcan', hmax=24)
def _():   # 20×102（M61）：黄铜药筒；M56 杀爆燃烧（黄弹体、红尖）——两发
    spec = (102.0, 14.8, 14.8, 76.0, 13.4, 86.0, 10.5, 10.0, 168.0)
    ac_pair(spec, M.brass, [proj_he(M.yellow_body, M.red_tip)] * 2)


@item('gau8', hmax=24)
def _():   # 30×173（GAU-8）：铝合金药筒（平整的哑光银灰，原来像生锈的镀锌铁皮）；PGU-14 贫铀穿甲燃烧（黑弹体红尖）、PGU-13 杀爆燃烧（黄弹体）
    spec = (173.0, 22.5, 22.5, 150.0, 20.5, 160.0, 15.8, 15.0, 290.0)
    ac_pair(spec, M.alu_matte, [proj_ap(M.black_paint, M.red_tip), proj_he(M.yellow_body, M.steel_dk)])


################################################################ 低压炮、导弹、火箭、榴弹
@item('gun100')
def _():   # BMP-3 的 2A70：3UOF17（3OF32 杀爆弹 + 短钢药筒，带药筒约 530，乌克兰识别手册照片）；灰漆带一点光泽（原来灰白像瓷器）
    lathe([(0, 0), (0, 54), (1.5, 56), (9, 56), (10, 52), (150, 51), (158, 50.5), (158, 40)], M.ru_case, name='case')
    lathe([(150, 50), (330, 50), (360, 48), (400, 38), (430, 24), (440, 18)], M.ru_grey2, name='body')
    band(160, 172, 50, M.copper, lift=0.6)
    lathe([(440, 18), (446, 17), (500, 11), (522, 8), (530, 0)], M.steel_dk, name='fuze')
    stencil('ОФ32', 270, 50, 16, M.band_black)


@item('gun73', vis=460)
def _():   # BMP-1 的 2A28：PG-15V 火箭增程破甲弹——尖头压电引信、73 毫米战斗部、细一些的火箭发动机、折叠尾翼、后面的发射药；只画前段（460）
    lathe([(0, 0), (0, 34), (2, 36), (150, 36), (158, 30)], M.missile, name='charge')
    lathe([(150, 18), (240, 18)], M.steel_dk, name='nozzle')
    for i in range(6):
        a = i * 60.0 + 15
        sleeve(160, 250, 24, 29, a, a + 40, M.steel_dk, name='fin')
    lathe([(238, 24), (250, 30), (480, 30), (500, 35)], M.mgreen, name='motor')
    lathe([(500, 36.5), (650, 36.5), (690, 32), (730, 22), (760, 11)], M.mgreen, name='war')
    lathe([(758, 11), (800, 6), (820, 0)], M.steel_dk, name='fz')
    stencil('ПГ-15В', 590, 36.5, 14, M.band_black)


@item('malyutka')
def _():   # 9M14「婴儿」：橄榄绿弹体、尖锥战斗部、尾部四片大后掠翼（BMP-1 炮上导轨装着的样子：翼张开）；分段处的接缝线（原来通体平涂像塑料模型）
    lathe([(0, 0), (0, 48), (10, 60), (40, 62), (520, 62)], M.mgreen, name='body')
    lathe([(520, 62), (560, 60), (700, 40), (820, 15), (860, 0)], M.mgreen, name='war')
    lathe([(0, 0), (0, 20), (-12, 16), (-12, 0)], M.steel_dk, name='tracer')
    for x in (236, 330, 519):   # 发动机 / 控制舱 / 战斗部的接缝
        band(x, x + 2.5, 62, M.band_black, lift=0.15)
    band(640, 642.5, 48.5, M.band_black, lift=0.15)
    fins(4, [(40, 60), (230, 60), (185, 196), (110, 196)], 3, M.mgreen, rot0=45)
    stencil('9М14', 420, 62, 28, M.band_black)


@item('konkurs', vis=700)
def _():   # 9M113「竞技」：橄榄绿弹体（135 毫米），尾部折叠翼，前面钝圆头（原来尖头，像防空导弹）；只画前段（700）
    lathe([(0, 0), (0, 58), (12, 67.5), (900, 67.5), (990, 64), (1060, 55), (1110, 42), (1140, 28), (1157, 14), (1165, 0)], M.mgreen, name='body')
    for i in range(4):
        a = i * 90.0 + 15
        sleeve(30, 260, 67.5, 70.5, a, a + 55, M.mgreen, name='wing')
    band(700, 712, 67.5, M.band_black)
    stencil('9М113', 820, 67.5, 21, M.band_black)


@item('kornet', vis=650)
def _():   # 9M133「短号」：152 毫米，前面串联战斗部的细探针，折叠翼；只画前段（650）
    lathe([(0, 0), (0, 70), (12, 76), (860, 76), (900, 70), (960, 50), (980, 30)], M.mgreen, name='body')
    lathe([(978, 16), (1120, 14)], M.steel_dk, name='probe')
    lathe([(1120, 22), (1126, 26), (1170, 26), (1190, 16), (1210, 0)], M.mgreen, name='pre')
    for i in range(4):
        a = i * 90.0 + 15
        sleeve(30, 300, 76, 79, a, a + 55, M.mgreen, name='wing')
    stencil('9М133', 720, 76, 20, M.band_black)


@item('tow2', vis=700)
def _():   # BGM-71 陶式 2：152 毫米橄榄绿弹体、伸出的长探针，中段折叠翼，黄环（含高爆）；只画前段（700：字在渐隐里，不写）
    lathe([(0, 0), (0, 70), (10, 76), (980, 76), (1010, 70), (1040, 56), (1060, 30)], M.od, name='body')
    band(900, 925, 76, M.yellow)
    lathe([(1058, 22), (1480, 20)], M.od, name='probe')
    lathe([(1480, 20), (1490, 24), (1515, 24), (1525, 14), (1530, 0)], M.steel_dk, name='probetip')
    for i in range(4):
        a = i * 90.0 + 15
        sleeve(520, 760, 76, 79, a, a + 50, M.od, name='wing')


@item('hf114l', vis=700)
def _():   # AGM-114L「长弓地狱火」（12-11 第七十七包：M-SHORAD 车上的）：178 毫米橄榄绿弹体、前面毫米波雷达导引头的钝圆浅色头罩，
    #   头罩后面四片小三角翼（翼展 330）、战斗部那段黄环（含高爆）；只画前段（700：发动机那段的棕环在渐隐外面，不画）
    rd = mat('Radome', oc('radome', (186, 184, 172)), rough=0.62, noise=0.015)   # 头罩：浅灰白的复合材料（实物照片），压一档：不当整排最亮的一块
    lathe([(0, 0), (0, 84), (6, 89), (1516, 89)], M.od, name='body')
    lathe([(1516, 89), (1560, 88), (1615, 83), (1670, 71), (1712, 54), (1738, 35), (1753, 17), (1758, 0)], rd, name='radome')
    band(1512, 1516, 89, M.band_black, lift=0.15)   # 头罩和弹体的接缝
    for x in (1230, 1372):                            # 导引舱 / 战斗部 / 控制舱的接缝
        band(x, x + 2.5, 89, M.band_black, lift=0.15)
    band(1150, 1176, 89, M.yellow)
    fins(4, [(1250, 88), (1352, 88), (1346, 164), (1322, 164)], 3, M.od, rot0=45)


@item('s57e6', vis=650)
def _():   # 57E6（铠甲）：两级——粗的助推器 + 细长的飞行级（「标枪」），飞行级前面四片小鸭翼，只画前段（650）
    lathe([(0, 0), (0, 45), (1400, 45), (1440, 38)], M.mgreen, name='boost')
    lathe([(1430, 38), (2900, 38), (3000, 34), (3100, 20), (3160, 0)], M.mgreen, name='dart')
    fins(4, [(2560, 37), (2640, 37), (2660, 70), (2620, 70)], 2.5, M.mgreen, rot0=45)
    band(2580, 2584, 38, M.band_black, lift=0.15)   # 舵机舱的接缝


@item('s9m31', vis=650)
def _():   # 9M31「箭-1」：120 毫米，头部红外导引头的玻璃头罩、前面四片鸭翼，只画前段（650）
    lathe([(0, 0), (0, 60), (1650, 60), (1720, 52), (1770, 38), (1790, 26)], M.mgreen, name='body')
    lathe([(1789, 26), (1796, 20), (1801, 10), (1803, 0)], M.coated, name='dome')
    fins(4, [(1480, 59), (1600, 59), (1620, 120), (1560, 120)], 3, M.mgreen, rot0=45)
    band(1300, 1320, 60, M.band_black)


@item('how155')
def _():   # 155 毫米 M795 榴弹：橄榄绿弹体黄字（含高爆）、铜弹带、M739 引信（铝）
    lathe([(0, 0), (0, 64), (40, 74), (80, 77.5)], M.od, name='base')
    lathe([(80, 78.3), (110, 78.3)], M.copper, name='band')
    lathe([(110, 77.5), (480, 77.5), (560, 72), (640, 58), (700, 42), (728, 33)], M.od, name='body')
    lathe([(728, 33), (732, 32), (800, 22), (850, 12), (870, 6), (872, 0)], M.alu, name='fuze')
    stencil('M795', 360, 77.5, 26, M.yellow)


@item('mlrs', vis=1000)
def _():   # M26 火箭弹（227 毫米）：橄榄绿，前面锥形头、引信，黄字；只画前段
    lathe([(0, 0), (0, 113.5), (3400, 113.5), (3600, 100), (3800, 60), (3900, 22)], M.od, name='body')
    lathe([(3898, 22), (3930, 12), (3937, 0)], M.alu, name='fz')
    band(3200, 3240, 113.5, M.yellow)
    stencil('M26', 3320, 113.5, 30, M.yellow)


################################################################ 工具格（烟幕、维修、灭火、望远镜、火炮支援、侦察）
#   六件一个机位（render：偏航 30°、俯 20°，正交），都按自然的样子摆、不斜放（11-27 美术审查：原来有正侧面、有俯视斜放、有 3/4，像剪贴画）
@item('smoke', kind='tool')
def _():   # 车载发烟榴弹（照 76 毫米 M76 这一类）：橄榄绿弹体、浅绿环（发烟）、黑色塑料底座、圆顶头
    lathe([(0, 0), (0, 30), (2, 33), (18, 33), (20, 31)], M.plastic_blk, name='base')
    lathe([(20, 32.5), (150, 32.5), (160, 31), (172, 26), (182, 17), (188, 7), (190, 0)], M.od, name='body')
    band(40, 64, 32.5, M.lt_green)


@item('fix', kind='tool')
def _():   # 维修：一把开口 + 梅花两用扳手——哑光锻钢、柄中间一段橄榄绿浸塑（原来亮镀铬、斜放）；扳手面对着镜头，
    #   在自己的平面里转 −28°（开口朝右上：第二轮复审——横放的 720p 下是一根两头带疙瘩的细杆，像哑铃）；柄高 19 → 24、两头大两成
    i0 = mark()
    sleeve(-4.5, 4.5, 13.2, 28.8, 42, 318, M.forged, name='head')   # 开口头：C 形，口朝右
    xform(i0, T(92, 0, 0) @ R(90, 'Z'))
    i0 = mark()
    sleeve(-4.75, 4.75, 13.8, 25.2, 0, 360, M.forged, name='ring')  # 梅花头：一圈
    xform(i0, T(-92, 0, 0) @ R(90, 'Z'))
    box((0, 0, 0), (152, 8, 24), M.forged, bevel=2.6, name='handle')
    box((0, 0, 0), (92, 10.4, 26.4), M.grip_od, bevel=4.0, name='grip')
    xform(0, R(of('fixrot', -28), 'Y'))


@item('ext', kind='tool')
def _():   # 灭火器：暗红钢瓶（原来正红）、黑色阀头和压把、黑软管、白标签上黑字；平放（阀头朝右）
    lathe([(0, 0), (0, 40), (6, 48), (20, 50), (280, 50), (300, 46), (315, 36), (322, 24), (325, 18)], M.red_paint, name='body')
    lathe([(325, 16), (345, 16)], M.chrome, name='neck')
    box((368, 0, 4), (46, 30, 34), M.plastic_blk, bevel=4, name='valve')
    box((360, 0, 30), (90, 10, 6), M.chrome, rot=(0, 8, 0), bevel=1.5, name='lever')
    box((370, 0, -18), (60, 10, 6), M.chrome, rot=(0, -4, 0), bevel=1.5, name='grip')
    lathe([(110, 50.3), (230, 50.3)], M.label, a0=-35, a1=75, name='label')   # 标签对着镜头（俯 20°）
    stencil('CO2', 170, 50.4, 30, M.band_black)
    tube([(392, 0, 4), (420, -4, -6), (420, -30, -48), (300, -56, -46), (200, -56, -40)], 7, M.rubber, name='hose')


@item('bino', kind='tool')
def _():   # 车长望远镜（照军用 7×50 双筒）：橄榄色橡胶包覆、带一点紫色镀膜反光的物镜、目镜罩、中间铰链；平放（两筒左右并排、物镜朝右）
    for y in (-37, 37):
        i0 = mark()
        lathe([(-74, 0), (-74, 15), (-70, 18.5), (-52, 18.5), (-50, 15), (-40, 15)], M.rubber, name='eye')
        box((-6, 0, 0), (70, 50, 46), M.rubber_od, bevel=10, name='prism')
        lathe([(26, 27), (30, 29.5), (100, 29.5), (106, 31), (112, 31), (112, 26)], M.rubber_od, name='obj')
        lathe([(110, 0), (110, 26.5), (112.3, 26.5), (113, 18), (113.4, 0)], M.coated, name='lens')
        xform(i0, T(0, y, 0))
    cyl((-10, 0, 0), 9, 96, M.plastic_blk, axis='X', name='hinge')
    box((-46, 0, 0), (12, 50, 14), M.plastic_blk, bevel=2, name='bridge')


@item('arty', kind='tool')
def _():   # 火炮支援：野战电台话筒（照 H-250 这一类）——弯手柄、两头朝下的听筒 / 话筒、背上的按讲键、卷线（细一点、螺距大一点）；
    #   经典的侧面轮廓（第二轮复审：原来侧躺、口朝镜头，720p 下是「黑圆片 + 弯管」，像烟斗、吹风机）；黑塑料比别处亮一档（Handset）
    tube([(-92, 0, -6), (-50, 0, 8), (0, 0, 12), (50, 0, 8), (92, 0, -6)], 15, M.handset, name='handle')
    for (x, r0, r1, ang) in ((-96, 24, 33, -18), (96, 20, 27, 18)):   # 听筒（大）、话筒（小）：口朝下
        i0 = mark()
        lathe([(0, 0), (0, r0), (24, r1), (28, r1 - 1), (28, 0)], M.handset, name='cup')
        lathe([(28.2, 0), (28.2, r1 - 6)], M.rubber, name='grille')
        xform(i0, T(x, 0, -6) @ R(ang, 'Y') @ R(90, 'Y'))
    box((0, 0, 24), (64, 16, 8), M.rubber, bevel=3, name='ptt')
    pts = []
    for i in range(80):   # 卷线：从听筒那头往下盘（4 圈，原来 6 圈像一叠硬币）
        t = i / 79.0
        a = t * 2 * math.pi * 4
        pts.append((-118 - t * 36, 6.5 * math.cos(a), -20 - t * 54 + 6.5 * math.sin(a)))
    tube([(-104, 0, -12), (-116, 0, -18)] + pts, 1.4, M.rubber, name='cord')
    if of('artyrot', 0) != 0:
        xform(0, R(of('artyrot', 0), 'X'))


@item('scout', kind='tool')
def _():   # 侦察：手持激光测距仪（单筒）——橄榄色机身、物镜和激光发射窗、目镜橡胶罩、按键；平放（镜头朝右）
    box((0, 0, 0), (150, 58, 62), M.rubber_od, bevel=12, name='body')
    i0 = mark()
    lathe([(70, 0), (70, 24), (92, 24), (94, 22)], M.plastic_blk, name='objring')
    lathe([(92, 0), (92, 21), (94.3, 21), (95, 14), (95.4, 0)], M.coated, name='lens')
    xform(i0, T(0, 0, -6))
    i0 = mark()
    lathe([(70, 0), (70, 10), (84, 10), (85, 9)], M.plastic_blk, name='laser')
    lens(85, 8.5)
    xform(i0, T(0, 0, 22))
    lathe([(-110, 0), (-110, 17), (-106, 20), (-88, 20), (-86, 16), (-74, 16)], M.rubber, name='eye')
    for x in (-30, 0):
        cyl((x, 0, 33), 6, 6, M.plastic_blk, axis='Z', bevel=1, name='btn')


################################################################ 摆相机、渲染
def cam_basis():
    """相机的右、上、前（看的方向）：从 −Y 看向 +Y，绕 Z 偏 yaw（往 +X 那边绕：弹头 / 镜头那头朝镜头）、往下俯 elev"""
    e, y = CAM['elev'], CAM['yaw']
    fwd = Vector((-math.sin(y) * math.cos(e), math.cos(y) * math.cos(e), -math.sin(e)))
    right = Vector((math.cos(y), math.sin(y), 0.0))
    up = right.cross(fwd)
    return right, up, fwd


def verts_world():
    for ob in bpy.context.scene.objects:
        if ob.type != 'MESH':
            continue
        mw = ob.matrix_world
        for v in ob.data.vertices:
            yield mw @ v.co


def screen_box():
    """画面上的范围（毫米）：u 横（往右）、v 竖（往上）"""
    right, up, _ = cam_basis()
    us, vs = [], []
    for p in verts_world():
        us.append(p.dot(right) / MM)
        vs.append(p.dot(up) / MM)
    return min(us), max(us), min(vs), max(vs)


def metal_objects():
    """金属件（材质 Metallic ≥ 0.5）：金属补光只照它们（Light Linking）"""
    out = []
    for ob in bpy.context.scene.objects:
        if ob.type != 'MESH' or not ob.data.materials:
            continue
        m = ob.data.materials[0]
        p = m.node_tree.nodes.get('Principled BSDF') if (m and m.use_nodes) else None
        if p is not None and p.inputs['Metallic'].default_value >= 0.5:
            out.append(ob)
    return out


def lights(center, span, metals=()):
    """主光：大柔光箱左上（镜头这一侧）；补光：右前三成；轮廓光：后上方，主光的六成（强了金属上全是火花点、黑件上沿一道亮线）——都跟着相机转。
       原来还有一盏下后方的轮廓光（轮廓光的 35%）：第二轮复审——它和环境的下光条在每发弹的下沿掠射出一道亮边，
       缩小后整排读成「每发弹被一圈浅色细线包住」（描边）；去掉（rimlow= 还能试）。
       金属补光：前下方一大块柔光（主光的 15%），Light Linking 只照金属件——黄铜、钢药筒、铝的下半截有东西可反射，
       不再是「顶上白、下半截黑」；灯在镜头这一侧，亮的是下半截的正面，轮廓边不亮"""
    right, up, fwd = cam_basis()

    def area(name, off, energy, size):
        l = bpy.data.lights.new(name, 'AREA')
        l.energy = energy
        l.shape = 'RECTANGLE'
        l.size = size
        l.size_y = size * 0.6
        ob = bpy.data.objects.new(name, l)
        loc = center + (right * off[0] + up * off[1] + fwd * off[2]) * s
        ob.location = loc
        bpy.context.scene.collection.objects.link(ob)
        d = center - loc
        ob.rotation_euler = d.to_track_quat('-Z', 'Y').to_euler()
        return ob
    s = max(span, 0.3)
    k = s * s
    E = of('exp', 1.0)
    key = of('key', 48)
    rim = of('rim', 29)   # 主光的六成（规范 60～80%；原来 45 ≈ 94%：黑件、钢药筒上沿一道亮线，第二轮复审要 ≤ +70）
    area('Key', (-0.9, 1.0, -1.1), key * k * E, 1.1 * s)
    area('Fill', (1.2, -0.1, -1.0), 17 * k * E, 1.0 * s)
    area('Rim', (0.2, 0.9, 0.9), rim * k * E, 0.9 * s)
    if of('rimlow', 0.0) > 0:
        area('RimLow', (0.2, -0.9, 0.9), rim * of('rimlow', 0.0) * k * E, 0.9 * s)
    mf = of('mfill', 0.15)
    if mf > 0 and metals:
        coll = bpy.data.collections.new('Metals')
        for ob in metals:
            coll.objects.link(ob)
        lf = area('MetalFill', (of('mfx', 0.1), of('mfy', -1.0), of('mfz', -1.2)), key * mf * k * E, 1.4 * s)
        lf.light_linking.receiver_collection = coll


def render(name, it, fam_k):
    CAM.clear()
    CAM.update(CAM_TOOL if it['kind'] == 'tool' else CAM_AMMO)
    CUR['k'] = fam_k.get(it['fam']) if it['fam'] else None
    s = reset(it['kind'])
    init_mats()
    it['fn']()
    W, H = IMG[it['kind']]
    right, up, fwd = cam_basis()
    u0, u1, v0, v1 = screen_box()
    meta = dict(name=name, kind=it['kind'], w=W, h=H, ss=SS, fam=it['fam'], extra=it['extra'])
    if it['fam'] and it['fam'] in fam_k:   # 同一口径一个比例：最靠右的那一点压在 x = 90、弹轴压在图的竖直正中
        k = fam_k[it['fam']]   # 1 倍像素每毫米（画面上的）
        if it['noscale']:      # 比定比例的那发还长（3BM60）：按口径比例放不下就自己缩一点，整发塞进框（裸弹丸的尾翼不能切）
            k = min(k, (NOSE_PX - LEFT_PX_FULL) / max(u1 - u0, 1))
        # 右边对齐按画面上最靠右的那一点：尖头就是弹尖；平头（M1028 的霰弹罐）偏了 10° 以后圆盘远侧那一圈还要往右 r·sin10°
        #   （原来按弹轴上的弹尖算，M1028 的右边到了 x = 91.7，别的都是 90）
        uc = u1 - (NOSE_PX - W / 2) / k
        vc = 0.0
        meta['cut'] = u0 < uc - W / 2 / k + 0.5 / k
    elif it['vis']:   # 太长的：只画前面 vis 毫米（同药筒那样往左伸出去、渐隐），弹尖压在 x = 90
        k = min((NOSE_PX - LEFT_PX) / (it['vis'] * math.cos(CAM['yaw'])), (H - 6) / max(v1 - v0, 1))
        uc = u1 - (NOSE_PX - W / 2) / k
        vc = (v0 + v1) / 2
        meta['cut'] = u0 < uc - W / 2 / k + 0.5 / k
    elif it['kind'] == 'ammo':   # 弹链、机炮弹、低压炮弹……按框塞满：右边也压在 x = 90（整排右边一条线）；弹链、机炮弹最高 hmax
        k = min((NOSE_PX - LEFT_PX) / max(u1 - u0, 1), min(H - 6, it['hmax'] or 99) / max(v1 - v0, 1))
        uc = u1 - (NOSE_PX - W / 2) / k
        vc = (v0 + v1) / 2
        meta['cut'] = False
    else:   # 工具：居中，高不超过 TOOL_H（比弹种图小一号）
        k = min((W - 6) / max(u1 - u0, 1), TOOL_H / max(v1 - v0, 1))
        uc = (u0 + u1) / 2
        vc = (v0 + v1) / 2
        meta['cut'] = False
    meta['k'] = round(k, 5)
    meta['px_w'] = round((u1 - u0) * k, 1)
    meta['px_h'] = round((v1 - v0) * k, 1)
    span = (W / k) * MM
    cam = bpy.data.cameras.new('Cam')
    cam.type = 'ORTHO'
    cam.ortho_scale = span
    cam.clip_start = 0.001
    cam.clip_end = 100
    co = bpy.data.objects.new('Cam', cam)
    bpy.context.scene.collection.objects.link(co)
    s.camera = co
    D = 5.0
    center = right * (uc * MM) + up * (vc * MM)
    co.location = center - fwd * D
    rot = Matrix((right, up, -fwd)).transposed()   # 相机朝自己的 −Z 看、+Y 朝上
    co.matrix_world = Matrix.Translation(co.location) @ rot.to_4x4()
    lo_span = max((u1 - u0) * MM, span)
    lights(center, lo_span, metal_objects())
    s.render.resolution_x = W * SS
    s.render.resolution_y = H * SS
    s.render.resolution_percentage = 100
    s.render.filepath = os.path.join(OUT, name + '.png')
    bpy.ops.render.render(write_still=True)
    # 有模板字的再出一张不带字的（ss1 倍）：1 倍那套图用它——1 倍下字高只有 2.5 像素，缩成 1 像素的竖点（M900 上一个白点、竞技上一抹深色）
    txt = [ob for ob in s.objects if ob.name.startswith('Txt')]
    meta['nt'] = bool(txt) and SS1 > 0
    if meta['nt']:
        for ob in txt:
            ob.hide_render = True
        s.render.resolution_x = W * SS1
        s.render.resolution_y = H * SS1
        s.render.filepath = os.path.join(OUT, name + '_nt.png')
        bpy.ops.render.render(write_still=True)
    return meta


def fam_scales():
    """每个口径：86 像素 ÷ 最长可见段（带药筒：露出的弹丸 + 0.15 倍药筒长；不带药筒的 125 分装弹：整发，从 x = 1 画起 → 89 像素）
       （11-27 美术审查：原来 0.25 倍药筒，120 的药筒白雾占了三成）；画面上的长度再乘 cos(偏航)"""
    best, fat, full = {}, {}, {}
    for nm, it in ITEMS.items():
        if not it['fam'] or it['noscale'] or it['extra']:
            continue
        if it['case'] is not None:
            vis = (it['nose'] - it['case']) + 0.15 * it['case']
        else:
            vis = it['full'] if it['full'] is not None else it['nose']
            full[it['fam']] = True
        best[it['fam']] = max(best.get(it['fam'], 0), vis)
        if it.get('dia'):
            fat[it['fam']] = max(fat.get(it['fam'], 0), it['dia'])
    cy, sy = math.cos(CAM_AMMO['yaw']), math.sin(CAM_AMMO['yaw'])
    out = {}
    for f, v in best.items():
        px = NOSE_PX - (LEFT_PX_FULL if full.get(f) else LEFT_PX)
        # 整发画的（125）：偏航以后尾端那圈（半径约 63）也往左多出 r·sin(偏航)，算进去（不然最长那发尾巴压出图外、被当成要渐隐）
        u = v * cy + (63.0 * sy if full.get(f) else 0.0)
        out[f] = min(px / u, 30.0 / fat[f] if f in fat else 1e9)   # 竖着也要放得下：最粗的地方不超过 30 像素（1 倍）
    return out


def main():
    fk = fam_scales()
    metaf = os.path.join(OUT, 'meta.json')
    meta = json.load(open(metaf)) if os.path.exists(metaf) else {}
    for nm, it in ITEMS.items():
        if (ONLY and nm not in ONLY) or (it['extra'] and not ONLY):   # 装填形态那几张：点名才渲
            continue
        meta[nm] = render(nm, it, fk)
        print('AMMOPIC', nm, json.dumps(meta[nm]))
        json.dump(meta, open(metaf, 'w'), indent=1, sort_keys=True)
    print('AMMOPIC 口径比例（1 倍像素 / 毫米）：', json.dumps({f: round(v, 4) for f, v in fk.items()}))


main()
