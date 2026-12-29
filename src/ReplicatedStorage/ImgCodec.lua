--!native
--!optimize 2
-- 全面大战场——解压放在脚本里的图片（tools/models/imgcodec.py 压的，格式 IC1 见那里）：8 × 8 离散余弦，系数按频率分层存，Zstd + Base64
--   C.open(字) → buffer（Base64 + Zstd 都交给引擎的 EncodingService，快）；解不了返回 nil
--   C.planes(buffer, tick) → { { w, h, d = buffer（i16，值 × 32） }, … }：一个通道一张；tick() 每解一排块叫一次（外面在里头按时间让帧）
--   C.rgba(通道表, tick, 不透明度) → buffer（每点四字节，直接喂 EditableImage:WritePixelsBuffer）：亮度 + 两张半幅色度；最后一位加八乘八的细抖动，渐变的天不出一道道的色带
local C = {}

local zz = {}   -- 之字形第几个 → 行、列（0～7）
do
  local n = 0
  for s = 0, 14 do
    for a = 0, s do
      local r, c = a, s - a
      if s % 2 == 0 then r, c = s - a, a end
      if r < 8 and c < 8 then
        zz[n] = r * 8 + c
        n += 1
      end
    end
  end
end
local AAN = { 1, 1.387039845, 1.306562965, 1.175875602, 1, 0.785694958, 0.5411961, 0.275899379 }

function C.open(s)
  local ok, b = pcall(function()
    local ES = game:GetService("EncodingService")
    local raw = ES:Base64Decode(buffer.fromstring(s))
    if buffer.len(raw) > 4 and buffer.readu32(raw, 0) == 0xFD2FB528 then return ES:DecompressBuffer(raw, Enum.CompressionAlgorithm.Zstd) end
    return raw
  end)
  return ok and b or nil
end

-- 只解 Zstd（数据本来就是一段字节的）
function C.unzip(b)
  if buffer.len(b) > 4 and buffer.readu32(b, 0) == 0xFD2FB528 then return game:GetService("EncodingService"):DecompressBuffer(b, Enum.CompressionAlgorithm.Zstd) end
  return b
end

