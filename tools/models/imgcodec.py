"""把图片压成脚本里放得下的一串字（ReplicatedStorage/ImgCodec.lua 在游戏里解）：8×8 离散余弦 + 量化，系数按频率一层层排，Zstd 压，Base64。
  enc(通道列表, 品质列表) → 字节；通道 = float 数组（0～255，宽高可以各不相同，8 的倍数）；rgb(图, 品质) → 亮度 + 两张半幅色度；dec(字节) → 通道列表（对答案用）
  格式 IC1：'IC1' 通道数；每个通道：宽 高（u16）、64 字节量化表（之字形顺序）、存了几层 K（u8）、
    直流低字节 × 块数、高字节 × 块数（和左边一块的差）、第 1～K−1 层（i8）× 块数、每块最后一个不为零的层号（u8）× 块数"""
import numpy as np, struct, base64
from scipy.fft import dctn, idctn
ZZ = np.array(sorted(range(64), key=lambda i: (i//8+i%8, (i//8 if (i//8+i%8) % 2 else i%8))))
_L = np.array([16,11,10,16,24,40,51,61,12,12,14,19,26,58,60,55,14,13,16,24,40,57,69,56,14,17,22,29,51,87,80,62,18,22,37,56,68,109,103,77,24,35,55,64,81,104,113,92,49,64,78,87,103,121,120,101,72,92,95,98,112,100,103,99.])
_C = np.array([17,18,24,47,99,99,99,99,18,21,26,66,99,99,99,99,24,26,56,99,99,99,99,99,47,66,99,99,99,99,99,99]+[99]*32, float)
def table(q, chroma=False, flat=False):
    s = 5000/q if q < 50 else 200-2*q; t = np.full(64, 16.) if flat else (_C if chroma else _L); return np.clip(np.floor((t*s+50)/100), 1, 255)
def _blocks(a): h, w = a.shape; return a.reshape(h//8, 8, w//8, 8).swapaxes(1, 2).reshape(-1, 8, 8)
def _un(b, h, w): return b.reshape(h//8, w//8, 8, 8).swapaxes(1, 2).reshape(h, w)
def raw(chans, tabs):
    out = [b"IC1", struct.pack("<B", len(chans))]
    for a, t in zip(chans, tabs):
        h, w = a.shape; assert h % 8 == 0 and w % 8 == 0, a.shape; F = dctn(_blocks(np.asarray(a, float)-128), axes=(1, 2), norm="ortho").reshape(-1, 64); X = F/t; r = np.sign(X)*np.floor(np.abs(X)+np.where(np.arange(64) == 0, .5, .42)); Z = r[:, ZZ].astype(int); Z[:, 1:] = np.clip(Z[:, 1:], -127, 127)
        nz = np.where((Z[:, 1:] != 0).any(1), 63-np.argmax(Z[:, :0:-1] != 0, 1), 0); K = int(nz.max())+1; dc = Z[:, 0].reshape(h//8, w//8); d = np.diff(dc, axis=1, prepend=0).reshape(-1).astype("<i2").view("<u2")
        out += [struct.pack("<HH", w, h), t[ZZ].astype(np.uint8).tobytes(), struct.pack("<B", K), (d & 255).astype(np.uint8).tobytes(), (d >> 8).astype(np.uint8).tobytes(), Z[:, 1:K].T.astype(np.int8).tobytes(), nz.astype(np.uint8).tobytes()]
    return b"".join(out)
def dec(b):
    assert b[:3] == b"IC1"; n = b[3]; p = 4; R = []
    for _ in range(n):
        w, h = struct.unpack_from("<HH", b, p); t = np.frombuffer(b, np.uint8, 64, p+4).astype(float); K = b[p+68]; p += 69; m = w*h//64; lo = np.frombuffer(b, np.uint8, m, p).astype(int); hi = np.frombuffer(b, np.int8, m, p+m).astype(int); p += 2*m
        dc = np.cumsum((lo+hi*256).reshape(h//8, w//8), 1).reshape(-1); A = np.frombuffer(b, np.int8, m*(K-1), p).reshape(K-1, m).T; p += m*(K-1)+m; Z = np.zeros((m, 64)); Z[:, 0] = dc; Z[:, 1:K] = A; F = np.zeros((m, 64)); F[:, ZZ] = Z*t; R.append(_un(idctn(F.reshape(-1, 8, 8), axes=(1, 2), norm="ortho")+128, h, w))
    return R
def pack(b, level=22):
    import zstandard; return zstandard.ZstdCompressor(level=level).compress(b)
def b64(b): return base64.b64encode(b).decode()
def ycc(im):
    """RGB（0～255 浮点）→ 亮度、两张半幅色度"""
    r, g, b = im[..., 0], im[..., 1], im[..., 2]; Y = .299*r+.587*g+.114*b; cb = 128+(b-Y)/1.772; cr = 128+(r-Y)/1.402; hf = lambda a: (a[::2, ::2]+a[1::2, ::2]+a[::2, 1::2]+a[1::2, 1::2])/4; return [Y, hf(cb), hf(cr)]
def rgb(im, q=85, qc=None): return raw(ycc(np.asarray(im, float)), [table(q), table(qc or q, True), table(qc or q, True)])
def unycc(c):
    Y, cb, cr = c; u = lambda a: np.repeat(np.repeat(a, 2, 0), 2, 1)-128; cb, cr = u(cb), u(cr); return np.clip(np.stack([Y+1.402*cr, Y-.344136*cb-.714136*cr, Y+1.772*cb], -1), 0, 255)
def lua(path, head, items):
    """items：{名字: 字节（没压过的 IC1）}，写成一个 ModuleScript：return { 名字 = "Base64…" }"""
    with open(path, "w", encoding="utf-8") as f:
        f.write(head.rstrip()+"\nreturn {\n"); [f.write(f'  {k} = "{b64(pack(v))}",\n') for k, v in items.items()]; f.write("}\n")
