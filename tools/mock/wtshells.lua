-- 每辆车自己的弹药表（模拟器）：python3 tools/mock/run.py tools/mock/wtshells.lua
--   用户 12-04「注意 我需要完美还原 完美还原 百分百还原 这是硬要求」「机制还原是基础」：每辆车打得了哪几种弹、每种弹的初速 / 六个距离的穿深
--   照战雷官方维基那辆车的资料卡（tools/wt/wikiunits.py → units.json → tools/wt/modtrees.py → WtShells.lua）。
--   ① 数据：每辆车每门炮的弹药表里的弹都登记了（弹道、伤害两张表）；动能弹的穿深随距离不涨；对几发数（3BM60、M829A2、DTC10-125……）
--   ② 烟幕弹（M416）：落点起一团烟，挡视线；本身炸不坏东西
--   ③ 近炸引信榴弹（DTB12-125）：从敌机旁边飞过就炸；普通榴弹（DTB-125）同一条线飞过去不炸
--   ④ 发射架上的导弹各是各的速度、射程：BMP-1 的 9M14 / 9M113，BMP-2M 的 9M133 / 9M133FM-3
--   ⑤ 掠飞攻顶（M2A3 的陶 2B）：导弹在瞄准线上方飞，到敌车上方两枚自锻弹丸往下打；陶 2 照直打
--   ⑥ 电脑开的车对装甲目标先挑动能弹（豹 2A4 不挑 DM12 破甲弹）
local T = dofile(MOCK_DIR .. "/common.lua")
local R, V3, CF = T.R, T.V3, T.CF
local check = T.check

local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
if G.botsClear then G.botsClear() end
local RS = R.services.ReplicatedStorage
local BAL = R.require(RS:FindFirstChild("Ballistics"))
local WD = R.require(RS:FindFirstChild("WtDamage"))
local WS = R.require(RS:FindFirstChild("WtShells"))
local VD = R.require(RS:FindFirstChild("VehDefs"))
local function near(a, b, tol) return type(a) == "number" and math.abs(a - b) <= (tol or 0.002) end
local function find(t, v) for i, x in ipairs(t or {}) do if x == v then return i end end return nil end

print("① 数据")
local bad, nV, nL, nS = {}, 0, 0, 0
local seen = {}
for vid, guns in pairs(WS.V) do
  nV = nV + 1
  local d = VD.get(vid)
  if not d then table.insert(bad, vid .. " 没有这辆车") end
  for wid, list in pairs(guns) do
    nL = nL + 1
    if d and not find(d.weapons, wid) then table.insert(bad, vid .. " 没有武器 " .. wid) end
    if BAL.gunList(wid, vid) ~= list then table.insert(bad, vid .. ":" .. wid .. " 弹药表没用上") end
    for _, k in ipairs(list) do
      if not seen[k] then
        seen[k] = true
        nS = nS + 1
        local a, r = BAL.AMMO[k], WS.A[k]
        if a and a.belt and not r then
          -- 原来就有的弹带（2A42 的五条）：带里每一发都登记了就行
          for _, rk in ipairs(a.belt) do if not BAL.AMMO[rk] then table.insert(bad, k .. " 带里的 " .. rk .. " 没有") end end
        elseif not (a and r and a.wt == r) then
          table.insert(bad, k .. " 弹道表里没有")
        else
          if not (a.cls and (a.kind or a.belt)) then table.insert(bad, k .. " 没有弹种") end
          if a.cls ~= "atgm" and a.cls ~= "sam" and r.v and not near(a.v0, r.v, 0.5) then table.insert(bad, k .. " 初速不是资料卡的") end
          if r.tab then
            for i = 2, 6 do if r.tab[i] > r.tab[i - 1] + 0.01 then table.insert(bad, k .. " 穿深随距离涨了") break end end
          end
        end
        if not WD.AMMO[k] and a and a.cls ~= "sam" then table.insert(bad, k .. " 伤害表里没有") end
      end
    end
  end
