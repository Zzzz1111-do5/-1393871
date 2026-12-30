"""把生产线上那一枚（漆面、红圈、铜环本色、旋上去的弹尖）存成一个小文件，跟拍那段直接拿来用；尾巴上多一点曳光的光"""
import sys; sys.argv = ["x"]; from make import *; from mats import NT
sc = reset(64, 64, 1, 2, .02)
class K: cu = mat("copper", (.86, .36, .17), .22, 1.0, tile=6.0, wear=.0)
pm = mat("shellp", (0.040, 0.052, 0.030), 0.40, 0.0, wear=.45, coat=.25, text=stencil()); me = Make.finished(K, pm, 128); o = ob("shell", me)
em = bpy.data.materials.new("trc"); T, b, out = fresh(em); e = T.n("ShaderNodeEmission"); e.inputs[0].default_value = (1.0, .42, .12, 1); e.inputs[1].default_value = 26; T.L(e.outputs[0], out.inputs[0]); g = ob("trc", turn("trc", [(-.002, 0), (-.002, .024), (.004, .026), (.004, 0)], 32), em)
dk = mat("burnt", (.020, .018, .016), .55, .8, wear=.5); r = np.random.RandomState(5); n = 22; bm = bmesh.new(); A = np.linspace(0, 2*math.pi, n, endpoint=False)      # 弹孔：一圈翻起来的铁皮
R0 = [bm.verts.new((.052*(1+.10*r.randn())*math.cos(a), .012, .052*(1+.10*r.randn())*math.sin(a))) for a in A]; R1 = [bm.verts.new((.090*(1+.12*r.randn())*math.cos(a), -.030-.030*r.rand(), .090*(1+.12*r.randn())*math.sin(a))) for a in A]; R2_ = [bm.verts.new((.150*(1+.16*r.randn())*math.cos(a), .004, .150*(1+.16*r.randn())*math.sin(a))) for a in A]
for i in range(n):
    j = (i+1) % n; bm.faces.new((R0[i], R0[j], R1[j], R1[i])); bm.faces.new((R1[i], R1[j], R2_[j], R2_[i]))
me2 = bpy.data.meshes.new("hole"); bm.to_mesh(me2); bm.free(); h = ob("hole", me2, dk)
em2 = bpy.data.materials.new("hot"); T, b, out = fresh(em2); e = T.n("ShaderNodeEmission"); e.inputs[0].default_value = (1.0, .30, .055, 1); e.inputs[1].default_value = 22; T.L(e.outputs[0], out.inputs[0]); c = ob("hot", turn("hot", [(0, 0), (0, .062), (.002, .062), (.002, 0)], 24), em2)
os.makedirs(S_+"/pf", exist_ok=True); bpy.data.libraries.write(S_+"/pf/shell.blend", {o, g, h, c}, fake_user=True); print("存好了", os.path.getsize(S_+"/pf/shell.blend"))
