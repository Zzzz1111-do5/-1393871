-- 正常开车不翻车（模拟器，不开服；量地形一两分钟）：python3 tools/mock/run.py tools/mock/vehtip.lua
--   用户「把123做掉」③：车在侧坡上过了横向稳定角会翻（VehCollide.tipDeg / tiltAt，Drive.lua 每 0.1 秒量一次、撑够 TIP_HOLD 秒才翻）——
--   但「正常开」绝不能翻。这里按阿哈加尔（Map.lua 用的 hoggar）真地形量：
--   ① 所有的路（主路、支路：Map.SEGS）每 3 格量一次车压在地上歪多少：每一型车都从来没歪到自己的稳定角（多慢开、停在哪儿都不会翻）
--   ② 田野里七十来条坦克辙（Map.TRACKS：从基地、路边、据点出发的越野路线），脚下的坡不超过 0.6（31°，比这张图九成九的地方都陡）的地方
--      按 20 格 / 秒开、照 Drive.lua 撑够 TIP_HOLD 秒才翻的规矩：每一型都不翻
--   ③ 开得上去的坡（≤ 0.85，同 Drive.lua 的爬坡上限）都算上：履带车（坦克、步战车、自行火炮）都不翻（会翻的轮式车打印出来看）
--   ④ 真的陡（悬崖、火山岩柱的陡面：横坡 63° 以上）：每一型都过了稳定角（会翻）
--   先按全部型号里最短、最窄的车量（着地点挨得近：小坎量出来的侧倾最大，偏保守）；这样量会翻的型号再按它自己的长宽重新量
local R = dofile(MOCK_DIR .. "/rbx.lua")
dofile(MOCK_DIR .. "/load.lua")(R, SRC_DIR)
pcall(function() io.stdout:setvbuf("line") end)
local RS = R.services.ReplicatedStorage
local Map = R.require(RS:FindFirstChild("Map"))
local VD = R.require(RS:FindFirstChild("VehDefs"))
local VC = R.require(RS:FindFirstChild("VehCollide"))
local fails = 0
local function check(ok, what)
  print((ok and "  通过 " or "  不对 ") .. what)
  if not ok then fails = fails + 1 end
  return ok
end
check(Map.id == "hoggar", "地图是阿哈加尔（" .. tostring(Map.id) .. "）")
local t0 = os.clock()

local REF = { L = math.huge, W = math.huge }
for _, d in pairs(VD.D) do
  if d.W < REF.W then REF.W = d.W end
  if d.L < REF.L then REF.L = d.L end
