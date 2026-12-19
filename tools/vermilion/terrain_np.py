# Numpy model of the game's height function for Vermilion Pass (same grids, same quantisation, same blending as MapVermilion.lua).
import numpy as np, os
S = 2.8
VH = 5600.0                      # valley half size (studs)
C_STEP, F_STEP = 11.2, 5.6       # coarse 4 m, fine 2 m
M_STEP, M_HALF = 44.8, 8960.0    # mid ring grid 16 m out to 3200 m
F2_STEP, F2_HALF = 140.0, 31780.0  # far grid 50 m out to 11350 m
V0, VQ = -22.4, 851.2 / 8463.0   # valley quantisation: studs = V0 + q * VQ   (q in 0..8463)
R0, RQ = -22.4, 6966.4 / 8463.0  # mountains
BAND_V = 134.4                   # blend band outside the valley edge (48 m)
BAND_M = 179.2                   # blend band inside the mid grid's outer edge (64 m)
FINE1_X = 1120.0                 # |x| <= 1120: fine everywhere along z
FINE2_X, FINE2_Z = 2240.0, 1120.0

class Src:
    """Blender-space sampler of the art terrain: valley heightfield + four range tensor grids (metres)."""
    def __init__(self, cache, valley_npy):
        self.H = np.load(valley_npy).astype(np.float64)          # [iy, ix], 2 m, y north
        self.R = {k: np.load(os.path.join(cache, 'range_%s.npz' % k)) for k in 'NSEW'}
    @staticmethod
    def _bil(xs, ys, Z, x, y):
        ix = np.clip(np.searchsorted(xs, x, side='right') - 1, 0, len(xs) - 2)
        iy = np.clip(np.searchsorted(ys, y, side='right') - 1, 0, len(ys) - 2)
        tx = np.clip((x - xs[ix]) / (xs[ix + 1] - xs[ix]), 0, 1); ty = np.clip((y - ys[iy]) / (ys[iy + 1] - ys[iy]), 0, 1)
        return (Z[iy, ix] * (1 - tx) + Z[iy, ix + 1] * tx) * (1 - ty) + (Z[iy + 1, ix] * (1 - tx) + Z[iy + 1, ix + 1] * tx) * ty
    def valley(self, x, y):
        fx = np.clip((x + 2000) / 2, 0, 1999.999999); fy = np.clip((y + 2000) / 2, 0, 1999.999999)
        ix = np.floor(fx).astype(int); iy = np.floor(fy).astype(int); tx = fx - ix; ty = fy - iy
        H = self.H
        return (H[iy, ix] * (1 - tx) + H[iy, ix + 1] * tx) * (1 - ty) + (H[iy + 1, ix] * (1 - tx) + H[iy + 1, ix + 1] * tx) * ty
    def ring(self, x, y):
        x = np.clip(np.asarray(x, dtype=np.float64), -11350, 11350); y = np.clip(np.asarray(y, dtype=np.float64), -11350, 11350)
        out = np.zeros(np.broadcast(x, y).shape)
        x, y = np.broadcast_arrays(x, y)
        for k, sel in (('N', y >= 2000), ('S', y <= -2000), ('E', (x >= 2000) & (np.abs(y) < 2000)), ('W', (x <= -2000) & (np.abs(y) < 2000))):
            if sel.any():
                r = self.R[k]
                out[sel] = self._bil(r['xs'], r['ys'], r['Z'].astype(np.float64), x[sel], y[sel])
        return out
    def any(self, x, y):
        x, y = np.broadcast_arrays(np.asarray(x, dtype=np.float64), np.asarray(y, dtype=np.float64))
        inside = (np.abs(x) <= 2000) & (np.abs(y) <= 2000)
        out = np.empty(x.shape)
        out[inside] = self.valley(x[inside], y[inside])
        out[~inside] = self.ring(x[~inside], y[~inside])
        return out

def quant(h_studs, off, q):
    return np.clip(np.rint((h_studs - off) / q), 0, 8463).astype(np.int32)

