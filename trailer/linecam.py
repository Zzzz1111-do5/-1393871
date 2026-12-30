"""流水线那段每一格的机位存下来，总装时往画面里加火花用"""
import sys; sys.argv = ["x"]; from line import *
sc = reset(64, 28, 1, 2, .02); s = Line(); M = []; L = []
for i in range(N+1): s.pose(i/24); bpy.context.view_layer.update(); M.append(np.array(s.cam.matrix_world)); L.append((s.cam.data.lens, s.cam.data.dof.focus_distance, s.cam.data.dof.aperture_fstop, s.hy(i/24)))
np.savez(S_+"/tex/linecam.npz", M=np.array(M), L=np.array(L)); print("存好", len(M))
