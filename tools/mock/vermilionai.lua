-- 《赤桥雪谷》上电脑自己打一局（模拟器）：python3 tools/mock/run.py tools/mock/vermilionai.lua [min=6 模拟几分钟] [client=1 带客户端]
--   别的几个测试为了干净都把电脑关了；这里照正式的样子开着（电脑车 AIVeh、电脑飞机 AIAir），一个真人进服排队、坐在车里看着：
--   （默认不带客户端：模拟器的射线是一个个零件挨着试的，这张图七千来个碰撞体，客户端每帧十几条射线——带上客户端模拟一分钟要算十分钟；
--     client=1 带上客户端跑，顺带看客户端在对局里有没有报错，时间给短一点：min=1）
--   ① 开战后两边都派出电脑车，从自己那边的车场出（北、南两处）
--   ② 打几分钟：电脑车往据点开（离目标越来越近）、有车进了据点的圈、有据点被占；没有车掉进河里（深水）、没有车开出谷地
--   ③ 电脑飞机：两边都派得出，在山顶以上飞，头两分钟没有撞山的
--   ④ 中途把红桥炸断：电脑车改走别的桥 / 浅滩（没有车停在断桥的缺口里），再打一阵没有报错
--   ⑤ 整局没有脚本报错
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R = T.R
local check = T.check
local V3 = R.Vector3.new
local MIN = tonumber(TEST_ARGS:match("min=(%d+)")) or 6
local CLIENT = TEST_ARGS:match("client=1") ~= nil
local VER
do
  local f = assert(io.open(SRC_DIR .. "/ReplicatedStorage/MapVermilion.lua"))
  VER = f:read("a"):match('Map%.TERRAIN_VER = "([^"]+)"')
  f:close()
end

-- 照正式的流程：进服在机库里、点「开战」排队（WtMatch），等够时间人不够补电脑，开准备阶段、开战
T.wtMode, T.matchMode = true, true
T.mapName = "vermilion"
R.workspace.Terrain:SetAttribute("Baked", "vermilion|" .. tostring(VER))
local G = T.boot()
T.runUntil(function() return G.worldReady end, 900)
local me = T.join("P1", 9961, CLIENT)
T.runUntil(function() return G.round ~= nil and G.P[me] ~= nil end, 30)
local P = G.P[me]
local Map = G.Map
print("〇 排队、开战")
check(G.round.phase == "queue", "开服在匹配阶段（" .. tostring(G.round.phase) .. "）")
-- 带一辆顶级的主战坦克排队（99A，战斗等级 11.7）：电脑车照这一局的战斗等级挑型号（用开局那辆 T-26 排的话两边全是一级的老坦克，
--   一小时二十几公里，六分钟开不到据点，路上就被电脑直升机打光了）
T.actAs(me, "redeem", "Zhengyongshuo")   -- 全部解锁
R.run(1)
T.actAs(me, "treeLineup", "cn", { "cn_99a" })
R.run(0.5)
local key = G.treeLineup(P)[1]
check(key == "cn_99a", "出击阵容里是 99A（" .. tostring(key) .. "）")
T.actAs(me, "matchJoin", key)
R.run(0.5)
check(P.queued == key, "排上了")
T.runUntil(function() return G.round.phase ~= "queue" end, (G.Config.Match and G.Config.Match.wait or 60) + 30)
check(G.round.phase == "prep" or G.round.phase == "battle", "匹配到了、进准备阶段（" .. tostring(G.round.phase) .. "）")
T.runUntil(function() return P.vehicle ~= nil end, 30)
R.run(1, 0.1)
-- 真人：坐进了自己点的车，车在自己那一边的车场里、在陆地上、朝着战场
local myVeh = P.vehicle
check(myVeh ~= nil and myVeh.alive, "真人坐进了自己点的车（" .. tostring(myVeh and myVeh.def and myVeh.def.id) .. "，队伍 " .. tostring(P.team) .. "）")
if myVeh then
  local p = myVeh.root.CFrame.Position
  local B = Map.BASES and Map.BASES[P.team]
  local h = Map.height(p.X, p.Z)
  check(h > -1 and math.abs(p.Y - h) < 12, string.format("车在地面上（车 %.1f、地面 %.1f）", p.Y, h))
  check(B ~= nil and p.X * B.x > 0, string.format("在自己那一边（车 x = %.0f、基地 x = %.0f）", p.X, B and B.x or 0))
  local look = myVeh.root.CFrame.LookVector
  check(look.X * (-p.X) > 0, string.format("车头朝着战场（朝向 x = %.2f）", look.X))
