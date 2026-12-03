-- 爆炸分拍、带火的碎块（模拟器）：python3 tools/mock/run.py tools/mock/blastfx.lua
--   用户 12-03「现在爆炸的特效不够丰富 要炮弹击中先有火花 再有各种 以及拖着火光和火花四处炸射出去的一堆零件 要能在光电吊舱清晰看清」
--   ① 榴弹落地：第一拍只有白闪 + 先迸出去的火星（eFrag），火、土、烟晚 BX.LEAD 秒才出来；带火的碎块跟着炸出去
--   ② 破甲弹打在车上：第一拍白闪 + 金属火星 + 射流；之后才是灰烟；碎块顺着装甲面朝外
--   ③ 半空炸：第一拍白闪 + 往四面八方的火星；之后火球、黑烟
--   ④ 炮弹打在钢甲上（服务器的 spark）：三拍——白闪 + 顺着法线的一把 + 贴着装甲面的一圈 → 又大又慢的几颗 + 一小团烟 + 带火的小碎块 → 再滋两三下
--   ⑤ 碎块自己飞：往四面八方、抛物线、落地弹、停住接着烧、烧完凉下去、留一会儿收掉；身上拖火光（亮带）、掉火星
--   ⑥ 上限；残骸没了一起收
--   ⑦ 坦克殉爆（近处）：先白闪 + 火星（往上一股、往四周一圈），大火球晚 LEAD 秒；钢板碎块拖火光、掉火星；带火的碎块八九块
--   远处（吊舱里）那一层另见 tools/mock/farboom.lua
local T = dofile(MOCK_DIR .. "/common.lua")
local R, V3, CF = T.R, T.V3, T.CF
local check = T.check

local G = T.boot()
G.Config.Wt = G.Config.Wt or {}
G.Config.Wt.wreckKeep = 600
G.fortsHold, G.navyNoAI, G.aiVehOff = true, true, true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
if G.botsClear then G.botsClear() end
local me = T.join("P1", 8401, true)
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 30)
local P = G.P[me]
P.team = "def"
me.Team = G.TEAM.def
me.Neutral = false
me:SetAttribute("Side", "def")
G.pushOne(P)
R.run(1)
local C = T.C
if C.menuShown and C.menuShown() then C.menuEnter() end
T.actAs(me, "deploy", "rifle", "base")
R.run(1.5)
local Map = G.Map
local VL, SH = C.vfx, C.shards
check(VL ~= nil and SH ~= nil and C.farFx ~= nil, "特效库、带火的碎块、远处那一层都起来了")
local FXF = R.workspace:FindFirstChild("ClientFx")
local cam = R.workspace.CurrentCamera
local hp = me.Character.HumanoidRootPart.Position
local function spot(r)
  for k = 0, 35 do
    local a = k / 36 * math.pi * 2
    local x, z = hp.X + math.cos(a) * r, hp.Z + math.sin(a) * r
    if Map.isLand(x, z) and Map.slope(x, z) < 0.15 then return x, z end
  end
  return hp.X + r, hp.Z
end
local function groundAt(x, z) return V3(x, Map.ground(x, z) + 0.5, z) end
local function camAt(p, d) cam.CFrame = R.CFrame.lookAt(p + V3(0, d * 0.25, d), p) cam.FieldOfView = 70 end
-- 这一段时间里喷了哪几层（名字 → 次数）
local function logged(f, secs)
  VL.logOn = true
  VL.log = {}
  if f then f() end
  if secs and secs > 0 then R.run(secs) end
  local names, list = {}, VL.log
  for _, x in ipairs(list) do names[x.name] = (names[x.name] or 0) + 1 end
  VL.log = {}
  return names, list
