-- 主战坦克的机枪（模拟器）：python3 tools/mock/run.py tools/mock/tankmg.lua
--   用户 11-28 夜「为什么没有机枪 豹2a7」（11-22「坦克不要弄哪个机枪」时关掉过；11-27「坦克的机枪就用空格键触发吧」）：
--   ① 型号表：每辆主战坦克都有机枪（并列机枪 / 车顶遥控武器站）；豹 2A7V 有并列机枪；M1A2 照原模型有遥控武器站（12.7 毫米）
--   ② 试驾豹 2A7V：按住空格打机枪——子弹从并列机枪口出（主炮旁边），主炮那发不动；松开就停
--   ③ 左键照旧打主炮；没有报错
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3, CF, Enum = T.R, T.V3, T.CF, T.Enum
local check = T.check
local function has(t, v) for _, x in ipairs(t or {}) do if x == v then return true end end return false end

T.wtMode = true
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
local VD = R.require(R.services.ReplicatedStorage:FindFirstChild("VehDefs"))

print("① 型号表：主战坦克都有机枪")
check(VD.TANK_MG == true, "坦克带机枪的开关开着（VehDefs.TANK_MG）")
local bad, n = {}, 0
local IM = R.require(R.services.ReplicatedStorage:FindFirstChild("ImportedMeta"))
for id, d in pairs(VD.D) do
  -- SU-100 原车就没装机枪（车组只带冲锋枪）；原模型防盾上看不到机枪的（元数据 coax = false：勒克莱尔、T-34-85）按用户 11-29「有的坦克没有机枪就别弄了」去掉
  local info = IM.alias and IM.m and IM.alias[id] and IM.m[IM.alias[id]]
  local noMg = id == "su100" or (info and info.coax == false)
  if d.cat == "tank" and not noMg then
    n = n + 1
    local mg = false
    for _, wid in ipairs(d.weapons or {}) do
      local w = VD.W[wid]
      if w and w.kind == "gun" then mg = true end
    end
    if not mg then table.insert(bad, id) end
  end
end
check(n >= 20 and #bad == 0, string.format("%d 辆主战坦克都有机枪（SU-100 原车没有；原模型上看不到机枪的不算）%s", n, #bad > 0 and ("：没有的 " .. table.concat(bad, "、")) or ""))
local L7 = VD.get("leo2a7v")
check(has(L7.weapons, "coax"), "豹 2A7V：主炮 + 并列机枪（" .. table.concat(L7.weapons, "+") .. "）")
local A2 = VD.get("m1a2")
check(A2.rws ~= nil and has(A2.weapons, "hmg"), "M1A2：车长遥控武器站 12.7 毫米（" .. table.concat(A2.weapons, "+") .. "）")

local me = T.join("P1", 9881, true)
T.runUntil(function() return G.round ~= nil and G.P[me] ~= nil end, 30)
local P = G.P[me]
local C = T.C
T.leaveMenu()
R.run(1)

print("② 试驾豹 2A7V：按住空格打并列机枪")
T.act("testDrive", "de_leo2a7v")
T.runUntil(function() return P.alive and P.vehicle ~= nil and P.vehicle.testDrive and C.drive ~= nil end, 120)
local e = P.vehicle
local st = C.drive
check(e ~= nil and e.def and e.def.id == "leo2a7v" and st ~= nil, "坐进豹 2A7V（" .. tostring(e and e.def and e.def.id) .. "）")
if not (e and st) then T.summary() return end
R.run(2)
local shots = {}
local bs0, la0 = G.botShot, G.launch
G.botShot = function(from, to, w, ...) table.insert(shots, { from = from, w = w }) return bs0(from, to, w, ...) end
local ms0 = G.mgShot   -- 12-02 晚起车上机枪照真弹道打（Weapons.lua G.mgShot）
if ms0 then G.mgShot = function(from, dir, w, ...) table.insert(shots, { from = from, w = w }) return ms0(from, dir, w, ...) end end
G.launch = function(s, ...) table.insert(shots, { from = s.pos, w = s.w, shell = true }) return la0(s, ...) end
local e0 = #R.errors
T.key(Enum.KeyCode.Space, true)
R.run(1.0)
T.key(Enum.KeyCode.Space, false)
R.run(0.3)
local nMg, nMain, fromMg = 0, 0, nil
for _, s in ipairs(shots) do
  if s.w == VD.W.coax or (s.w and s.w.base == VD.W.coax) then nMg = nMg + 1 fromMg = fromMg or s.from
  elseif s.shell then nMain = nMain + 1 end
end
print(string.format("   按住空格 1 秒：机枪 %d 发、主炮 %d 发", nMg, nMain))
check(nMg >= 6, "机枪连发（" .. nMg .. " 发）")
check(nMain == 0, "主炮没打（" .. nMain .. " 发）")
if fromMg then
  local bse = G.vehBaseOf and G.vehBaseOf(e) or (e.root.CFrame * CF(0, -e.def.H / 2, 0))
  local mz = VD.muzzle(e.def, bse, e.ty, e.gp, "coax")
  local off = (fromMg - mz.Position).Magnitude
  check(off < 3, string.format("子弹从并列机枪口出（差 %.1f 格）", off))
end
local nAfter = #shots
R.run(0.5)
check(#shots == nAfter, "松开空格就停")

print("③ 左键照旧打主炮")
shots = {}
R.as("client", function() C.driveTryFire() end)
R.run(0.4)
local main = 0
for _, s in ipairs(shots) do if s.shell and s.w ~= VD.W.coax then main = main + 1 end end
check(main >= 1, "开了一炮（" .. main .. " 发）")
G.botShot, G.launch = bs0, la0
check(#R.errors == e0, "没有报错：" .. table.concat(R.errors, " | ", e0 + 1):sub(1, 800))
T.summary()
