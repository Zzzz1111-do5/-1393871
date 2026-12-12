-- 爆反、炮管、地面扬尘（模拟器）：python3 tools/mock/run.py tools/mock/armorhit.lua
--   用户 11-29「bmpt侧面是有爆反的哈」「bmpt侧面贴的那几个 你看建模能看出来 你就如果坦克不管什么弹种打上去 或者机枪扫射久了也能打掉爆反
--   但是爆反爆炸效果必须能看得出来」「机炮和坦克炮和导弹是能打烂炮管的 打烂炮管要有单独特效 需要维修」「机炮和机枪打到地面要有高高大大的烟雾粉尘 要很浓」：
--   ① BMPT 的爆反格：首上 + 两侧侧裙（侧裙按模型里的盒子，左右各 12 块），出车全贴着
--   ② 坦克炮弹不管什么弹种（穿甲、榴弹、破甲）打中侧裙那块都引爆它；破甲弹挨挡（伤害打折），穿甲弹照重型爆反削一点
--   ③ 机枪攒着打：同一块 7.62 毫米打十来发到三十发之间打掉；12.7 毫米更少；30 毫米机关炮两三发
--   ④ 爆反炸开的特效：客户端画了白闪、火团、硝烟（软贴图）、盖板飞出去
--   ⑤ 炮管：每辆有炮的车有一根跟着炮管的命中盒；坦克炮弹打上去一发打烂（不能开炮），客户端画炸开的特效、焦黑撕裂的那一截、冒烟；
--      修好（模块回到 60%）以后那一截拿掉、能开炮
--   ⑥ 机枪、机关炮打在土上：窜起一柱浓尘（Imp_col，留两秒以上、长到四格以上）、底下一团尘云（Imp_haze，留三秒以上）；机炮四周一圈尘环（Imp_ring）；远处也有尘柱
--   没有报错
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3, CF = T.R, T.V3, T.CF
local check = T.check

T.wtMode = true
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
if G.botsClear then G.botsClear() end   -- 电脑步兵（Bots.lua）12-01 删了
local me = T.join("P1", 8432, true)
T.runUntil(function() return G.round ~= nil end, 30)
local P = G.P[me]
local C = T.C
T.leaveMenu()
T.runUntil(function() return G.round.phase == "battle" end, 200, 1 / 10)
R.run(1)
local RS = R.services.ReplicatedStorage
local VD = R.require(RS:FindFirstChild("VehDefs"))
local TM = R.require(RS:FindFirstChild("TankMods"))
local e0 = #R.errors
local Map = G.Map
local tp = Map.POINTS and Map.POINTS[1] or { x = 0, z = 0 }
local d = VD.get("bmpt")
local function spawn(dx)
  local ve = G.newVehicle("def", "bmpt", G.vehBaseAt(d, tp.x + 60 + (dx or 0), tp.z + 60, V3(0, 0, -1)))
  R.run(0.1)
  return ve
end
local src = { P = P, name = "P1", team = "atk" }

print("① BMPT 的爆反格")
local L = TM.eraOf("bmpt")
local nGl, nSk = 0, 0
for _, b in ipairs(L and L.b or {}) do
  if b[17] == "gl" then nGl = nGl + 1 elseif b[17] == "sk" then nSk = nSk + 1 end