end
check(#bad == 0, string.format("%d 辆车 %d 张弹药表 %d 种弹都登记了", nV, nL, nS) .. (#bad > 0 and ("：" .. table.concat(bad, "；", 1, math.min(#bad, 8))) or ""))
local function tab1(k) local r = WS.A[k] return r and r.tab and r.tab[1] end
check(tab1("bm60") == 580 and near(BAL.AMMO.bm60.v0, 1660, 0.5) and tab1("bm42") == 457 and near(BAL.AMMO.bm42.v0, 1700, 0.5),
  "3BM60：1660 米 / 秒、10 米 580 毫米；3BM42：1700 米 / 秒、457 毫米")
check(tab1("m829a2") == 629 and near(BAL.AMMO.m829a2.v0, 1680, 0.5) and tab1("dtc10") == 577 and near(BAL.AMMO.dtc10.v0, 1770, 0.5),
  "M829A2：1680 米 / 秒、629 毫米；DTC10-125：1770 米 / 秒、577 毫米")
local l = BAL.gunList("gun125r", "t72b3")
check(l and table.concat(l, ",") == "bk18m,of26,bm60,bm42,refleks", "T-72B3 的弹：3BK18M、3OF26、3BM60、3BM42、9M119M1（" .. table.concat(l or {}, ",") .. "）")
-- 穿深照距离查表：2000 米处就是表上最后一格；表外不往下掉过头
local pw = { ammo = "bm60" }
check(near(WD.pen(pw, 0), 580, 0.5) and near(WD.pen(pw, 750), 563, 0.5) and near(WD.pen(pw, 2000), 533, 0.5) and near(WD.pen(pw, 2500), 521, 0.5),
  string.format("3BM60 的穿深：炮口 %.0f、750 米 %.0f、2000 米 %.0f、2500 米 %.0f 毫米", WD.pen(pw, 0), WD.pen(pw, 750), WD.pen(pw, 2000), WD.pen(pw, 2500)))

-- 开一辆车出来、坐进去
local me = T.join("P1", 9401, true)
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 30)
local P = G.P[me]
P.team = "def"
me.Team = G.TEAM.def
me.Neutral = false
me:SetAttribute("Side", "def")
G.pushOne(P)
R.run(1)
local C = T.C
G.allowInfantry = true
if C.menuShown and C.menuShown() then C.menuEnter() end
T.runUntil(function() return G.round.phase == "battle" end, 200, 1 / 10)
T.actAs(me, "deploy", "rifle", "base")
R.run(2)
local Map = G.Map
local hrp = P.char and P.char:FindFirstChild("HumanoidRootPart")
local hp = hrp and hrp.Position or V3(Map.CAMP.x, 0, Map.CAMP.z)
local bx, bz = hp.X + 20, hp.Z
for k = 0, 23 do
  local a = k / 24 * math.pi * 2
  local x, z = hp.X + math.cos(a) * 26, hp.Z + math.sin(a) * 26
  if Map.isLand(x, z) and Map.slope(x, z) < 0.2 then bx, bz = x, z break end
end
local shots = {}
local launch0 = G.launch
G.launch = function(s) table.insert(shots, s) return launch0(s) end
local fxs = {}
local fx0 = G.fx
G.fx = function(m, ...) if type(m) == "table" then table.insert(fxs, m) end return fx0(m, ...) end
local cur
local msgs = {}
local msg0 = G.msg
G.msg = function(pl, kind, key, ...) if pl == me then table.insert(msgs, tostring(key)) end return msg0(pl, kind, key, ...) end
local function board(vid)
  if cur then
    T.remoteAs(me, "Drive", { op = "exit" })
    R.run(0.8)
    G.removeEnt(cur)
    R.run(0.3)
  end
  local def = VD.get(vid)
  local e = G.newVehicle("def", vid, G.vehBaseAt(def, bx, bz, V3(0, 0, -1)))
  if P.char then P.char:PivotTo(CF(bx + def.W / 2 + 4, Map.height(bx, bz) + 3, bz)) end
  R.run(0.5)
  T.act("enterVeh", e.id)
  R.run(1)
  cur = e
  return e, def
end
local function baseOf(e) return e.root.CFrame * CF(0, -e.def.H / 2, 0) end
local function fire(e, wid, am, gp)
  shots = {}
  local st = e.wst[wid]
  st.next, st.mag = 0, math.max(st.mag, 1)
  T.remoteAs(me, "Drive", { op = "fire", w = wid, am = am, dir = e.root.CFrame.LookVector, ty = e.ty or 0, gp = gp or e.gp or 0 })
  R.run(0.05)
  for _, s in ipairs(shots) do if s.byEnt == e.id or (s.w and s.w.ammo) then return s end end
  return shots[1]
end

