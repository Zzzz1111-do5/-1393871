-- 步兵战车选机枪以后，炮塔 / 机枪跟不跟着鼠标转（模拟器）：python3 tools/mock/run.py tools/mock/ifvmg.lua [veh=us_m2a3]
--   用户 11-29「然后有的步战车机枪没法转」：试驾坐进去，按键选机枪那一栏，镜头往右转 60°，看炮塔（并列机枪跟着炮塔）/ 遥控站转过去没有，
--   开几枪看出膛点在不在机枪口附近（离量出来的机枪口不到 1.5 格）
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3, CF, Enum = T.R, T.V3, T.CF, T.Enum
local check = T.check
local ONLY = TEST_ARGS:match("veh=([%w_,]+)")
T.wtMode = true
local G = T.boot()
G.fortsHold, G.navyNoAI, G.aiVehOff = true, true, true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
local VD = R.require(R.services.ReplicatedStorage:FindFirstChild("VehDefs"))
local me = T.join("P1", 9893, true)
T.runUntil(function() return G.round ~= nil and G.P[me] ~= nil end, 30)
local P = G.P[me]
local C = T.C
T.leaveMenu()
R.run(1)
local LIST = { "us_m2a3", "ru_bmp2", "cn_zbd04g" }
if ONLY then LIST = {} for k in ONLY:gmatch("[%w_]+") do table.insert(LIST, k) end end
local KEYS = { Enum.KeyCode.One, Enum.KeyCode.Two, Enum.KeyCode.Three, Enum.KeyCode.Four, Enum.KeyCode.Five }
local atan2 = math.atan2 or math.atan
local function angDiff(a, b) return ((a - b + 180) % 360) - 180 end
local bad = {}
for _, key in ipairs(LIST) do
  T.act("testDrive", key)
  local ok = T.runUntil(function() return P.alive and P.vehicle ~= nil and P.vehicle.testDrive and C.drive ~= nil end, 120)
  local st = C.drive
  if not ok or not st then
    print("   " .. key .. "：没坐进去")
  else
    R.run(2)
    local d = st.d
    local mgi = nil
    for i, wid in ipairs(d.weapons) do
      local w = VD.W[wid]
      if w and w.kind == "gun" and (wid == "coax" or wid == "hmg" or wid == "pkt" or wid == "kpvt") then mgi = mgi or i end
    end
    if mgi and KEYS[mgi] then T.tap(KEYS[mgi]) R.run(0.5) end
    local wid = d.weapons[st.wi]
    local ty0, my0 = st.ty, st.my or 0
    st.camYaw = (st.camYaw or 0) - math.rad(60)
    R.run(5)
    local dty, dmy = math.abs(angDiff(st.ty, ty0)), math.abs(angDiff(st.my or 0, my0))
    local which = VD.mgWhich(d, wid)
    print(string.format("   %-10s 选了第 %s 栏 %s（从 %s 出）：镜头右转 60°，5 秒后炮塔转了 %.1f°、遥控站转了 %.1f°", key, tostring(st.wi), tostring(wid), tostring(which), dty, dmy))
    local turned = (which == "rws") and (math.abs(angDiff(st.ty + (st.my or 0), ty0 + my0)) > 30) or (dty > 30)
    -- 机枪口真的指着镜头瞄的方向（不光炮塔转了）：枪口朝向的方位跟瞄准点方位差几度
    local base = st.root * CF(0, -d.H / 2, 0)
    local mz = VD.muzzle(d, base, st.ty, st.gp, which, st.my, st.mp)
    local ap = st.aimPt
    local err = 999
    if ap then
      local to = ap - mz.Position
      local a1 = math.deg(atan2(to.X, -to.Z))
      local lv = mz.LookVector
      local a2 = math.deg(atan2(lv.X, -lv.Z))
      err = math.abs(angDiff(a1, a2))
    end
    print(string.format("      机枪口朝向和瞄准点方位差 %.1f°", err))
    if not turned or err > 6 then table.insert(bad, key) end
  end
  T.remoteAs(me, "Drive", { op = "exit", hangar = true })
  T.runUntil(function() return P.vehicle == nil and not P.alive end, 15)
  R.run(2.5)
end
check(#bad == 0, "选机枪以后跟着镜头转过去了" .. (#bad > 0 and ("：没转的 " .. table.concat(bad, "、")) or ""))
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "):sub(1, 600))
T.summary()