end
local function keys(t)
  local o = {}
  for k in pairs(t) do o[#o + 1] = k end
  table.sort(o)
  return table.concat(o, ",")
end
local LEAD = 0.045
local function shardParts()
  local n, glow, spark = 0, 0, 0
  for _, p in ipairs(FXF:GetChildren()) do
    if p.Name == "Shard" and p.CFrame.Position.Y > -1000 then
      n = n + 1
      local g, s = p:FindFirstChild("Glow"), p:FindFirstChild("Sparks")
      if g and g.Enabled then glow = glow + 1 end
      if s and s.Rate > 0 then spark = spark + 1 end
    end
  end
  return n, glow, spark
end

print("① 榴弹落地：火星先出，火、土、烟晚一拍")
do
  local x, z = spot(70)
  local at = groundAt(x, z)
  camAt(at, 110)
  SH.clear()
  local n0 = logged(function() R.as("client", function() C.boom(at, 0.96, "shell", "d", V3(0.3, -1, 0), "he", 9.6) end) end)
  check(n0.eFlash and n0.eFrag and not n0.eCore and not n0.eBurst and not n0.eCol and not n0.eSoot,
    "第一拍（同一帧）：只有白闪 + 先迸出去的火星（" .. keys(n0) .. "）")
  local b0 = SH.count()
  local n1 = logged(nil, LEAD + 0.03)
  check(n1.eCore and n1.eBurst and n1.eCol and n1.eSoot and n1.eRing and not n1.eFrag,
    "第二拍（" .. LEAD .. " 秒以后）：白热的芯、火、土柱、黑烟、扬尘圈（" .. keys(n1) .. "）")
  local nb = SH.count()
  local np, ng, ns = shardParts()
  check(b0 == 0 and nb >= 2 and np == nb and ng == nb and ns == nb,
    string.format("带火的碎块跟着火一起炸出去：%d 块，都是真零件（%d）、拖着火光（%d 条亮带）、掉着火星（%d 个发射器在喷）", nb, np, ng, ns))
end

print("② 破甲弹打在车上")
do
  local x, z = spot(80)
  local at = groundAt(x, z) + V3(0, 6, 0)
  camAt(at, 100)
  SH.clear()
  local dv = V3(1, -0.2, 0).Unit
  local n0 = logged(function() R.as("client", function() C.boom(at, 0.6, "shell", "a", dv, "heat", 6) end) end)
  check(n0.eFlash and n0.eMetal and n0.eJet and not n0.eGrey and not n0.eBurst, "第一拍：白闪 + 金属火星 + 射流（" .. keys(n0) .. "）")
  local n1 = logged(nil, LEAD + 0.03)
  check(n1.eGrey and n1.eBurst and not n1.eCol and not n1.eMetal, "第二拍：火、灰烟，没有土柱（" .. keys(n1) .. "）")
  -- 6 格的破甲弹不到 7 格：不崩碎块；榴弹打在车上（r 9.6）崩两三块，顺着装甲面朝外（迎着来弹）
  SH.clear()
  logged(function() R.as("client", function() C.boom(at, 0.96, "shell", "a", dv, "he", 9.6) end) end, LEAD + 0.03)
  local outN = 0
  for _, b in ipairs(SH.list()) do if b.v:Dot(-dv) > 0 or b.v.Y > 0 then outN = outN + 1 end end
  check(SH.count() >= 2 and SH.count() <= 4 and outN == SH.count(), string.format("榴弹打在车上：%d 块碎块，都朝外 / 朝上（%d）", SH.count(), outN))
end

print("③ 半空炸")
do
  local x, z = spot(80)
  local at = groundAt(x, z) + V3(0, 90, 0)
  camAt(at, 120)
  SH.clear()
  local n0 = logged(function() R.as("client", function() C.boom(at, 1.0, "msl", nil, nil, nil, 12) end) end)
  check(n0.eFlash and n0.eSparkA and not n0.eBall and not n0.eAirSoot, "第一拍：白闪 + 往四面八方的火星（" .. keys(n0) .. "）")
  local n1 = logged(nil, LEAD + 0.03)
  check(n1.eBall and n1.eAirSoot and not n1.eSparkA, "第二拍：火球、黑烟（" .. keys(n1) .. "）")
  local down = 0
  for _, b in ipairs(SH.list()) do if b.v.Y < 0 then down = down + 1 end end
  check(SH.count() >= 2, string.format("半空的碎块往四面八方（%d 块，其中 %d 块往下）", SH.count(), down))
end

print("④ 炮弹打在钢甲上（服务器的 spark）：三拍")
do
  local x, z = spot(60)
  local at = groundAt(x, z) + V3(0, 5, 0)
  camAt(at, 60)
  SH.clear()
  local nrm = V3(0, 0.2, 1).Unit
  local n0, L0 = logged(function() R.as("client", function() C.onFx({ { k = "spark", p = at, n = nrm, h = "a", s = 2.1 } }) end) end)
  check(n0.hsFlash and n0.hsSpark and n0.hsRing and not n0.hsLong and not n0.hsPuff and not n0.hsSpurt,
    "第一拍：白闪 + 顺着法线的一把 + 贴着装甲面的一圈（" .. keys(n0) .. "）")
  local ringUp = nil
  for _, e in ipairs(L0) do if e.name == "hsRing" then ringUp = e.up end end
  check(ringUp ~= nil and ringUp:Dot(nrm) > 0.99, string.format("那一圈贴着装甲面（发射面的法线跟装甲面法线同向 %.3f）", ringUp and ringUp:Dot(nrm) or -1))
  local n1 = logged(nil, 0.07)
  check(n1.hsLong and n1.hsPuff and not n1.hsSpark, "第二拍（0.04 秒）：又大又慢的几颗 + 一小团烟（" .. keys(n1) .. "）")
  check(SH.count() == 3, "崩出三块带火的小碎块（" .. SH.count() .. "）")
  local n2 = logged(nil, 0.3)
  check((n2.hsSpurt or 0) >= 2, "第三拍：弹着点再滋两三下（" .. tostring(n2.hsSpurt) .. " 下）")
  check(C.hitSparkN >= 1, "分拍的那一套跑了（" .. tostring(C.hitSparkN) .. " 次）")
end

print("⑤ 碎块自己飞")
do
  local x, z = spot(90)
  local at = groundAt(x, z) + V3(0, 3, 0)
  camAt(at, 140)
  SH.clear()
  local st0 = { bounce = SH.stat.bounce, rest = SH.stat.rest }
  local bits
  R.as("client", function() bits = SH.burst(at, { n = 12, big = 2, v0 = 38, v1 = 98, burn = { 2.5, 4 }, keep = 4 }) end)
  check(#bits == 12 and SH.count() == 12, "炸出 12 块")
  local quad = {}
  for _, b in ipairs(bits) do quad[(b.v.X >= 0 and 1 or 0) * 2 + (b.v.Z >= 0 and 1 or 0)] = true end
  local nq = 0
  for _ in pairs(quad) do nq = nq + 1 end
  check(nq == 4, "往四面八方（四个象限都有，" .. nq .. "）")
  local np, ng, ns = shardParts()
  check(np == 12 and ng == 12 and ns == 12, string.format("近处：12 个真零件、12 条火光亮带、12 个火星发射器（%d / %d / %d）", np, ng, ns))
  local smokeN = 0
  for _, b in ipairs(bits) do if b.rig and b.rig.smoke and b.rig.smoke.Enabled then smokeN = smokeN + 1 end end
  check(smokeN >= 5, "一半以上再拖一道黑烟带（" .. smokeN .. "）")
  R.run(0.6)
  local far, top = 0, 0
  for _, b in ipairs(bits) do
    local d = b.p - at
    if math.sqrt(d.X * d.X + d.Z * d.Z) > 5 then far = far + 1 end
    if d.Y > top then top = d.Y end
  end
  check(far >= 10 and top > 8, string.format("0.6 秒：飞出去了（%d 块离开 5 格以上、最高 %.0f 格）", far, top))
  -- 零件跟着算出来的位置走
  local b1 = bits[1]
  check(b1.rig and (b1.rig.part.CFrame.Position - b1.p).Magnitude < 0.01, "真零件跟着走")
  R.run(9)
  local rest, onG, hot0, glowOn, spOn = 0, 0, 0, 0, 0
  for _, b in ipairs(bits) do
    if b.rest then rest = rest + 1 end
    local gy = math.max(Map.height(b.p.X, b.p.Z), 0)
    if math.abs(b.p.Y - gy) < 1.2 then onG = onG + 1 end
    if b.hot <= 0 then hot0 = hot0 + 1 end
    if b.rig and b.rig.glow.Enabled then glowOn = glowOn + 1 end
    if b.rig and b.rig.sp.Rate > 0 then spOn = spOn + 1 end
  end
  check(rest == 12 and onG == 12, string.format("都落地停住了（停住 %d、在地面上 %d）", rest, onG))
  check(SH.stat.bounce - st0.bounce >= 12, "落地弹过（" .. (SH.stat.bounce - st0.bounce) .. " 下）")
  check(hot0 == 12 and glowOn == 0 and spOn == 0, string.format("烧完凉了：亮带不拖了、火星不掉了（凉了 %d、亮带 %d、火星 %d）", hot0, glowOn, spOn))
  R.run(8)
  local np2 = shardParts()
  check(SH.count() == 0 and np2 == 0 and SH.stat.rigs == 0, string.format("留了几秒以后收掉（还在算 %d 块、零件 %d 个、占着 %d 套）", SH.count(), np2, SH.stat.rigs))
end

print("⑥ 上限；残骸没了一起收")
do
  local x, z = spot(90)
  local at = groundAt(x, z) + V3(0, 3, 0)
  camAt(at, 140)
  SH.clear()
  for _ = 1, 10 do R.as("client", function() SH.burst(at, { n = 12 }) end) end
  local np = shardParts()
  check(SH.count() <= SH.MAX and np <= SH.RIGS, string.format("一下炸 120 块：只算 %d 块（上限 %d）、真零件 %d 个（上限 %d）", SH.count(), SH.MAX, np, SH.RIGS))
  R.run(0.5)
  SH.clear()
  local owner = R.Instance.new("Model")
  owner.Parent = R.workspace
  R.as("client", function() SH.burst(at, { n = 6, owner = owner, keep = 60, burn = { 0.3, 0.5 }, v0 = 10, v1 = 20 }) end)
  R.run(5)
  local rested = 0
  for _, b in ipairs(SH.list()) do if b.rest then rested = rested + 1 end end
  check(SH.count() == 6 and rested == 6, "跟着残骸的 6 块停住了、留着（" .. SH.count() .. " / " .. rested .. "）")
  owner:Destroy()
  R.run(0.3)
  check(SH.count() == 0, "残骸没了：一起收掉（" .. SH.count() .. "）")
end

print("⑦ 坦克殉爆（近处）")
do
  local VD = R.require(R.services.ReplicatedStorage:FindFirstChild("VehDefs"))
  local def = VD.get("leo2a6")
  local x, z = spot(60)
  local e = G.newVehicle("atk", "leo2a6", G.vehBaseAt(def, x, z, V3(0, 0, -1)))
  R.run(1.5)
  local at = e.root.CFrame.Position
  camAt(at, 70)
  R.run(0.3)
  camAt(at, 70)
  SH.clear()
  local st = C.wreckStat
  local big0, gl0, ch0 = st.big, st.glows or 0, st.chunks
  C.wreckStyleOverride = "A"
  e.model:SetAttribute("WtWhy", "ammo")
  e.wtWhy = "ammo"
  G.wtRaw = true
  G.damageEnt(e, 1e9, nil)
  G.wtRaw = false
  -- 残骸的属性传到客户端、View 看到的那一帧才炸：一帧帧走，记下第一拍那一帧喷了什么
  VL.logOn = true
  VL.log = {}
  local first = nil
  for _ = 1, 40 do
    R.run(1 / 60)
    if st.big > big0 then
      first = {}
      for _, q in ipairs(VL.log) do first[q.name] = (first[q.name] or 0) + 1 end
      break
    end
    VL.log = {}
  end
  check(first ~= nil, "殉爆了")
  if first then
    check(first.wFlash and first.wSpark and first.wSparkRing and not first.wCore and not first.wFire,
      "第一拍：白闪 + 火星（往上一股、往四周一圈），还没有大火球（" .. keys(first) .. "）")
  end
  VL.log = {}
  R.run(C.wreckLead + 0.05)
  local n1 = {}
  for _, q in ipairs(VL.log) do n1[q.name] = (n1[q.name] or 0) + 1 end
  check(n1.wCore and n1.wFire and n1.wHeart, "晚 " .. tostring(C.wreckLead) .. " 秒：大火球（" .. keys(n1) .. "）")
  local nch = st.chunks - ch0
  local glN, skN = 0, 0
  for _, c in ipairs(C.wreckChunkList()) do
    if c.gl and c.gl.Enabled and c.gl.Lifetime <= 0.13 then glN = glN + 1 end
    if c.sk and c.sk.Enabled and c.sk.Rate > 0 then skN = skN + 1 end
  end
  check(nch >= 6 and glN >= 4 and skN >= 4, string.format("钢板碎块 %d 块：烧着的拖火光（%d 条很短的亮带）、掉火星（%d 个）", nch, glN, skN))
  check(SH.count() >= 8, "带火的碎块八九块（" .. SH.count() .. "）")
  local b0 = SH.stat.bits
  R.run(7)
  check(st.pops >= 5 and SH.stat.bits > b0, string.format("之后一发发殉爆（%d 下），也往外崩带火的小碎块（多了 %d 块）", st.pops, SH.stat.bits - b0))
  G.removeEnt(e)
  R.run(1)
end
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "):sub(1, 700))
T.summary()
