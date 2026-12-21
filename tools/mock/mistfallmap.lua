-- 《雾冠河谷》的地图数据（不开服，几秒）：python3 tools/mock/run.py tools/mock/mistfallmap.lua
--   ① 地形函数对着 Python 那份同样的算法（tools/mistfall/mist_place.py data 算的参考点 mistfall_ref.lua）一个数不差；非数的坐标不报错
--   ② 地图模块：换得过去、不进投票列表；据点、出车位、直升机位都在干的平地上；水面在 0
--   ③ 路：codex 的六条路线最深蹚多深（都在 Map.WADE 以内）；路上不压石头、树干
--   ④ 挡东西的零件：数目、占地、视线、寻路
--   ⑤ 从两边基地都开得到三个据点（照寻路的格子、水深限、坡度限、石头树干灌一遍）
--   ⑥ 撞得倒的树（小树、椰树）：棵数、树根在地面上、Map.treesNear 找得到、不算进寻路的障碍；出车位上没有树
--   ⑦ 大灌木挡视线：隔着一丛看不见、从上面看得见、人就蹲在灌木边上不算挡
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
  -- 路上的坡：电脑车的寻路把 0.85 以上的陡坡当不通（Map.NAV_SLOPE）——codex 的路线不该走在这种坡上
  local steepN, smax = 0, 0
  for _, r in ipairs(Map.ROADS) do
    for i = 2, #r.x do
      local ax, az, bx, bz = r.x[i - 1], r.z[i - 1], r.x[i], r.z[i]
      local n = math.max(1, math.floor(math.sqrt((bx - ax) ^ 2 + (bz - az) ^ 2) / 4))
      for k = 0, n do
        local sl = Map.slope(ax + (bx - ax) * k / n, az + (bz - az) * k / n)
        if sl > smax then smax = sl end
        if sl > Map.NAV_SLOPE then steepN = steepN + 1 end
      end
    end
  end
  print(string.format("   路上最陡的地方坡度 %.2f；比寻路的坡度限（%.2f）陡的点 %d 个", smax, Map.NAV_SLOPE, steepN))
  check(steepN / tot < 0.01, "路上基本没有电脑车上不去的陡坡")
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
  check(#Map.OBS == 2125 and n[1] == 1101 and n[2] == 964 and n[3] == 0 and n[4] == 0 and n[5] == 60,
    string.format("2125 个：石灰岩 %d、大树 %d、石柱 %d（小树、椰树不在这里：撞得倒，见 ⑥）", n[1], n[2], n[5]))
  check(bad == 0 and rmax < 8, string.format("占地、上下都算得出（树干占地半径最大 %.1f 格）", rmax))
  local q = nil
  for _, o in ipairs(Map.OBS) do if o.k == 1 and o.r > 8 and math.abs(o.x) < 900 and math.abs(o.z) < 600 and o.top - o.y0 > 12 then q = o break end end
  check(q ~= nil, "河谷里找得到一块大石头")
  if q then
    local mid = (q.y0 + q.top) / 2
    check(Map.rockAt(q.x, q.z, 0) ~= nil and Map.navBlocked(q.x, q.z), "石头正中：rockAt、navBlocked 都认")
    check(Map.bldAt(q.x, q.z, 6) ~= nil and Map.bldAt(q.x + q.r + 3, q.z, 6) ~= nil and Map.bldAt(q.x + q.r + 4.5, q.z, 6) == nil,
      "Map.bldAt（电脑车问前面有没有实心的东西）：石头里、车身蹭进去 2.5 格以上算有，再远不算")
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
  -- 陡坡不算能走的（Map.NAV_SLOPE）：能走的格里没有比它陡的
  local steep = 0
  for c, _ in pairs(H) do
    local i, k = c % NX, math.floor(c / NX)
    if Map.slope(NB.x0 + (i + 0.5) * CELL, NB.z0 + (k + 0.5) * CELL) > Map.NAV_SLOPE then steep = steep + 1 end
  end
  check(steep == 0 and Map.NAV_SLOPE == 0.85, "能走的格里没有坡度 0.85 以上的陡坡（" .. steep .. "）")
  check(res.atk == "ABC" and res.def == "ABC", "攻方到得了 " .. res.atk .. "、守方到得了 " .. res.def .. "（水深限、坡度限、石头树干都算上）")