end
T.runUntil(function() return G.round.phase == "battle" end, 200)
check(G.round.phase == "battle", "开战了（" .. tostring(G.round.phase) .. "）")
local AMPH = {}
local function posOf(e) return e.root.CFrame.Position end
local function goalOf(e)
  for _, p in ipairs(Map.POINTS) do if p.id == e.ai.goal then return p end end
end
local function vehs(team)
  local out = {}
  for _, e in ipairs(G.aiVehicles or {}) do
    if e.alive and e.ai and (team == nil or e.team == team) then out[#out + 1] = e end
  end
  return out
end
local function airs(team)
  local out = {}
  for _, e in ipairs(G.aiAircraft or {}) do
    if e.alive and e.ai and (team == nil or e.team == team) then out[#out + 1] = e end
  end
  return out
end

print("① 两边派出电脑车")
T.runUntil(function() return #vehs("atk") > 0 and #vehs("def") > 0 end, 90)
local nA, nD = #vehs("atk"), #vehs("def")
check(nA > 0 and nD > 0, string.format("两边都有电脑车（攻方 %d 辆、守方 %d 辆）", nA, nD))
-- 出车的地方：自己那一边的车场里（Map.PADS 那四处），在陆地上、不在水里
local badSpawn = 0
for _, e in ipairs(vehs()) do
  local p = posOf(e)
  local h = Map.height(p.X, p.Z)
  if h < -1 or math.abs(p.X) > 5600 or math.abs(p.Z) > 5600 then badSpawn = badSpawn + 1 end
  local side = (e.team == "atk") and -1 or 1
  local B = Map.BASES and Map.BASES[e.team]
  if B and (p.X - 0) * (B.x - 0) < 0 then badSpawn = badSpawn + 1 end   -- 出在了河对面
  local _ = side
end
check(badSpawn == 0, "都出在自己那一边的陆地上（不对的 " .. badSpawn .. "）")

-- 一路记：每辆车到目标的距离、最近到过多近；掉进深水的、开出谷地的
local seen = {}        -- [e] = { d0, dMin, goal, moved, p0 }
local wet, out, wetNames = 0, 0, {}
local minUp, minUpAt, tipped = 1, "", 0
local function sample()
  for _, e in ipairs(vehs()) do
    local p = posOf(e)
    local g = goalOf(e)
    local s = seen[e]
    if not s then
      s = { p0 = p, d0 = g and math.sqrt((p.X - g.x) ^ 2 + (p.Z - g.z) ^ 2) or 0, dMin = 1e9, moved = 0, last = p, id = e.def.id, team = e.team }
      seen[e] = s
    end
    if g then
      local d = math.sqrt((p.X - g.x) ^ 2 + (p.Z - g.z) ^ 2)
      if d < s.dMin then s.dMin = d end
    end
    s.moved = s.moved + (p - s.last).Magnitude
    s.last = p
    -- 深水：地面（含桥面）在水面以下 3 格多、车又不是两栖的
    local h = Map.height(p.X, p.Z)
    local amph = e.def.amph or e.def.amphibious or e.def.swim
    if h < -3.2 and not amph then
      wet = wet + 1
      wetNames[#wetNames + 1] = string.format("%s(%.0f,%.0f 高 %.1f)", e.def.id, p.X, p.Z, h)
    end
    if math.abs(p.X) > 5650 or math.abs(p.Z) > 5650 then out = out + 1 end
    -- 车身歪得厉害（上轴离竖直 50° 以上）：多半是半个车身探出桥边 / 卡在坎上
    local up = e.root.CFrame.UpVector.Y
    if up < minUp then minUp, minUpAt = up, string.format("%s(%.0f,%.0f)", e.def.id, p.X, p.Z) end
    if up < 0.64 then tipped = tipped + 1 end
  end
end
-- 据点占到几成了（征服：s.cap −1 ~ 1；电脑车占点只算 0.35 个人，一辆车从没人占到占下来要两分多钟）
local maxCap = 0
local function capNow()
  for _, p in ipairs(Map.POINTS) do
    local s = G.points and G.points[p.id]
    local c = s and math.abs(s.cap or s.prog or 0) or 0
    if c > maxCap then maxCap = c end
  end
end
local function owners()
  local t = {}
  for _, p in ipairs(Map.POINTS) do
    local s = G.points and G.points[p.id]
    t[#t + 1] = p.id .. "=" .. tostring(s and s.owner or "?")
  end
  return table.concat(t, " ")
end
local function inRing()
  local n = 0
  for _, e in ipairs(vehs()) do
    for _, p in ipairs(Map.POINTS) do
      local q = posOf(e)
      local r = (Map.pointR and Map.pointR(p.id)) or Map.POINT_R or 80
      if (q.X - p.x) ^ 2 + (q.Z - p.z) ^ 2 < r * r then n = n + 1 break end
    end
  end
  return n
end

print("② 打 " .. MIN .. " 分钟")
local everRing, capN = 0, 0
G.on("captured", function() capN = capN + 1 end)
local airSeen, airLow, airMin = { atk = 0, def = 0 }, 0, 1e9
local airDied, airDiedWhy = 0, {}
local airKnown = {}
local function sampleAir()
  for _, e in ipairs(G.aiAircraft or {}) do
    if e.ai and not airKnown[e] then
      airKnown[e] = { t0 = R.clock(), role = e.ai.role, team = e.team }
      airSeen[e.team] = airSeen[e.team] + 1
    end
  end
  for e, s in pairs(airKnown) do
    if e.alive then
      local p = posOf(e)
      local agl = p.Y - Map.height(p.X, p.Z)
      if agl < airMin then airMin = agl end
      if agl < 30 and s.role ~= "heli" then airLow = airLow + 1 end
    elseif not s.dead then
      s.dead = R.clock() - s.t0
      -- 自己撞的（Air.lua crash()：crashWhy = "crash" 撞地 / "blast" 出界读完秒）、之前又没挨过打（lastHitBy）：不是被打下来的
      if e.crashWhy and not e.lastHitBy then
        airDied = airDied + 1
        local q = e.root and e.root.CFrame.Position
        airDiedWhy[#airDiedWhy + 1] = string.format("%s %s %s（%.0f, %.0f, %.0f）", tostring(e.def and e.def.id), tostring(s.role), tostring(e.crashWhy), q and q.X or 0, q and q.Y or 0, q and q.Z or 0)
      end
    end
  end
end
local half = math.floor(MIN * 60 / 2)
local t = 0
while t < half do
  R.run(5, 0.1)
  t = t + 5
  sample()
  sampleAir()
  capNow()
  everRing = math.max(everRing, inRing())
  if t % 60 == 0 then
    print(string.format("   %3d 秒：电脑车 攻 %d / 守 %d、在圈里 %d、据点 %s、飞机 攻 %d / 守 %d", t, #vehs("atk"), #vehs("def"), inRing(), owners(), #airs("atk"), #airs("def")))
  end
end
local nearer, total, movedN = 0, 0, 0
for _, s in pairs(seen) do
  total = total + 1
  if s.dMin < s.d0 - 150 or s.dMin < 320 then nearer = nearer + 1 end
  if s.moved > 200 then movedN = movedN + 1 end
end
check(total >= 4, "出过的电脑车 " .. total .. " 辆")
check(movedN >= total * 0.75, string.format("大多数都开动了（%d / %d 辆开了两百格以上）", movedN, total))
check(nearer >= total * 0.6, string.format("往据点开：%d / %d 辆离目标近了（近了 150 格以上，或者到了跟前）", nearer, total))
check(everRing > 0, "有电脑车进了据点的圈（同时最多 " .. everRing .. " 辆）")
check(wet == 0, "没有车掉进深水（" .. wet .. " 次：" .. table.concat(wetNames, "、", 1, math.min(#wetNames, 4)) .. "）")
check(out == 0, "没有车开出谷地（" .. out .. " 次）")
check(tipped == 0, string.format("没有歪得厉害的车（最歪的 %s：上轴的竖直分量 %.2f；歪过 50° 的 %d 次）", minUpAt, minUp, tipped))

print("③ 电脑飞机")
check(airSeen.atk > 0 and airSeen.def > 0, string.format("两边都派过电脑飞机（攻方 %d 架次、守方 %d 架次）", airSeen.atk, airSeen.def))
check(airDied == 0, "没有自己撞山、飞出界的（" .. airDied .. " 架：" .. table.concat(airDiedWhy, "；") .. "）")
check(airLow == 0, string.format("固定翼没有贴到地上的（离地最低 %.0f 格；离地不到 30 格的 %d 次）", airMin, airLow))

print("④ 把红桥炸断，再打一半")
local before = owners()
check(G.vpBridgeCollapse ~= nil, "有炸桥的口子")
if G.vpBridgeCollapse then G.vpBridgeCollapse(2, nil) end
R.run(1, 0.1)
check(Map.BRIDGE_DOWN[2] == true, "红桥断了")
R.run(3, 0.1)
do
  local nB, badB = 0, {}
  for _, e in ipairs(vehs()) do
    if e.ai.goal == "B" and e.ai.hold then
      nB = nB + 1
      local h = e.ai.hold
      if not Map.isLand(h.X, h.Z) or math.sqrt(h.X ^ 2 + h.Z ^ 2) > 301 then badB[#badB + 1] = string.format("%s 守在 (%.0f, %.0f)", e.def.id, h.X, h.Z) end
    end
  end
  check(#badB == 0, string.format("去 B 的 %d 辆车：守的位置都在放大了的圈里、陆地上（不对的：%s）", nB, table.concat(badB, "；")))
end
local gapN = 0
t = 0
while t < half do
  R.run(5, 0.1)
  t = t + 5
  sample()
  sampleAir()
  capNow()
  -- 停在断桥缺口里的（桥面那一块、现在是水）
  for _, e in ipairs(vehs()) do
    local p = posOf(e)
    if math.abs(p.Z) < 60 and math.abs(p.X) < 200 and Map.height(p.X, p.Z) < -3.2 then gapN = gapN + 1 end
  end
  if t % 60 == 0 then
    print(string.format("   %3d 秒：电脑车 攻 %d / 守 %d、在圈里 %d、据点 %s、飞机 攻 %d / 守 %d", t, #vehs("atk"), #vehs("def"), inRing(), owners(), #airs("atk"), #airs("def")))
  end
end
check(gapN == 0, "桥断了以后没有车开进缺口（" .. gapN .. " 次）")
check(tipped == 0, string.format("还是没有歪得厉害的车（最歪的 %s：%.2f）", minUpAt, minUp))
check(wet == 0, "还是没有车掉进深水（" .. wet .. " 次：" .. table.concat(wetNames, "、", 1, math.min(#wetNames, 4)) .. "）")
print(string.format("   占点 %d 次、进度最高到过 %.0f%%；开头 %s → 现在 %s；这一局 %s", capN, maxCap * 100, before, owners(), tostring(G.round and G.round.phase)))
check(capN > 0 or maxCap > 0.2, string.format("这几分钟里有据点在被占（占下来 %d 次；进度最高 %.0f%%）", capN, maxCap * 100))

print("⑤ 没有报错")
T.summary()
