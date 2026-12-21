-- 《雾冠河谷》的地图数据（不开服，几秒）：python3 tools/mock/run.py tools/mock/mistfallmap.lua
--   ① 地形函数对着 Python 那份同样的算法（tools/mistfall/mist_place.py data 算的参考点 mistfall_ref.lua）一个数不差；非数的坐标不报错
--   ② 地图模块：换得过去、不进投票列表；据点、出车位、直升机位都在干的平地上；水面在 0
--   ③ 路：codex 的六条路线最深蹚多深（都在 Map.WADE 以内）；路上不压石头、树干
--   ④ 挡东西的零件：数目、占地、视线、寻路
--   ⑤ 从两边基地都开得到三个据点（照寻路的格子、水深限、坡度限、石头树干灌一遍）
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R = T.R
dofile(MOCK_DIR .. "/load.lua")(R, SRC_DIR)
local check = T.check
local RS = R.services.ReplicatedStorage
local V3 = R.Vector3.new
local t0 = os.clock()
local MT = R.require(RS:FindFirstChild("MistfallTerrain"))
print(string.format("   载高度表用了 %.2f 秒", os.clock() - t0))

print("① 地形函数")
local ref = dofile(MOCK_DIR .. "/mistfall_ref.lua")
do
  local worst, wi = 0, 0
  for i, p in ipairs(ref) do
    local e = math.abs(MT.height(p[1], p[2]) - p[3])
    if e > worst then worst, wi = e, i end
  end
  check(worst < 1e-6, string.format("%d 个参考点（据点、基地、表的四角、表外面的海和山背面）和 Python 那份算的最多差 %.2g 格（第 %d 个）", #ref, worst, wi))
  local nan = 0 / 0
  local ok = pcall(function()
    assert(MT.height(nan, 0) == MT.MEAN and MT.height(0, nan) == MT.MEAN and MT.height(math.huge, 0) == MT.MEAN and MT.height(0, -math.huge) == MT.MEAN)
  end)
  check(ok, "非数、无穷大的坐标按平均高度答")
  check(math.abs(MT.height(5000, 5000) - MT.SEA_FLOOR) < 1e-9 and math.abs(MT.height(0, -2100) - MT.SEA_FLOOR) < 1e-9, "表外面远处是海底（−17 格），北边山的背面也接到海底")
  local jump = 0
  for t = -1700, 1700, 13 do
    jump = math.max(jump, math.abs(MT.height(t, -1406.01) - MT.height(t, -1405.99)), math.abs(MT.height(-1662.01, t * 0.8) - MT.height(-1661.99, t * 0.8)))
  end
  check(jump < 0.05, string.format("表的边上连续（两侧最多差 %.3f 格）", jump))
  local n, t1, s = 0, os.clock(), 0
  for i = 1, 200000 do
    s = s + MT.height((i * 7919) % 3300 - 1650, (i * 104729) % 2800 - 1400)
    n = n + 1
  end
  local us = (os.clock() - t1) / n * 1e6
  check(us < 6, string.format("取一次高度 %.2f 微秒（纯 Lua 5.4 测试台；Luau 原生更快）", us))
  local cnt = {}
  for x = -1660, 1660, 40 do for z = -1400, 1400, 40 do local m = MT.matName(x, z) cnt[m] = (cnt[m] or 0) + 1 end end
  local names = {}
  for k, v in pairs(cnt) do names[#names + 1] = k .. " " .. v end
  table.sort(names)
  print("   材质（每 40 格取一点）：" .. table.concat(names, "、"))
  check(cnt.Sand and cnt.Rock and cnt.Grass and cnt.Limestone and cnt.Mud, "材质表解得出八种里常见的几种")
end

print("② 地图模块")
local Map = R.require(RS:FindFirstChild("Map"))
check(Map.use("mistfall") == true and Map.id == "mistfall" and Map.NAME == "mistfall", "Map.use(\"mistfall\") 换得过去")
local inExtra = false
for _, id in ipairs(Map.extra) do if id == "mistfall" then inExtra = true end end
check(table.concat(Map.ids, ",") == "hoggar" and inExtra, "不进投票列表（Map.ids 还是只有阿哈加尔），在 Map.extra 里")
check(Map.info.mistfall and Map.info.mistfall.sea == true, "Map.info 里有它（有海：射线打到水面算落点）")
do
  local hit = Map.rayGround(V3(0, 300, 1200), V3(0, -600, 0))
  check(hit ~= nil and math.abs(hit.Y) < 0.6, "往海里打一条射线：落点在水面 y = 0（" .. tostring(hit and hit.Y) .. "）")
end
check(#Map.POINTS == 3 and Map.POINTS[1].id == "A" and Map.POINTS[2].id == "B" and Map.POINTS[3].id == "C", "三个据点 A / B / C")
do
  local bad = {}
  for _, p in ipairs(Map.POINTS) do
    local h, sl = Map.ground(p.x, p.z), Map.slope(p.x, p.z)
    if h < 1 or sl > 0.3 or math.abs(h - p.y) > 1e-6 then bad[#bad + 1] = p.id .. string.format("(高 %.1f 坡 %.2f)", h, sl) end
  end
  check(#bad == 0, "据点都在干的、不陡的地上（" .. table.concat(bad, " ") .. "）")
  print(string.format("   据点高：A %.1f、B %.1f、C %.1f；两边基地 %.1f / %.1f", Map.POINTS[1].y, Map.POINTS[2].y, Map.POINTS[3].y,
    Map.ground(Map.BASES.atk.x, Map.BASES.atk.z), Map.ground(Map.BASES.def.x, Map.BASES.def.z)))
end
do
  local bad, n = {}, 0
  for _, side in ipairs({ "atk", "def" }) do
    local PD = Map.PADS[side]
    for kind, list in pairs(PD) do
      for _, q in ipairs(list) do
        n = n + 1
        local half = (kind == "heli") and 15 or 14
        for _, o in ipairs({ { 0, 0 }, { half, half }, { -half, half }, { half, -half }, { -half, -half } }) do
          local x, z = q.x + o[1], q.z + o[2]
          local h = Map.ground(x, z)
          if h < 20 or math.abs(h - Map.ground(q.x, q.z)) > 1.5 or Map.slope(x, z) > 0.15 or Map.obsAt(x, z, 4) then
            bad[#bad + 1] = string.format("%s %s (%d, %d)", side, kind, x, z)
            break
          end
        end
      end
    end
    check(#PD.veh == 6 and #PD.heli == 2, side .. "：六个地面车位、两个直升机位（" .. #PD.veh .. " / " .. #PD.heli .. "）")
  end
  check(#bad == 0, n .. " 个出车位四角都在平地上、不压石头树干（" .. table.concat(bad, "；") .. "）")
  check(Map.inBase(-900, 0, 0) and Map.inBase(900, 0, 0) and not Map.inBase(0, 0, 0), "Map.inBase 认得两边的出生区")
  check(Map.BASES.atk.fx == 1 and Map.BASES.def.fx == -1, "两边面朝河谷（攻方朝东、守方朝西）")
end

print("③ 路")
do
  local deep, wet, tot, blocked = 0, 0, 0, 0
  for ri, r in ipairs(Map.ROADS) do
    for i = 2, #r.x do
      local ax, az, bx, bz = r.x[i - 1], r.z[i - 1], r.x[i], r.z[i]
      local n = math.max(1, math.floor(math.sqrt((bx - ax) ^ 2 + (bz - az) ^ 2) / 4))
      for k = 0, n do
        local x, z = ax + (bx - ax) * k / n, az + (bz - az) * k / n
        local h = Map.ground(x, z)
        tot = tot + 1
        if h < 0 then wet = wet + 1 end
        if -h > deep then deep = -h end
        if Map.obsAt(x, z, 2) then blocked = blocked + 1 end
      end
    end
  end
  check(#Map.ROADS == 18, "六条路线 + 十二条岔路（" .. #Map.ROADS .. "）")
  check(deep > 2.5 and deep < Map.WADE - 0.6, string.format("路上最深蹚 %.1f 格：比别的图的 2.5 格深、在这张图的 Map.WADE（%.1f）以内（寻路留 0.6 格）", deep, Map.WADE))
  print(string.format("   路上 %.1f%% 的点在水里；压着石头 / 树干的点 %d 个（共 %d 个点）", 100 * wet / tot, blocked, tot))
  check(blocked / tot < 0.02, "路上基本不压石头、树干")
  check(Map.onRoad(Map.ROADS[1].x[2], Map.ROADS[1].z[2]) and not Map.onRoad(0, -1200), "Map.onRoad 认得路上、路外")
end

print("④ 挡东西的零件")
do
  local n = { 0, 0, 0, 0, 0 }
  local rmax, bad = 0, 0
  for _, q in ipairs(Map.OBS) do
    n[q.k] = n[q.k] + 1
    if q.k ~= 1 and q.k ~= 5 and q.r > rmax then rmax = q.r end
    if not (q.top > q.y0 and q.r > 0.3 and q.r < 60) then
      bad = bad + 1
      if bad <= 3 then print(string.format("   怪的：种 %d (%.0f, %.0f) r %.2f y0 %.1f top %.1f", q.k, q.x, q.z, q.r, q.y0, q.top)) end
    end
  end
  check(#Map.OBS == 3008 and n[1] == 1101 and n[2] == 964 and n[3] == 535 and n[4] == 348 and n[5] == 60,
    string.format("3008 个：石灰岩 %d、大树 %d、小树 %d、椰树 %d、石柱 %d", n[1], n[2], n[3], n[4], n[5]))
  check(bad == 0 and rmax < 8, string.format("占地、上下都算得出（树干占地半径最大 %.1f 格）", rmax))
  local q = nil
  for _, o in ipairs(Map.OBS) do if o.k == 1 and o.r > 8 and math.abs(o.x) < 900 and math.abs(o.z) < 600 and o.top - o.y0 > 12 then q = o break end end
  check(q ~= nil, "河谷里找得到一块大石头")
  if q then
    local mid = (q.y0 + q.top) / 2
    check(Map.rockAt(q.x, q.z, 0) ~= nil and Map.navBlocked(q.x, q.z), "石头正中：rockAt、navBlocked 都认")
    check(not Map.lineClear(V3(q.x - q.r - 30, mid, q.z), V3(q.x + q.r + 30, mid, q.z), 4), "隔着石头看不见")
    check(Map.lineClear(V3(q.x - q.r - 30, q.top + 40, q.z), V3(q.x + q.r + 30, q.top + 40, q.z), 4) or Map.ground(q.x, q.z) > q.top + 40, "从石头上面看得见")
    check(Map.segBlocked(q.x - q.r - 30, q.z, q.x + q.r + 30, q.z, 8), "segBlocked：穿过石头的一段不通")
  end
end

print("⑤ 两边基地到三个据点")
do
  local NB, CELL = Map.NAVBOX, Map.NAVCELL
  local NX, NZ = math.floor((NB.x1 - NB.x0) / CELL), math.floor((NB.z1 - NB.z0) / CELL)
  local LOW = -(Map.WADE - 0.6)
  local H = {}
  local pass = 0
  for k = 0, NZ - 1 do
    for i = 0, NX - 1 do
      local x, z = NB.x0 + (i + 0.5) * CELL, NB.z0 + (k + 0.5) * CELL
      local h = Map.ground(x, z)
      if h > LOW and not Map.navBlocked(x, z) then
        H[k * NX + i] = h
        pass = pass + 1
      end
    end
  end
  local function cellOf(x, z) return math.floor((z - NB.z0) / CELL) * NX + math.floor((x - NB.x0) / CELL) end
  local res = {}
  for _, side in ipairs({ "atk", "def" }) do
    local B = Map.BASES[side]
    local seen, q, qi = {}, { cellOf(B.x + B.fx * 40, B.z) }, 1
    seen[q[1]] = true
    while q[qi] do
      local c = q[qi]
      qi = qi + 1
      local i, k = c % NX, math.floor(c / NX)
      for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
        local j, l = i + d[1], k + d[2]
        if j >= 0 and l >= 0 and j < NX and l < NZ then
          local o = l * NX + j
          if H[o] and not seen[o] and math.abs(H[o] - H[c]) / CELL <= 0.62 then
            seen[o] = true
            q[#q + 1] = o
          end
        end
      end
    end
    local got = {}
    for _, p in ipairs(Map.POINTS) do if seen[cellOf(p.x, p.z)] then got[#got + 1] = p.id end end
    res[side] = table.concat(got)
  end
  print(string.format("   寻路格子 %d × %d（%d 格一格），能走的 %d 格", NX, NZ, CELL, pass))
  check(res.atk == "ABC" and res.def == "ABC", "攻方到得了 " .. res.atk .. "、守方到得了 " .. res.def .. "（水深限、坡度限、石头树干都算上）")
end
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "):sub(1, 600))
T.summary()