class Game:
    """Game-space height function built from quantised grids (exactly what the Lua module computes)."""
    def __init__(self, g):
        self.g = g     # dict of int arrays: C (1001,1001), F1 (2001, 401), F2 (401, 801), M (401,401), FAR (455,455); rows = z (north -> south), cols = x (west -> east)
    @staticmethod
    def _bil(G, off, q, u, v):
        nz, nx = G.shape
        u = np.clip(u, 0, nx - 1 - 1e-9); v = np.clip(v, 0, nz - 1 - 1e-9)
        ix = np.floor(u).astype(int); iz = np.floor(v).astype(int); tx = u - ix; tz = v - iz
        a = G[iz, ix] * (1 - tx) + G[iz, ix + 1] * tx; b = G[iz + 1, ix] * (1 - tx) + G[iz + 1, ix + 1] * tx
        return off + q * (a * (1 - tz) + b * tz)
    def valley(self, x, z):
        x = np.asarray(x, dtype=np.float64); z = np.asarray(z, dtype=np.float64)
        out = self._bil(self.g['C'], V0, VQ, (x + VH) / C_STEP, (z + VH) / C_STEP)
        f1 = np.abs(x) <= FINE1_X
        if f1.any(): out = np.where(f1, self._bil(self.g['F1'], V0, VQ, (x + FINE1_X) / F_STEP, (z + VH) / F_STEP), out)
        f2 = (~f1) & (np.abs(x) <= FINE2_X) & (np.abs(z) <= FINE2_Z)
        if f2.any(): out = np.where(f2, self._bil(self.g['F2'], V0, VQ, (x + FINE2_X) / F_STEP, (z + FINE2_Z) / F_STEP), out)
        return out
    def ring(self, x, z):
        x = np.asarray(x, dtype=np.float64); z = np.asarray(z, dtype=np.float64)
        m = np.maximum(np.abs(x), np.abs(z))
        hm = self._bil(self.g['M'], R0, RQ, (x + M_HALF) / M_STEP, (z + M_HALF) / M_STEP)
        hf = self._bil(self.g['FAR'], R0, RQ, (x + F2_HALF) / F2_STEP, (z + F2_HALF) / F2_STEP)
        t = np.clip((m - (M_HALF - BAND_M)) / BAND_M, 0, 1); t = t * t * (3 - 2 * t)
        h = hm * (1 - t) + hf * t
        dx = np.maximum(np.abs(x) - VH, 0); dz = np.maximum(np.abs(z) - VH, 0); d = np.sqrt(dx * dx + dz * dz)
        near = d < BAND_V
        if near.any():
            he = self.valley(np.clip(x, -VH, VH), np.clip(z, -VH, VH))
            s = np.clip(d / BAND_V, 0, 1); s = s * s * (3 - 2 * s)
            h = np.where(near, he * (1 - s) + h * s, h)
        return h
    def terrain(self, x, z):
        x, z = np.broadcast_arrays(np.asarray(x, dtype=np.float64), np.asarray(z, dtype=np.float64))
        inside = (np.abs(x) <= VH) & (np.abs(z) <= VH)
        return np.where(inside, self.valley(x, z), self.ring(x, z))

def build_grids(src):
    """Sample the art terrain onto the game's grids (game x = 2.8 * blender x, game z = -2.8 * blender y)."""
    g = {}
    def lin(half, step, n): return (-half + step * np.arange(n))
    # coarse valley 1001 x 1001
    X = lin(VH, C_STEP, 1001) / S; Z = lin(VH, C_STEP, 1001); Y = -Z / S
    g['C'] = quant(src.valley(X[None, :], Y[:, None]) * S, V0, VQ)
    X = lin(FINE1_X, F_STEP, 401) / S; Z = lin(VH, F_STEP, 2001); Y = -Z / S
    g['F1'] = quant(src.valley(X[None, :], Y[:, None]) * S, V0, VQ)
    X = lin(FINE2_X, F_STEP, 801) / S; Z = lin(FINE2_Z, F_STEP, 401); Y = -Z / S
    g['F2'] = quant(src.valley(X[None, :], Y[:, None]) * S, V0, VQ)
    X = lin(M_HALF, M_STEP, 401) / S; Z = lin(M_HALF, M_STEP, 401); Y = -Z / S
    g['M'] = quant(src.any(X[None, :], Y[:, None]) * S, R0, RQ)
    X = lin(F2_HALF, F2_STEP, 455) / S; Z = lin(F2_HALF, F2_STEP, 455); Y = -Z / S
    g['FAR'] = quant(src.any(X[None, :], Y[:, None]) * S, R0, RQ)
    return g
