"""把 rbxl 里每一块用更高一级的 Zstd 重压（内容一个字节都不变，文件小 2～3 MB；Roblox 发布上限 100 MB）。
  用法：python3 tools/rbxl_repack.py 某.rbxl（要装了 zstandard；build_rbxlx.py art 装了的话会自己做）"""
import struct, sys
def repack(path, level=19):
    import zstandard
    b = open(path, 'rb').read(); assert b[:8] == b'<roblox!'
    D, C = zstandard.ZstdDecompressor(), zstandard.ZstdCompressor(level=level, threads=4)
    p, out = 32, [b[:32]]
    while p < len(b):
        name, (cl, ul, res) = b[p:p+4], struct.unpack_from('<III', b, p+4); p += 16
        d = b[p:p+(cl or ul)]; p += len(d)
        if cl and d[:4] == b'\x28\xb5\x2f\xfd':
            u = D.decompress(d, max_output_size=ul); c = C.compress(u)
            if len(c) < len(d):
                assert D.decompress(c, max_output_size=ul) == u
                d, cl = c, len(c)
        out.append(name + struct.pack('<III', cl, ul, res) + d)
    new = b''.join(out); open(path, 'wb').write(new)
    return len(b), len(new)
if __name__ == '__main__':
    print('%d → %d 字节' % repack(sys.argv[1]))