end
local ids = {}
for id in pairs(VD.D) do ids[#ids + 1] = id end
table.sort(ids)

-- 一条路线每 STEP 格一个点：{ t 侧倾, s 脚下的坡 }（withSlope：要不要量脚下的坡）
local STEP, SPEED = 3, 20
local function profile(fp, pts, withSlope)
  local out = {}
  for i = 1, #pts - 1 do
    local ax, az, bx, bz = pts[i][1], pts[i][2], pts[i + 1][1], pts[i + 1][2]
    local L = math.sqrt((bx - ax) ^ 2 + (bz - az) ^ 2)
    if L > 1 then
      local yaw = math.atan(-(bx - ax), -(bz - az))
      local n = math.max(1, math.floor(L / STEP))
      for j = 0, n - 1 do
        local u = j / n
        local x, z = ax + (bx - ax) * u, az + (bz - az) * u
        out[#out + 1] = { t = VC.tiltAt(Map, fp, x, z, yaw), s = withSlope and Map.slope(x, z) or 0, x = x, z = z }
      end
    end
  end
  return out
end
local ROADS = {}
for _, s in ipairs(Map.SEGS) do ROADS[#ROADS + 1] = { { s[1], s[2] }, { s[3], s[4] } } end
local TRACKS = Map.TRACKS
-- 阿哈加尔第三版（12-01 夜：纯沙丘，没有路、没有画好的坦克辙）：① 的「路」换成车真会走的几条线——两边出生点到各据点、据点到据点
--   （只量脚下的坡不超过 0.6 的地方：沙丘的落沙坡不是「正常开」的地方）；② ③ 的越野路线照出生点、据点、交战区里随机的点两两连
local NOROADS = #ROADS == 0
if NOROADS then
  local pts = {}
  for _, side in ipairs({ "atk", "def" }) do pts[#pts + 1] = { Map.BASES[side].x, Map.BASES[side].z } end
  for _, p in ipairs(Map.POINTS) do pts[#pts + 1] = { p.x, p.z } end
  for i = 1, #pts do
    for j = i + 1, #pts do ROADS[#ROADS + 1] = { pts[i], pts[j] } end
  end
end
if not TRACKS then
  TRACKS = {}
  local sd = 20261201
  local function rnd()
    sd = (sd * 48271) % 2147483647
    return sd / 2147483647
  end
  local Z = (Map.ZONE or 8400) - 400
  for i = 1, 70 do
    local a = (i % 2 == 0) and Map.POINTS[1 + i % #Map.POINTS] or Map.BASES[(i % 4 == 1) and "atk" or "def"]
    TRACKS[i] = { { a.x, a.z }, { (rnd() * 2 - 1) * Z, (rnd() * 2 - 1) * Z } }
  end
end
check(#ROADS >= 20 and #TRACKS >= 50, string.format("%d 段路、%d 条坦克辙", #ROADS, #TRACKS))
-- 按车的长宽量的整套（量过的记着：同一个长宽只量一次）
local cache = {}
local function profiles(fp, set, withSlope)
  local key = string.format("%s|%.2f|%.2f", set == ROADS and "r" or "t", fp.L, fp.W)
  if not cache[key] then
    local all = {}
    for _, pts in ipairs(set) do all[#all + 1] = profile(fp, pts, withSlope) end
    cache[key] = all
  end
  return cache[key]
end
local function maxTilt(profs, maxS)
  local mx, at = 0, nil
  for _, p in ipairs(profs) do
    for _, q in ipairs(p) do
      if q.s <= maxS and q.t > mx then mx, at = q.t, q end
    end
  end
  return mx, at
end
-- 照 Drive.lua：歪过稳定角攒够 TIP_HOLD 秒就翻；脚下的坡超过 maxS 的点不算（那一段车上不去 / 不是正常开的地方，计时清零）
local function flips(profs, tip, maxS)
  local n, first = 0, nil
  local dt = STEP / SPEED
  for _, p in ipairs(profs) do
    local hold = 0
    for _, q in ipairs(p) do
      if q.s > maxS then
        hold = 0
      elseif q.t >= tip then
        hold = hold + dt
        if hold >= VC.TIP_HOLD then
          n = n + 1
          first = first or q
          hold = -1e9
        end
      else
        hold = 0
      end
    end
  end
  return n, first
end

print("① 路上：每一型都从来没歪到稳定角（多慢开、停在哪儿都不翻）")
do
  local RMAXS = NOROADS and 0.6 or math.huge   -- 没有路的图：只量脚下的坡 ≤ 0.6 的地方
  local refR = profiles(REF, ROADS, NOROADS)
  local refMax = maxTilt(refR, RMAXS)
  local bad, own = {}, 0
  local worst, worstId = -math.huge, nil
  for _, id in ipairs(ids) do
    local d = VD.get(id)
    local tip = VC.tipDeg(d)
    local mx, at = refMax, nil
    if refMax >= tip then   -- 按最窄的量歪到了：按它自己的长宽再量
      own = own + 1
      mx, at = maxTilt(profiles(d, ROADS, NOROADS), RMAXS)
      if mx >= tip then bad[#bad + 1] = string.format("%s（%.1f°）在 (%.0f, %.0f) 歪 %.1f°", id, tip, at.x, at.z, mx) end
    end
    if mx - tip > worst then worst, worstId = mx - tip, id end
  end
  print(string.format("    按最窄的车量最大歪 %.1f°；%d 型按自己的长宽重新量；离稳定角最近的 %s（差 %.1f°）", refMax, own, tostring(worstId), -worst))
  check(#bad == 0, string.format("%d 型车沿所有的路：都没歪到稳定角%s", #ids, (#bad > 0) and ("：" .. table.concat(bad, "；")) or ""))
end

print("② 坦克辙上一般的越野坡（脚下的坡 ≤ 0.6）：每一型都不翻")
local refT = profiles(REF, TRACKS, true)
do
  local bad, own = {}, 0
  for _, id in ipairs(ids) do
    local d = VD.get(id)
    local tip = VC.tipDeg(d)
    local n = flips(refT, tip, 0.6)
    if n > 0 then
      own = own + 1
      local n2, w = flips(profiles(d, TRACKS, true), tip, 0.6)
      if n2 > 0 then bad[#bad + 1] = string.format("%s（%.1f°）翻 %d 次，第一次在 (%.0f, %.0f) 歪 %.1f°", id, tip, n2, w.x, w.z, w.t) end
    end
  end
  print(string.format("    %d 型按自己的长宽重新量；一下子最大歪 %.1f°（小坎、坑边：撑不到 TIP_HOLD 秒）", own, (maxTilt(refT, 0.6))))
  check(#bad == 0, string.format("%d 型车沿坦克辙开：都不翻%s", #ids, (#bad > 0) and ("：" .. table.concat(bad, "；")) or ""))
end

print("③ 开得上去的坡（≤ 0.85）都算上：履带车都不翻")
do
  local badTr, info = {}, {}
  for _, id in ipairs(ids) do
    local d = VD.get(id)
    local tip = VC.tipDeg(d)
    local n = flips(refT, tip, 0.85)
    local w = nil
    if n > 0 then n, w = flips(profiles(d, TRACKS, true), tip, 0.85) end
    if n > 0 then
      info[#info + 1] = string.format("%s（%.1f°）%d 次", id, tip, n)
      if d.arch ~= "wheeled" then badTr[#badTr + 1] = string.format("%s 在 (%.0f, %.0f) 歪 %.1f°", id, w.x, w.z, w.t) end
    end
  end
  check(#badTr == 0, "坦克、步战车、自行火炮（履带车）都不翻" .. ((#badTr > 0) and ("：" .. table.concat(badTr, "；")) or ""))
  print("    在 40° 上下的陡坡上横着开会翻的轮式车：" .. ((#info > 0) and table.concat(info, "、") or "没有"))
end

print("④ 真的陡（悬崖、岩柱的陡面）：每一型都过了稳定角")
do
  local spots = {}
  math.randomseed(11)
  for _ = 1, 6000 do
    if #spots >= 5 then break end
    local x, z = (math.random() * 2 - 1) * 8000, (math.random() * 2 - 1) * 8000
    local e = 4
    local gx = (Map.ground(x + e, z) - Map.ground(x - e, z)) / (2 * e)
    local gz = (Map.ground(x, z + e) - Map.ground(x, z - e)) / (2 * e)
    if gx * gx + gz * gz > 4 then   -- 坡度 2 以上（63° 以上）
      local yaw = math.atan(gz, -gx)   -- 车头顺着等高线：横在坡上（face = (−sin yaw, −cos yaw) 和坡的梯度垂直）
      local all = true
      for _, id in ipairs(ids) do
        local d = VD.get(id)
        if VC.tiltAt(Map, d, x, z, yaw) < VC.tipDeg(d) then all = false break end
      end
      if all then spots[#spots + 1] = string.format("(%.0f, %.0f) 歪 %.0f°", x, z, (VC.tiltAt(Map, REF, x, z, yaw))) end
    end
  end
  -- 阿哈加尔第三版（纯沙丘）：最陡的落沙坡四十来度，没有 63° 以上的崖——这张图上找不到这么陡的地方就不查（翻车的规矩本身在 tools/test 里另查）
  if #spots == 0 and NOROADS then
    print("  （这张图是纯沙丘：没有 63° 以上的陡面，跳过）")
  else
    check(#spots >= 3, string.format("找到 %d 处横坡上每一型都过了稳定角：%s", #spots, table.concat(spots, "、")))
  end
end

print(string.format("（量地形一共 %.0f 秒）", os.clock() - t0))
print(fails == 0 and "全部通过" or ("不对 " .. fails .. " 处"))
TEST_CODE = (fails == 0) and 0 or 1