print("② 烟幕弹")
do
  local e = board("m1")
  check(P.vehicle == e, "坐上了 M1" .. (P.vehicle == e and "" or ("（" .. table.concat(msgs, " ") .. "；活着 " .. tostring(P.alive) .. "）")))
  local wid = "gun105m1"
  check(find(BAL.gunList(wid, "m1") or {}, "m416") ~= nil and BAL.AMMO.m416.smoke == true, "M1 的 105 炮有 M416 烟幕弹")
  local n0, s0 = G.smokeShells or 0, #G.smokes
  fxs = {}
  local s = fire(e, wid, "m416", -3)
  check(s ~= nil and s.w and s.w.ammo == "m416" and s.w.smokeShell ~= nil, "打出去的是烟幕弹（" .. tostring(s and s.w and s.w.ammo) .. "）")
  T.runUntil(function() return (G.smokeShells or 0) > n0 end, 6, 1 / 30)
  check((G.smokeShells or 0) == n0 + 1 and #G.smokes == s0 + 1, "落点起了一团烟")
  local cloud
  for _, m in ipairs(fxs) do if m.k == "smokeCloud" then cloud = m end end
  check(cloud ~= nil and cloud.r > 20, "客户端收到这团烟（半径 " .. tostring(cloud and cloud.r) .. " 格）")
  if cloud then
    R.run(3)
    local a, b = cloud.p + V3(-60, 4, 0), cloud.p + V3(60, 4, 0)
    check(G.smokeBlocks(a, b) == true and G.smokeBlocks(a + V3(0, 0, 300), b + V3(0, 0, 300)) == false, "烟挡住穿过去的视线，旁边的不挡")
  end
end

print("③ 近炸引信榴弹")
do
  local e, def = board("ztz99a")
  check(P.vehicle == e, "坐上了 99A")
  local wid = "gun125"
  local gp = 8
  e.gp = gp
  local mz = VD.muzzle(def, baseOf(e), e.ty or 0, gp)
  local function target(side)
    local p = mz.Position + mz.LookVector * 320 + mz.RightVector * side
    -- 机身顺着弹道（宽 16 格：半宽 8 格），弹从翼尖外面 5 格飞过
    return G.newEnt({ kind = "air", team = "atk", cat = "air", hp = 900, size = V3(16, 6, 24), cf = R.CFrame.lookAt(p, p + mz.LookVector), air = true })
  end
  local foe = target(13)
  R.run(0.2)
  local hp0 = foe.hp
  local n0 = G.proxBursts or 0
  local s1 = fire(e, wid, "he125", gp)
  check(s1 ~= nil and s1.w.ammo == "he125" and not s1.w.proxAir, "普通榴弹（DTB-125）没有近炸引信")
  R.run(1.2)
  check((G.proxBursts or 0) == n0 and foe.alive and foe.hp == hp0, "普通榴弹从敌机翼尖外 5 格飞过去：不炸")
  local s2 = fire(e, wid, "dtb12125", gp)
  check(s2 ~= nil and s2.w.ammo == "dtb12125" and s2.w.proxAir ~= nil and s2.w.prox == true, "DTB12-125 带近炸引信")
  R.run(1.2)
  check((G.proxBursts or 0) == n0 + 1, "近炸榴弹从敌机旁边飞过：炸了")
  check((not foe.alive) or foe.hp < hp0, string.format("敌机挨了破片（%d → %s）", hp0, foe.alive and tostring(math.floor(foe.hp)) or "击落"))
  -- 自己人的飞机不触发
  local n1 = G.proxBursts or 0
  local pal = G.newEnt({ kind = "air", team = "def", cat = "air", hp = 900, size = V3(16, 6, 24),
    cf = R.CFrame.lookAt(mz.Position + mz.LookVector * 200 + mz.RightVector * 13, mz.Position + mz.LookVector * 400 + mz.RightVector * 13), air = true })
  if foe.alive then G.removeEnt(foe) end
  R.run(0.2)
  fire(e, wid, "dtb12125", gp)
  R.run(1.2)
  check((G.proxBursts or 0) == n1 and pal.alive and pal.hp == 900, "友机旁边飞过不炸")
  if pal.alive then G.removeEnt(pal) end
end

print("④ 发射架上的导弹")
do
  local e = board("bmp1")
  check(P.vehicle == e, "坐上了 BMP-1")
  local s1 = fire(e, "malyutka", "m14", 2)
  check(s1 ~= nil and s1.kind == "missile" and s1.w.ammo == "m14" and near(s1.vmax, 140 * BAL.S, 1), string.format("9M14：%s 米 / 秒", s1 and tostring(s1.vmax / BAL.S) or "没发出去"))
  R.run(0.3)
  local s2 = fire(e, "malyutka", "m113", 2)
  check(s2 ~= nil and s2.kind == "missile" and s2.w.ammo == "m113" and near(s2.vmax, 248 * BAL.S, 1) and near(s2.w.range, 3000 * BAL.S, 2),
    string.format("9M113：%s 米 / 秒、射程 %s 米", s2 and tostring(s2.vmax / BAL.S) or "?", s2 and tostring(s2.w.range / BAL.S) or "?"))
  local e2 = board("bmp2m")
  check(P.vehicle == e2, "坐上了 BMP-2M")
  local k1 = fire(e2, "kornet", "m133", 2)
  check(k1 ~= nil and k1.w.ammo == "m133" and near(k1.vmax, 320 * BAL.S, 1) and near(k1.w.range, 5500 * BAL.S, 2) and k1.beam == true,
    string.format("9M133：%s 米 / 秒、%s 米、驾束", k1 and tostring(k1.vmax / BAL.S) or "?", k1 and tostring(k1.w.range / BAL.S) or "?"))
  R.run(0.3)
  local k2 = fire(e2, "kornet", "m133fm3", 2)
  check(k2 ~= nil and k2.w.ammo == "m133fm3" and near(k2.w.range, 10000 * BAL.S, 2) and k2.w.proxAir ~= nil and near(k2.life, 10000 / 320 + 3, 0.1),
    string.format("9M133FM-3：射程 %s 米、近炸引信（能打直升机）", k2 and tostring(k2.w.range / BAL.S) or "?"))
end

print("⑤ 掠飞攻顶")
do
  local e, def = board("m2a3")
  check(P.vehicle == e, "坐上了 M2A3")
  check(find(BAL.gunList("tow2", "m2a3") or {}, "tow2b") ~= nil and BAL.AMMO.tow2b.ota ~= nil and BAL.AMMO.tow2.ota == nil, "M2A3 的发射架有陶 2B（掠飞攻顶），陶 2 不是")
  -- 靶车：车头前面 260 格
  local base = baseOf(e)
  local fwd = V3(base.LookVector.X, 0, base.LookVector.Z).Unit
  local tp = base.Position + fwd * 260
  local tdef = VD.get("t80b")
  local tgt = G.newVehicle("atk", "t80b", G.vehBaseAt(tdef, tp.X, tp.Z, -fwd))
  R.run(0.5)
  -- 才九十多米，导弹还没爬到掠飞高度：瞄高一点（炮塔顶那么高）
  local aimP = tgt.root.CFrame.Position + V3(0, tdef.H / 2, 0)
  -- 炮塔 / 炮转到瞄准线对着那一点
  local function solve(pt)
    local best, bty, bgp = 1e9, 0, 0
    for ty = -6, 6, 0.5 do
      for gp = -8, 12, 0.125 do
        local mz = VD.muzzle(def, baseOf(e), ty, gp)
        local d = (pt - mz.Position)
        local off = (d - mz.LookVector * d:Dot(mz.LookVector)).Magnitude
        if off < best then best, bty, bgp = off, ty, gp end
      end
    end
    return best, bty, bgp
  end
  local best, bty, bgp = solve(aimP)
  check(best < 3, string.format("瞄准线对着靶车炮塔顶（差 %.1f 格；炮塔 %.1f°、俯仰 %.2f°）", best, bty, bgp))
  e.ty, e.gp = bty, bgp
  -- 开车的客户端一直在同步它自己的炮塔角：飞行中把服务器这边的瞄准线按住
  local holdAim = R.Heartbeat:Connect(function() if e.alive then e.ty, e.gp = bty, bgp end end)
  local booms = {}
  local explode0 = G.explode
  G.explode = function(pos, w, src, sc, info) table.insert(booms, { p = pos, w = w }) return explode0(pos, w, src, sc, info) end
  local hp0 = tgt.hp
  local n0 = G.otaShots or 0
  local s1 = fire(e, "tow2", "tow2b", bgp)
  check(s1 ~= nil and s1.kind == "missile" and s1.w.ammo == "tow2b" and near(s1.w.ota, 2.25 * BAL.S, 0.01), "打出去的是陶 2B")
  local top, yMax = tgt.root.CFrame.Position.Y + tdef.H / 2, -1e9
  local mid = 0
  local hb = R.Heartbeat:Connect(function()
    if s1 and not s1.gone and (s1.pos - aimP).Magnitude < 120 and (s1.pos - aimP).Magnitude > 30 then
      mid = mid + 1
      yMax = math.max(yMax, s1.pos.Y)
    end
  end)
  T.runUntil(function() return (G.otaShots or 0) > n0 end, 8, 1 / 60)
  hb:Disconnect()
  check((G.otaShots or 0) == n0 + 1, "飞到靶车上方：自锻弹丸往下打")
  check(mid > 0 and yMax > aimP.Y + 3, string.format("导弹在瞄准线上方飞（高 %.1f 格）", yMax - aimP.Y))
  R.run(0.6)
  local down = 0
  for _, b in ipairs(booms) do
    if (V3(b.p.X, 0, b.p.Z) - V3(aimP.X, 0, aimP.Z)).Magnitude < 16 and b.p.Y > aimP.Y - 1 then down = down + 1 end
  end
  check(down >= 1, "弹丸打在车顶（" .. down .. " 处）")
  check((not tgt.alive) or tgt.hp < hp0, string.format("靶车挨了打（%d → %s）", hp0, tgt.alive and tostring(math.floor(tgt.hp)) or "击毁"))
  -- 陶 2：照直打在车上，不掠飞
  if not tgt.alive then
    G.removeEnt(tgt)
    tgt = G.newVehicle("atk", "t80b", G.vehBaseAt(tdef, tp.X, tp.Z, -fwd))
    R.run(0.5)
  end
  local n1 = G.otaShots or 0
  local cen = tgt.root.CFrame.Position
  _, bty, bgp = solve(cen)   -- 这回瞄车体中心
  R.run(0.5)
  booms = {}
  local s2 = fire(e, "tow2", "tow2", bgp)
  check(s2 ~= nil and s2.w.ammo == "tow2" and s2.w.ota == nil, "打出去的是陶 2")
  T.runUntil(function() return #booms > 0 end, 8, 1 / 60)
  check((G.otaShots or 0) == n1 and #booms > 0 and (booms[1].p - cen).Magnitude < 16,
    "陶 2 照直打在车上" .. ((#booms > 0) and string.format("（离瞄准点 %.1f 格）", (booms[1].p - cen).Magnitude) or "（没炸）"))
  G.explode = explode0
  holdAim:Disconnect()
  if tgt.alive then G.removeEnt(tgt) end
end

print("⑥ 电脑开的车挑弹")
do
  local l2 = BAL.gunList("gun120l44", "leo2a4") or {}
  local pick = BAL.aiAmmo("gun120l44", "leo2a4", true)
  local a = pick and BAL.AMMO[pick]
  check(a ~= nil and a.cls == "ap", "豹 2A4 打坦克：动能弹（" .. tostring(pick) .. "；弹药表 " .. table.concat(l2, ",") .. "）")
  local best, bp = nil, -1
  for _, k in ipairs(l2) do
    local x = BAL.AMMO[k]
    if x and x.cls == "ap" and x.wt.tab[4] > bp then best, bp = k, x.wt.tab[4] end
  end
  check(pick == best, "挑的是 1000 米处穿得最深的那种（" .. tostring(best) .. " " .. tostring(bp) .. " 毫米）")
  local soft = BAL.aiAmmo("gun120l44", "leo2a4", false)
  check(soft ~= nil and BAL.AMMO[soft] ~= nil and not BAL.AMMO[soft].smoke, "打软目标：" .. tostring(soft))
  -- 只有破甲弹和榴弹的车（BMP-1 的 73 炮）：挑破甲弹
  local p73 = BAL.aiAmmo("gun73", "bmp1", true)
  check(p73 == "pg9", "BMP-1 打坦克：PG-9（" .. tostring(p73) .. "）")
  -- 机炮的弹带：打坦克挑脱壳穿甲弹那条，打软目标挑带榴弹的
  local pb, sb = BAL.aiAmmo("ac30x2", "bmpt", true), BAL.aiAmmo("ac30x2", "bmpt", false)
  check(pb == "b30apds" and sb ~= nil and BAL.AMMO[sb].cls == "belt", "BMPT 的 2A42 打坦克：APDS 弹带（" .. tostring(pb) .. "），打软目标：" .. tostring(sb))
  -- 烟幕弹谁也不挑
  for vid, guns in pairs(WS.V) do
    for wid in pairs(guns) do
      for _, hard in ipairs({ true, false }) do
        local k = BAL.aiAmmo(wid, vid, hard)
        if k and BAL.AMMO[k] and BAL.AMMO[k].smoke then check(false, vid .. ":" .. wid .. " 电脑挑了烟幕弹") end
      end
    end
  end
  check(true, "电脑不挑烟幕弹")
end

T.summary()
