-- 阿哈加尔远景「以假乱真」（用户 12-01）——HoggarTerrain 的带限、大尺度深浅（快测试，不开服）：
--   python3 tools/mock/run.py tools/mock/hoggarband.lua
--   ① 写在代码里的各层沙丘平均高（带限时用它代替）和现在的形状函数量出来的对得上（改了沙丘形状就会不对：重新量了改常数）
--   ② 远处粗格子（4096 格）去取沙海：相邻两个点的高度不再一峰一谷乱跳（混叠）；细格子（64 格）照样有沙丘
--   ③ 带限只动远处：采样间距 16 格以内（体素、Map.height）各层沙丘都是原样（淡出系数 = 1）
--   ④ 大尺度深浅 macro：坦克战场里和边上 400 格以内是 0（和体素接得上）；远处有、不超过 ±0.8；同一点每次一样；粗格子时细的两层淡掉
local R = dofile(MOCK_DIR .. "/rbx.lua")
dofile(MOCK_DIR .. "/load.lua")(R, SRC_DIR)
local HT = R.require(R.services.ReplicatedStorage:FindFirstChild("HoggarTerrain"))
local fails = 0
local function check(ok, what)
  print((ok and "  通过 " or "  不对 ") .. what)
  if not ok then fails = fails + 1 end
  return ok
end
local function mean(f, n)
  local s, seed = 0, 12345
  for _ = 1, n do
    seed = (seed * 16807) % 2147483647
    local x = (seed / 2147483647 - 0.5) * 400000
    seed = (seed * 16807) % 2147483647
    local z = (seed / 2147483647 - 0.5) * 400000
    s = s + f(x, z)
  end
  return s / n
end

print("① 各层沙丘的平均高")
do
  local D = HT.duneFns
  local ok = D ~= nil
  local rows = {}
  if D then
    for _, c in ipairs({ { "crescent", 330, 1.1, 0.348 }, { "crescent", 640, 1.6, 0.348 }, { "crescent", 1250, 2.2, 0.262 }, { "crescent", 2300, 3.3, 0.262 },
      { "seif", 1700, 3.9, 0.227 }, { "star", 3600, 4.4, 0.188 } }) do
      local m = mean(function(x, z) return D[c[1]](x, z, c[2], c[3]) end, 20000)
      rows[#rows + 1] = string.format("%s %d：%.3f（代码里 %.3f）", c[1], c[2], m, c[4])
      if math.abs(m - c[4]) > 0.012 then ok = false end
    end
  end
  check(ok, "量出来和代码里的常数差不到 0.012：" .. table.concat(rows, "，"))
end

print("② 远处粗格子不混叠")
do
  -- 沙海（东边）里沿着一条线，按 4096 格的间距取点：相邻两点的高差（带限以后只剩平缓的起伏）
  local function jumps(lod, step)
    local s, n = 0, 0
    local prev = nil
    for i = 0, 40 do
      local x, z = 40000 + i * step, -8000 + i * step * 0.37
      local h = HT.sample(x, z, lod)
      if prev then s = s + math.abs(h - prev) n = n + 1 end
      prev = h
    end
    return s / n
  end
  -- 12-01 夜：战场外面换成了沙丘地块（DuneTile.lua：粗格子取抹平过的那几层）；远处最粗的格子现在是 2048 格（原来到 16384）
  local coarse = jumps(2048, 2048)
  local raw = jumps(0, 2048)   -- 不带限（采样间距当 0）、照样按 2048 格取
  local fine = jumps(64, 64)
  print(string.format("    相邻两点平均高差：粗格子不带限 %.1f 格 → 带限 %.1f 格；细格子（64）%.1f 格", raw, coarse, fine))
  check(coarse < raw * 0.8, "粗格子：相邻两点的高差比不带限小两成以上（取的是抹平过的面，不是一峰一谷地跳）")
  check(fine > 0.5, "细格子：沙丘照样有起伏")
end

print("③ 近处原样")
do
  -- 带限的淡出系数 smooth(2, 3.2, 波长 / 采样间距)：最短的一层沙丘 280 格，采样间距 16 格时比值 17.5——系数 1
  local smooth = HT.smooth
  local worst = 1
  for _, lam in ipairs({ 280, 330, 420, 560, 640, 1250, 1700, 2300, 3600, 4300 }) do
    for _, lod in ipairs({ 1, 4, 8, 16 }) do worst = math.min(worst, smooth(2, 3.2, lam / lod)) end
  end
  check(worst == 1, "采样间距 ≤ 16 格（体素、Map.height）：各层沙丘的淡出系数都是 1（原样）")
end

print("④ 大尺度深浅")
do
  local c = HT.CORE
  local b0 = HT.macro((c.x0 + c.x1) / 2, (c.z0 + c.z1) / 2)
  local b1 = HT.macro(c.x1 + 300, 0)
  local far, mx, same = 0, 0, true
  for i = 1, 200 do
    local x, z = c.x1 + 8000 + i * 977, -60000 + i * 613
    local b = HT.macro(x, z)
    local b2 = HT.macro(x, z)
    if b ~= b2 then same = false end
    if math.abs(b) > 0.02 then far = far + 1 end
    mx = math.max(mx, math.abs(b))
  end
  check(b0 == 0 and b1 == 0, "坦克战场里、边上 400 格以内：0（和体素接得上）")
  check(far > 100 and mx <= 0.8, string.format("远处有深浅（200 个点里 %d 个不为 0，最大 %.2f ≤ 0.8）", far, mx))
  check(same, "同一点每次一样")
  -- 粗格子：细的两层（1900、700 格）淡掉——同一点粗格子取到的比细格子取到的更接近大尺度那两层
  local x, z = 60000, 30000
  local bf, bc = HT.macro(x, z, 32), HT.macro(x, z, 4096)
  check(bf ~= bc, string.format("粗格子（4096）和细格子（32）取到的不一样（细的两层淡掉了：%.3f / %.3f）", bc, bf))
end

print(fails == 0 and "\n全部通过" or ("\n" .. fails .. " 项不对"))
TEST_CODE = (fails == 0) and 0 or 1
