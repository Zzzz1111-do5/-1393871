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

print("① 型号表：有独立机枪配置的主战坦克")
check(VD.TANK_MG == true, "坦克带机枪的开关开着（VehDefs.TANK_MG）")
local bad, n = {}, 0
local withoutMg = { su100 = true, leclerc = true, t3485 = true }
for id, d in pairs(VD.D) do
  if d.cat == "tank" and not withoutMg[id] then
    n = n + 1
    local mg = false
    for _, wid in ipairs(d.weapons or {}) do
      local w = VD.W[wid]
      if w and w.kind == "gun" then mg = true end
    end
    if not mg then table.insert(bad, id) end
  end
end
check(n >= 20 and #bad == 0, string.format("%d 辆有机枪配置的主战坦克可选机枪%s", n, #bad > 0 and ("：没有的 " .. table.concat(bad, "、")) or ""))
local L7 = VD.get("leo2a7v")
check(has(L7.weapons, "coax"), "豹 2A7V：主炮 + 并列机枪（" .. table.concat(L7.weapons, "+") .. "）")
local A2 = VD.get("m1a2")
check(A2.rws ~= nil and has(A2.weapons, "hmg"), "M1A2：车长遥控武器站 12.7 毫米（" .. table.concat(A2.weapons, "+") .. "）")

local roofCases = {
  { "us_m1a1", "m1a1base" }, { "us_m1a2sep2", "m1a2" }, { "ru_t90m", "t90m" }, { "cn_99a", "ztz99a" },
  { "cn_59", "type59" }, { "cn_69", "type69" },
}
local onlyRoof = TEST_ARGS:match("roof=([%w_,]+)")
if onlyRoof then
  local selected = {}
  for _, row in ipairs(roofCases) do
    if string.find("," .. onlyRoof .. ",", "," .. row[1] .. ",", 1, true) then table.insert(selected, row) end
  end
  roofCases = selected
end
local imported = {}
for _, row in ipairs(roofCases) do
  local d = VD.get(row[2])
  if d.model and not imported[d.model] then
    T.fakeImport(d.model)
    imported[d.model] = true
  end
end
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
print("④ 车顶机枪单独转动，空格打选中的机枪")
local keys = { Enum.KeyCode.Two, Enum.KeyCode.Three, Enum.KeyCode.Four, Enum.KeyCode.Five, Enum.KeyCode.Six,
  Enum.KeyCode.Seven, Enum.KeyCode.Eight, Enum.KeyCode.Nine }
local function angle(a, b) return math.abs(((a - b + 180) % 360) - 180) end
for _, row in ipairs(roofCases) do
  T.remoteAs(me, "Drive", { op = "exit", hangar = true })
  T.runUntil(function() return P.vehicle == nil and C.drive == nil end, 15)
  T.act("testDrive", row[1])
  T.runUntil(function() return P.vehicle and C.drive and C.drive.d.id == row[2] end, 15)
  local st = C.drive
  local v = P.vehicle
  if check(st and v and st.d.id == row[2], row[1] .. " 进入试驾") then
    R.run(1)
    for _, key in ipairs(keys) do
      T.tap(key)
      if st.d.weapons[st.wi] == "hmg" then break end
    end
    check(st.d.weapons[st.wi] == "hmg", row[1] .. " 用弹药栏数字键选中车顶机枪")
    local render = C.viewById(v.id)
    local barrel
    if render and render.M then
      for _, part in ipairs(render.M.parts) do
        if part[2] == "rwg" then barrel = part[1] break end
      end
    end
    local orientation = barrel and barrel.CFrame.LookVector
    local ty, my, gp = st.ty, st.my, st.gp
    st.camYaw = st.camYaw - math.rad(60)
    st.camPitch = st.camPitch - math.rad(13)
    R.run(2.5)
    check(angle(st.my, my) > 30 and angle(st.ty, ty) < 1 and math.abs(st.gp - gp) < 1,
      row[1] .. " 车顶机枪转动且主炮塔保持原方位")
    check(barrel and barrel.CFrame.LookVector:Dot(orientation) < 0.90,
      row[1] .. " 车顶枪管模型跟着转动")
    check(angle(v.model:GetAttribute("My") or 0, st.my) < 2 and math.abs((v.model:GetAttribute("Mp") or 0) - st.mp) < 2,
      row[1] .. " 横向和俯仰角同步到服务器")
    local fired = {}
    G.botShot = function(from, to, w, ...)
      table.insert(fired, { from = from, w = w })
      return bs0(from, to, w, ...)
    end
    T.key(Enum.KeyCode.Space, true)
    R.run(0.35)
    T.key(Enum.KeyCode.Space, false)
    G.botShot = bs0
    local correct = #fired > 0
    local mz = VD.muzzle(st.d, G.vehBaseOf(v), v.ty, v.gp, "rws", v.my, v.mp)
    for _, shot in ipairs(fired) do
      correct = correct and shot.w == VD.W.hmg and (shot.from - mz.Position).Magnitude < 1.5
    end
    check(correct, row[1] .. " 空格只从选中的车顶机枪口发射")
    T.tap(Enum.KeyCode.One)
    local ty0 = st.ty
    R.run(2.5)
    check(angle(st.ty, ty0) > 20, row[1] .. " 切回主炮后恢复主炮塔追踪")
  end
end
check(#R.errors == e0, "没有报错：" .. table.concat(R.errors, " | ", e0 + 1):sub(1, 800))
T.summary()