local function plane(b, p, tick)
  local ru8, ri8, wi16 = buffer.readu8, buffer.readi8, buffer.writei16
  local w, h = buffer.readu16(b, p), buffer.readu16(b, p + 2)
  local bw, bh = w // 8, h // 8
  local nb = bw * bh
  local q = table.create(64, 0)
  for k = 0, 63 do
    local rc = zz[k]
    q[k + 1] = ru8(b, p + 4 + k) * AAN[rc // 8 + 1] * AAN[rc % 8 + 1] * 0.125
  end
  local K = ru8(b, p + 68)
  p += 69
  local pLo, pHi = p, p + nb
  local pAC = p + nb      -- 第 k 层（k ≥ 1）从 pAC + k * nb 起
  local pNZ = p + (K + 1) * nb
  local out = buffer.create(w * h * 2)
  local W = table.create(64, 0)
  local q0 = q[1]
  local bi = 0
  local sw = w * 2
  for by = 0, bh - 1 do
    local dc = 0
    for bx = 0, bw - 1 do
      dc += ru8(b, pLo + bi) + ri8(b, pHi + bi) * 256
      local nz = ru8(b, pNZ + bi)
      local o = (by * 8 * w + bx * 8) * 2
      if nz == 0 then
        local v = (dc * q0 + 128) * 32 // 1
        for _ = 1, 8 do
          for x = o, o + 14, 2 do wi16(out, x, v) end
          o += sw
        end
      else
        for i = 1, 64 do W[i] = 0 end
        W[1] = dc * q0
        local deep = 0   -- 用到第几行为止
        for k = 1, nz do
          local v = ri8(b, pAC + k * nb + bi)
          if v ~= 0 then
            local rc = zz[k]
            W[rc + 1] = v * q[k + 1]
            if rc > deep then deep = rc end
          end
        end
        deep = deep // 8
        -- 先一列一列
        for c = 1, 8 do
          local i0 = W[c]
          if deep == 0 then
            if i0 ~= 0 then
              W[c + 8], W[c + 16], W[c + 24], W[c + 32], W[c + 40], W[c + 48], W[c + 56] = i0, i0, i0, i0, i0, i0, i0
            end
          else
            local i1, i2, i3, i4, i5, i6, i7 = W[c + 8], W[c + 16], W[c + 24], W[c + 32], W[c + 40], W[c + 48], W[c + 56]
            local t10, t11, t13 = i0 + i4, i0 - i4, i2 + i6
            local t12 = (i2 - i6) * 1.414213562 - t13
            local t0, t3, t1, t2 = t10 + t13, t10 - t13, t11 + t12, t11 - t12
            local z13, z10, z11, z12 = i5 + i3, i5 - i3, i1 + i7, i1 - i7
            local t7 = z11 + z13
            local z5 = (z10 + z12) * 1.847759065
            local t6 = z5 - 2.61312593 * z10 - t7
            local t5 = (z11 - z13) * 1.414213562 - t6
            local t4 = 1.0823922 * z12 - z5 + t5
            W[c], W[c + 56], W[c + 8], W[c + 48] = t0 + t7, t0 - t7, t1 + t6, t1 - t6
            W[c + 16], W[c + 40], W[c + 32], W[c + 24] = t2 + t5, t2 - t5, t3 + t4, t3 - t4
          end
        end
        for r = 1, 57, 8 do
          local i0, i1, i2, i3, i4, i5, i6, i7 = W[r] + 128, W[r + 1], W[r + 2], W[r + 3], W[r + 4], W[r + 5], W[r + 6], W[r + 7]
          local t10, t11, t13 = i0 + i4, i0 - i4, i2 + i6
          local t12 = (i2 - i6) * 1.414213562 - t13
          local t0, t3, t1, t2 = t10 + t13, t10 - t13, t11 + t12, t11 - t12
          local z13, z10, z11, z12 = i5 + i3, i5 - i3, i1 + i7, i1 - i7
          local t7 = z11 + z13
          local z5 = (z10 + z12) * 1.847759065
          local t6 = z5 - 2.61312593 * z10 - t7
          local t5 = (z11 - z13) * 1.414213562 - t6
          local t4 = 1.0823922 * z12 - z5 + t5
          wi16(out, o, (t0 + t7) * 32 // 1)
          wi16(out, o + 2, (t1 + t6) * 32 // 1)
          wi16(out, o + 4, (t2 + t5) * 32 // 1)
          wi16(out, o + 6, (t3 - t4) * 32 // 1)
          wi16(out, o + 8, (t3 + t4) * 32 // 1)
          wi16(out, o + 10, (t2 - t5) * 32 // 1)
          wi16(out, o + 12, (t1 - t6) * 32 // 1)
          wi16(out, o + 14, (t0 - t7) * 32 // 1)
          o += sw
        end
      end
      bi += 1
    end
    if tick then tick() end
  end
  return { w = w, h = h, d = out }, pNZ + nb
end

function C.planes(b, tick)
  if not b or buffer.len(b) < 8 or buffer.readstring(b, 0, 3) ~= "IC1" then return nil end
  local n = buffer.readu8(b, 3)
  local p = 4
  local out = table.create(n)
  for i = 1, n do out[i], p = plane(b, p, tick) end
  return out
end

-- 八乘八的有序抖动（0～1）
local DITH = {}
do
  local M = { 0, 32, 8, 40, 2, 34, 10, 42, 48, 16, 56, 24, 50, 18, 58, 26, 12, 44, 4, 36, 14, 46, 6, 38, 60, 28, 52, 20, 62, 30, 54, 22,
    3, 35, 11, 43, 1, 33, 9, 41, 51, 19, 59, 27, 49, 17, 57, 25, 15, 47, 7, 39, 13, 45, 5, 37, 63, 31, 55, 23, 61, 29, 53, 21 }
  for i = 1, 64 do DITH[i] = (M[i] + 0.5) / 64 end
end

function C.rgba(P, tick, alpha)
  local Y, B, R = P[1], P[2], P[3]
  local w, h = Y.w, Y.h
  local ri16, wu32 = buffer.readi16, buffer.writeu32
  local out = buffer.create(w * h * 4)
  local A = ((alpha == nil) and 255 or alpha // 1) * 16777216
  local yd, bd, rd, cw = Y.d, B and B.d, R and R.d, B and B.w or 0
  local o = 0
  for y = 0, h - 1 do
    local yo, co = y * w * 2, (y // 2) * cw * 2
    local dr = (y % 8) * 8 + 1
    for x = 0, w - 1 do
      local l = ri16(yd, yo + x * 2) * 0.03125 + DITH[dr + x % 8]
      local r, g, b = l, l, l
      if bd then
        local c = co + (x // 2) * 2
        local cb, cr = ri16(bd, c) * 0.03125 - 128, ri16(rd, c) * 0.03125 - 128
        r, g, b = l + 1.402 * cr, l - 0.344136 * cb - 0.714136 * cr, l + 1.772 * cb
      end
      r = (r < 0) and 0 or ((r >= 256) and 255 or r // 1)
      g = (g < 0) and 0 or ((g >= 256) and 255 or g // 1)
      b = (b < 0) and 0 or ((b >= 256) and 255 or b // 1)
      wu32(out, o, r + g * 256 + b * 65536 + A)
      o += 4
    end
    if tick and y % 8 == 7 then tick() end
  end
  return out, w, h
end

-- 不带抖动的快版本（载具贴图）：两行两行、两点两点地来，色度四个点共用一次
function C.color(P, tick)
  local Y, B, R = P[1], P[2], P[3]
  local w, h, cw = Y.w, Y.h, B.w
  local ri16, wu32 = buffer.readi16, buffer.writeu32
  local yd, bd, rd = Y.d, B.d, R.d
  local out = buffer.create(w * h * 4)
  local w2, w4 = w * 2, w * 4
  local K = 0.03125      -- 平面里存的是值 × 32
  for y = 0, h - 2, 2 do
    local yo, oo, co = y * w2, y * w4, (y // 2) * cw * 2
    for x = 0, w - 2, 2 do
      local cb, cr = ri16(bd, co) * K - 128, ri16(rd, co) * K - 128
      co += 2
      local ar, ag, ab = 1.402 * cr + 0.5, 0.5 - 0.344136 * cb - 0.714136 * cr, 1.772 * cb + 0.5
      for q = 0, 3 do
        local dx, dy = q % 2, q // 2
        local l = ri16(yd, yo + dy * w2 + (x + dx) * 2) * K
        local r, g, b = l + ar, l + ag, l + ab
        r = (r < 0) and 0 or ((r >= 256) and 255 or r // 1)
        g = (g < 0) and 0 or ((g >= 256) and 255 or g // 1)
        b = (b < 0) and 0 or ((b >= 256) and 255 or b // 1)
        wu32(out, oo + dy * w4 + (x + dx) * 4, r + g * 256 + b * 65536 + 4278190080)
      end
    end
    if tick and y % 8 == 6 then tick() end
  end
  return out, w, h
end

-- 带不透明度的（连续帧特效：四张 = 亮度、两张色度、不透明度）
function C.colorA(P, tick)
  local out, w, h = C.color(P, tick)
  local d = P[4].d
  local ri16, wu8 = buffer.readi16, buffer.writeu8
  for i = 0, w * h - 1 do
    local v = (ri16(d, i * 2) + 16) // 32
    wu8(out, i * 4 + 3, (v < 3) and 0 or ((v > 255) and 255 or v))
    if tick and i % 8192 == 8191 then tick() end
  end
  return out, w, h
end

-- 法线图：存了 x、y 两张（128 = 0），z 算出来
local NZ = nil
function C.normal(P, tick)
  local A, B = P[1], P[2]
  local w, h, ad, bd = A.w, A.h, A.d, B.d
  local ri16, wu32 = buffer.readi16, buffer.writeu32
  if not NZ then      -- x² + y² 到 z（0～255）的表，省得一点一点开方
    NZ = table.create(1025)
    for i = 0, 1024 do NZ[i + 1] = (math.sqrt(1 - i / 1024) * 127.5 + 128) // 1 * 65536 + 4278190080 end
  end
  local out = buffer.create(w * h * 4)
  local T = NZ
  local o, k = 0, 0
  for y = 0, h - 1 do
    for _ = 1, w do
      local a, b = ri16(ad, k), ri16(bd, k)      -- 值 × 32，128 在正中 = 4096
      k += 2
      a = (a < 0) and 0 or ((a > 8160) and 8160 or a)
      b = (b < 0) and 0 or ((b > 8160) and 8160 or b)
      local u, v = a - 4080, b - 4080
      local d = (u * u + v * v) * 6.151480199923106e-05 // 1      -- ÷ 4080² × 1024
      wu32(out, o, (a + 16) // 32 + (b + 16) // 32 * 256 + T[(d > 1024) and 1025 or d + 1])
      o += 4
    end
    if tick and y % 8 == 7 then tick() end
  end
  return out, w, h
end

-- 单通道（粗糙度、金属度：引擎只看红色那一路）
function C.gray(P, tick)
  local w, h, d = P.w, P.h, P.d
  local ri16, wu32 = buffer.readi16, buffer.writeu32
  local out = buffer.create(w * h * 4)
  for i = 0, w * h - 1 do
    local v = (ri16(d, i * 2) + 16) // 32
    v = (v < 0) and 0 or ((v > 255) and 255 or v)
    wu32(out, i * 4, v * 65793 + 4278190080)
    if tick and i % 8192 == 8191 then tick() end
  end
  return out, w, h
end

return C