end
print("⑥ 撞得倒的树")
do
  local TR = Map.TREES
  local nk = { sapling = 0, palm = 0 }
  local bad, off, worst = 0, 0, 0
  for id, t in ipairs(TR) do
    nk[t.k] = (nk[t.k] or 0) + 1
    if t.id ~= id or not (t.r > 0.7 and t.r < 2.6 and t.h > 8 and t.h < 90 and t.s > 0 and t.s <= 1) then bad = bad + 1 end
    local e = math.abs(t.y - Map.ground(t.x, t.z))
    if e > worst then worst = e end
    if e > 6 then off = off + 1 end
  end
  check(#TR == 710 and Map.TREE_N == 710 and nk.sapling == 535 and nk.palm == 175, string.format("710 棵：小树 %d、椰树 %d", nk.sapling, nk.palm))
  check(bad == 0, "每棵的编号、树干半径、树高、大小都在数")
  check(off == 0, string.format("树根都在地面上下（离地形函数的高最多差 %.1f 格；树根插在土里一点）", worst))
  -- treesNear：每一棵都找得到自己；和挨个量出来的一样
  local miss, buf = 0, {}
  for _, t in ipairs(TR) do
    local found = false
    for _, q in ipairs(Map.treesNear(t.x, t.z, 1, buf)) do if q == t then found = true end end
    if not found then miss = miss + 1 end
  end
  check(miss == 0, "Map.treesNear：在每棵树的位置都找得到它自己")
  local diff = 0
  for i = 1, 300 do
    local x, z, r = (i * 7919) % 2200 - 1100, (i * 104729) % 1500 - 750, 20 + (i % 5) * 15
    local got = #Map.treesNear(x, z, r, buf)
    local want = 0
    for _, t in ipairs(TR) do if (t.x - x) ^ 2 + (t.z - z) ^ 2 < (r + t.r) ^ 2 then want = want + 1 end end
    if got ~= want then diff = diff + 1 end
  end
  check(diff == 0, "Map.treesNear 和挨个量的结果一样（300 处）")
  -- 树不算寻路的障碍（电脑车直接撞过去）；出车位、据点正中没有树
  local blocked = 0
  for _, t in ipairs(TR) do
    local q = Map.obsAt(t.x, t.z, 0)
    if q and math.abs(q.x - t.x) < 0.5 and math.abs(q.z - t.z) < 0.5 then blocked = blocked + 1 end
  end
  check(blocked == 0, "树自己不在挡车的那张表里")
  local onPad = {}
  for _, side in ipairs({ "atk", "def" }) do
    for kind, list in pairs(Map.PADS[side]) do
      for _, q in ipairs(list) do
        if #Map.treesNear(q.x, q.z, 16, buf) > 0 then onPad[#onPad + 1] = string.format("%s %s (%d, %d)", side, kind, q.x, q.z) end
      end
    end
  end
  check(#onPad == 0, "出车位 16 格以内没有树（" .. table.concat(onPad, "；") .. "）")
  local inPlay = 0
  for _, t in ipairs(TR) do if math.abs(t.x) < 1130 and math.abs(t.z) < 776 then inPlay = inPlay + 1 end end
  print(string.format("   能开到的范围里有 %d 棵", inPlay))
end

print("⑦ 大灌木挡视线")
do
  local SF = Map.SOFT
  check(#SF == 1493, "1493 丛（" .. #SF .. "）")
  -- 找一丛两边开阔的：视线（高度取灌木中心往上一点）沿东西向穿过它，地形、石头不挡，线上也没有别的灌木
  local s, sy = nil, nil
  local D = 40
  local nClear = 0
  for _, q in ipairs(SF) do
    if q.hy > 3 and math.abs(q.x) < 1100 and math.abs(q.z) < 760 then
      for _, k in ipairs({ 0.8, 0.5, 0.2 }) do
        local y = q.y + q.hy * k
        local clear = true
        for dx = -D, D, 4 do
          if Map.ground(q.x + dx, q.z) > y - 0.3 or Map.obsAt(q.x + dx, q.z, 0) then clear = false break end
        end
        if clear then
          nClear = nClear + 1
          local others = 0
          for _, o in ipairs(SF) do
            if o ~= q and math.abs(o.z - q.z) < o.r + 4 and math.abs(o.x - q.x) < D + o.r and math.abs(o.y - y) < o.hy + 8 then others = others + 1 end
          end
          if others == 0 then s, sy = q, y break end
        end
      end
      if s then break end
    end
  end
  if not s then print("   地形不挡的候选 " .. nClear .. " 个，都有别的灌木挨着") end
  check(s ~= nil, "找得到一丛两边开阔的灌木")
  if s then
    local y = sy
    print(string.format("   拿 (%.0f, %.0f) 那一丛测：挡视线的半径 %.1f 格、上下 ±%.1f 格", s.x, s.z, s.r, s.hy))
    check(Map.softHit(V3(s.x - D, y, s.z), V3(s.x + D, y, s.z)) == s, "视线从正中穿过：softHit 认出这一丛")
    check(not Map.lineClear(V3(s.x - D, y, s.z), V3(s.x + D, y, s.z), 10), "隔着灌木丛：lineClear 说看不见")
    check(Map.softHit(V3(s.x - D, s.y + s.hy + 6, s.z), V3(s.x + D, s.y + s.hy + 6, s.z)) == nil, "从灌木顶上过：不挡")
    check(Map.softHit(V3(s.x - D, y, s.z + s.r + 3), V3(s.x + D, y, s.z + s.r + 3)) == nil, "从旁边擦过去：不挡")
    check(Map.softHit(V3(s.x - 5, y, s.z), V3(s.x + D, y, s.z)) == nil, "人就蹲在灌木里往外看：不挡（两头各让开 14 格）")
    check(Map.softHit(V3(s.x - D, y, s.z), V3(s.x + 5, y, s.z)) == nil, "目标紧贴着灌木：不挡")
  end
  -- 坦克车长的眼睛（离地 7 格）平着看：多少丛挡得住（矮的灌木挡不住，本来就该这样）
  local tall = 0
  for _, q in ipairs(SF) do
    if math.abs(Map.ground(q.x, q.z) + 7 - q.y) < q.hy then tall = tall + 1 end
  end
  print(string.format("   %d 丛里够高、挡得住坦克平视（眼睛离地 7 格）的 %d 丛", #SF, tall))
  check(tall > 150, "挡得住坦克平视的灌木不少于 150 丛")
  -- 两边基地之间沿着主路看：不该全程都被灌木挡死（每条主路上相邻两个拐点之间看得见的比例）
  local seg, clear = 0, 0
  for _, r in ipairs(Map.ROADS) do
    if r.main then
      for i = 2, #r.x do
        local a = V3(r.x[i - 1], Map.ground(r.x[i - 1], r.z[i - 1]) + 7, r.z[i - 1])
        local b = V3(r.x[i], Map.ground(r.x[i], r.z[i]) + 7, r.z[i])
        seg = seg + 1
        if not Map.softHit(a, b) then clear = clear + 1 end
      end
    end
  end
  print(string.format("   主路上相邻拐点之间 %d 段里 %d 段不被灌木挡", seg, clear))
  check(clear / seg > 0.6, "主路上大半段视线不被灌木挡")
  local t1, n = os.clock(), 0
  for i = 1, 20000 do
    local x, z = (i * 7919) % 2000 - 1000, (i * 104729) % 1400 - 700
    Map.softHit(V3(x, 30, z), V3(x + 400, 30, z + 300))
    n = n + 1
  end
  local us = (os.clock() - t1) / n * 1e6
  check(us < 400, string.format("查一次 500 格长的视线 %.0f 微秒（纯 Lua 测试台）", us))
end
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "):sub(1, 600))
T.summary()