end
print(string.format("   首上 %d 格、侧裙 %d 块", nGl, nSk))
check(nGl >= 8 and nSk == 24, "首上、两侧侧裙都有（侧裙左右各 12 块）")
local ve = spawn(0)
check(ve and ve.era and ve.era.n == #L.b, "出车全贴着（" .. tostring(ve and ve.era and ve.era.n) .. " / " .. #L.b .. "）")

-- 侧裙右边第 k 块的外表面中心（世界坐标）、朝外法线
local function skirtBlock(e, k)
  local n = 0
  for i, b in ipairs(L.b) do
    if b[17] == "sk" and b[5] > 0 then
      n = n + 1
      if n == k then
        local cf, w, h, t = TM.blockCF(L, b, e.root.CFrame * CF(0, -d.H / 2, 0), e.ty or 0, 1)
        return i, cf.Position + cf.ZVector * (t / 2), cf.ZVector
      end
    end
  end
end

print("② 坦克炮弹不管什么弹种都引爆")
local fx0 = 0
local fxLog = {}
local fx1 = G.fx
G.fx = function(m)
  if type(m) == "table" and (m.k == "era" or m.k == "barrelHit") then table.insert(fxLog, m) end
  return fx1(m)
end
for k, am in ipairs({ "bm42", "of26", "bk31" }) do
  local i, p, n = skirtBlock(ve, k)
  local s = { w = { fx = "tank", ammo = am, dmg = 400, kind = "shell" }, vel = -n * 1500, kind = "shell", src = src }
  local mult = G.eraShell(ve, s, p)
  local dead = ve.era.dead[i] == true
  print(string.format("   %s 打第 %d 块：%s，伤害倍数 %s", am, i, dead and "炸了" or "没炸", tostring(mult)))
  check(dead, am .. "：打中就引爆")
  if am == "bk31" then check(mult ~= nil and mult < 0.5, "破甲弹挨挡（" .. tostring(mult) .. "）") end
end
check(#fxLog >= 3 and fxLog[#fxLog].w ~= nil, "服务器发了爆反特效（带盖板大小）")

print("③ 机枪、机关炮攒着打")
local function chipCount(w, k)
  local i, p, n = skirtBlock(ve, k)
  local hits = 0
  while not ve.era.dead[i] and hits < 80 do
    hits = hits + 1
    if w.kind == "shell" then
      G.eraShell(ve, { w = w, vel = -n * 900, kind = "shell", src = src }, p + n * 0.5)
    else
      G.eraChip(ve, p + n * 0.6, w, w.dmg, -n)
    end
  end
  return hits
end
local nC = chipCount(VD.W.coax, 4)
local nH = chipCount(VD.W.hmg, 5)
local nA = chipCount(VD.W.ac30 or VD.W.ac30x2, 6)
print(string.format("   7.62 毫米 %d 发、12.7 毫米 %d 发、30 毫米 %d 发打掉一块", nC, nH, nA))
check(nC >= 10 and nC <= 30, "7.62 毫米十到三十发（" .. nC .. "）")
check(nH >= 4 and nH < nC, "12.7 毫米更少（" .. nH .. "）")
check(nA >= 2 and nA <= 3, "30 毫米两三发（" .. nA .. "）")

print("④ 爆反炸开的特效（先试驾一辆，客户端的特效、车模都跑起来）")
T.act("testDrive", "ru_bmpt")
T.runUntil(function() return P.alive and P.vehicle ~= nil end, 20)
R.run(1.5)
C = R.Gs.client or T.C
T.runUntil(function() C = R.Gs.client or T.C return C.vfx ~= nil end, 10)
if not C.vfx then
  local ks = {}
  for k in pairs(C) do if type(k) == "string" and (k:find("fx") or k:find("vfx") or k:find("impact")) then ks[#ks + 1] = k end end
  print("   客户端 G 里带 fx 的键：" .. table.concat(ks, " "))
end
check(C.vfx ~= nil, "客户端特效库在")
tp = { x = P.vehicle.root.Position.X, z = P.vehicle.root.Position.Z - 80 }
C.vfx.logOn = true
C.vfx.log = {}
local fxc0 = G.cl and 0
local cnt0 = C.eraFxCount or 0
R.as("client", function() C.fxExtra.era({ id = ve.id, i = 1, p = ve.root.CFrame.Position + V3(5, 0, 0), n = V3(1, 0, 0), u = V3(0, 0, 1), w = 0.74, h = 1.6 }) end)
R.run(0.2)
local seen = {}
for _, x in ipairs(C.vfx.log) do seen[x.name] = (seen[x.name] or 0) + x.n end
C.vfx.logOn = false
print(string.format("   白闪 %d、火团 %d、火星 %d、硝烟 %d", seen.eraFlash or 0, seen.eraFire or 0, seen.eraSpark or 0, seen.eraSoot or 0))
check((seen.eraFlash or 0) >= 1 and (seen.eraFire or 0) >= 5 and (seen.eraSoot or 0) >= 3, "白闪、火团、硝烟都画了")
check((C.eraFxCount or 0) > cnt0, "特效跑完了")

print("⑤ 炮管")
local ve2 = spawn(30)
check(ve2.gunHit ~= nil and ve2.gunHit.Parent ~= nil, "有炮管的命中盒")
G.placeGunHit(ve2)
local base2 = ve2.root.CFrame * CF(0, -d.H / 2, 0)
local mz = VD.muzzle(d, base2, 0, 0)
local gpos = ve2.gunHit.CFrame.Position
print(string.format("   命中盒中心离炮口 %.1f 格（炮长 %.1f）", (gpos - mz.Position).Magnitude, d.gun.len))
check((gpos - mz.Position).Magnitude < d.gun.len, "命中盒顺着炮管")
local bar = ve2.wt and ve2.wt.byK.barrel
check(bar ~= nil, "有炮管模块")
-- 30 毫米先打一发：受损不烂
G.wtShellHit(ve2, { w = VD.W.ac30 or VD.W.ac30x2, vel = V3(0, 0, 1) * 900, kind = "shell", src = src, p0 = gpos - V3(0, 0, 200) }, { Position = gpos, Normal = V3(0, 0, -1), Instance = ve2.gunHit })
check(bar and bar.hp > 0 and bar.hp < bar.max, "30 毫米一发：炮管受损")
G.wtShellHit(ve2, { w = { fx = "tank", ammo = "bm42", dmg = 400, kind = "shell", cal = 0.35 }, vel = V3(0, 0, 1) * 1500, kind = "shell", src = src, p0 = gpos - V3(0, 0, 400) },
  { Position = gpos, Normal = V3(0, 0, -1), Instance = ve2.gunHit })
R.run(0.5)
check(bar and bar.hp <= 0, "坦克炮弹一发打烂")
check(G.wtCanFire and not G.wtCanFire(ve2, "ac30x2"), "打烂了开不了炮")
local hz = ve2.model:GetAttribute("BarrelHitZ")
check(type(hz) == "number" and hz > 1 and hz <= d.gun.len, "记下打在哪一截（" .. tostring(hz) .. "）")
local bk = 0
for _, m in ipairs(fxLog) do if m.k == "barrelHit" and m.kill then bk = bk + 1 end end
check(bk >= 1, "服务器发了炮管炸开的特效")
R.run(1)
local v2 = C.viewById and C.viewById(ve2.id)
check(v2 ~= nil and v2.bwreck ~= nil and #v2.bwreck >= 5, "客户端画了焦黑撕裂的那一截（" .. tostring(v2 and v2.bwreck and #v2.bwreck) .. " 块）")
check((C.barrelFxCount or 0) >= 1, "客户端画了炸开的特效")
bar.hp = bar.max * 0.6
G.wtPush(ve2)
R.run(0.6)
check(v2 and v2.bwreck == nil, "修好了：那一截拿掉")
check(G.wtCanFire(ve2, "ac30x2"), "修好了能开炮")

print("⑥ 机枪、机关炮打在土上")
local shotN = 0
local function groundShot(kind, dist)
  shotN = shotN + 1   -- 每一发换个地方（同一片 0.5 秒内连着打的后几发会少喷：dustNear）
  local gx, gz = tp.x + 200 + shotN * 25, tp.z - 120
  local gy = Map.ground(gx, gz)
  local b = V3(gx, gy, gz)
  local cam = R.services.Workspace.CurrentCamera
  cam.CFrame = R.CFrame.lookAt(b + V3(-dist, 12, 0), b)
  C.vfx.logOn = true
  C.vfx.log = {}
  R.as("client", function() C.impact(b, (V3(1, -0.4, 0)).Unit, "d", (kind == "lmg" and 1) or (kind == "hmg" and 1.7) or 2, V3(0, 1, 0)) end)
  R.run(0.1)
  local log = C.vfx.log
  C.vfx.log = {}
  C.vfx.logOn = false
  local col, haze, ring = nil, nil, nil
  for _, x in ipairs(log) do
    if x.name == "Imp_col" then col = x end
    if x.name == "Imp_haze" then haze = x end
    if x.name == "Imp_ring" then ring = x end
  end
  return col, haze, ring
end
for _, kd in ipairs({ "lmg", "hmg", "ac" }) do
  local col, haze, ring = groundShot(kd, 60)
  print(string.format("   %s：尘柱 %s 颗（留 %.1f～%.1f 秒）、尘云 %s", kd, col and col.n or 0, col and col.life[1] or 0, col and col.life[2] or 0, haze and haze.n or 0))
  check(col ~= nil and col.n >= 3 and col.life[1] >= 1.6, kd .. "：一柱浓尘、留得住")
  check(haze ~= nil and haze.life[1] >= 2.5, kd .. "：底下一团尘云")
  if kd == "ac" then   -- 机炮还要四周炸开（用户 11-29「高度够了宽度不够 也要四周炸开」）：贴地往外冲的一圈尘环
    local sx = ring and ring.spread and ring.spread.X or 0
    print(string.format("   ac：尘环 %s 颗、散开角 %d°", ring and ring.n or 0, sx))
    check(ring ~= nil and ring.n >= 6 and sx >= 150, "ac：四周一圈尘环往外炸开")
  end
end
R.run(1)
local colF = groundShot("lmg", 500)
check(colF ~= nil, "远处（500 格）也有尘柱")

R.run(1)
check(#R.errors == e0, "没有报错：" .. table.concat(R.errors, " | ", e0 + 1):sub(1, 900))
T.summary()
