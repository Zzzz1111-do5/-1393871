-- 战雷式的开飞机界面（模拟器）：python3 tools/mock/run.py tools/mock/wtflight.lua
--   用户 11-24 夜发了战雷的截图：「战雷ui压根不是这样的」「那个雷达屏在右侧」「不同导弹有不同锁定范围 锁定前大圈和小圈都是白色的 锁定就都变成红色」
--   「战雷不同的雷达会有不同的扫描图」「飞机本身会和自己的导弹形成数据链互相提供信息」「被发现那个标记移动到左侧」
--   ① 坐进歼-20：左上参数表（节流阀、表速、速度、马赫数、海拔高、雷达高、每种弹一行、热焰弹、干扰箔、燃油量、两台发动机的油温 / 引擎），
--      原来那套 MWT 式的（右上机型卡、准星两边高度速度、六边形武器键）收起来；机头 ⊕；顶上航向罗盘；圆形小地图在右上
--   ② 右侧雷达屏：在屏幕右半边，写 RWS（真机缩写）、扫描区「±60° · 2 行」、量程；Alt+Q 换量程、Alt+R 关掉（写 OFF，雷达弹看不见目标）再开；
--      Alt+E 换模式 TWS → ACM（平显上画近战扫描区：平显视场一个框、Alt+Z 换竖扫两条竖线）→ 回 RWS
--   ③ 选红外弹（霹雳-10）、前方一架敌机：大圈小圈锁定前白、锁上红；锁定框写距离、接近速度、高度差
--   ④ 雷达告警圆盘：敌机雷达锁着我（服务器 rwrLock）→ 标型号、虚线；导弹打过来（rwr）→「MSL」；敌机的雷达按它的科技树版本取
--      （苏-30SM：歼-16 + TreeKey ru_su30sm 的 N011M 标「30」，不是歼-16 的「J16」）
--   ⑤ 数据链：自己打出去的霹雳-15（照战雷手动锁：R 选目标、Alt+F 锁定）在雷达屏上一个点、到目标一条线（导引头开机前虚线、开机后实线）
local T = dofile(MOCK_DIR .. "/common.lua")
local R, V3, CF, Enum = T.R, T.V3, T.CF, T.Enum
local check = T.check

local G = T.boot()
T.runUntil(function() return G.worldReady end, 900)
G.Config.Bots.minPerTeam = 0
local me = T.join("P1", 9301, true)
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 30)
local P = G.P[me]
P.team = "atk"
me.Team = G.TEAM.atk
me.Neutral = false
me:SetAttribute("Side", "atk")
G.pushOne(P)
R.run(1)
local C = T.C
T.act("deploy", "rifle", G.Map.LANDONLY and "base" or "fleet")
R.run(3)
check(P.alive, "出生了")
T.runUntil(function() return G.round.phase == "battle" end, 200, 1 / 10)
local AD = R.require(R.services.ReplicatedStorage:FindFirstChild("AirDefs"))

local function find(name)
  for _, d in ipairs(me.PlayerGui:GetDescendants()) do
    if d.Name == name then return d end
  end
end

print("① 坐进歼-20：左上参数表、机头 ⊕、航向罗盘；MWT 式的收起来")
local p0 = me.Character.HumanoidRootPart.Position
local cf = CF(p0.X, math.max(G.Map.ground(p0.X, p0.Z), 0) + 700, p0.Z)
local e = G.spawnAircraft("atk", "j20", cf, nil, P)
me.Character:PivotTo(cf * CF(4, 0, 0))
T.act("enterVeh", e.id)
R.run(0.2)
local st = C.fly
check(st ~= nil and st.pilot, "坐进了歼-20")
if not st then T.summary() return end
-- 12-06 起固定翼默认战雷鼠标瞄准：这个测试看的是界面，下面会直接把机头摆向靶机——鼠标瞄准时教官会把机头拉回准星圈。照原来的纯键盘跑
if C.flyMouseAim then C.flyMouseAim(false) end
st.ground = false
st.spd = st.d.vMil * 0.8
st.vel = st.cf.LookVector * st.spd
st.vdir = st.cf.LookVector
st.thr, st.gearWant, st.gear = 85, 0, 0
R.run(1.5)
check(C.wtFlightOn == true and C.wtFlightGui and C.wtFlightGui.Enabled, "战雷式界面开着")
local labs = {}
for _, d in ipairs(C.wtFlightGui:GetDescendants()) do
  if d:IsA("TextLabel") and d.Visible and string.match(d.Name, "^Lab%d+") then labs[d.Text] = true end
end
local want = { "wt.thr", "wt.ias", "wt.tas", "wt.mach", "wt.alt", "wt.ralt", "wt.aam", "wt.flare", "wt.chaff", "wt.fuel", "wt.oil", "wt.eng" }
local miss = {}
for _, k in ipairs(want) do if not labs[C.T(k)] then table.insert(miss, C.T(k)) end end
check(#miss == 0, "左上参数表各行都在" .. ((#miss > 0) and ("（缺 " .. table.concat(miss, " ") .. "）") or ""))
local nEng = 0
for _, d in ipairs(C.wtFlightGui:GetDescendants()) do
  if d:IsA("TextLabel") and d.Visible and d.Text == C.T("wt.eng") then nEng = nEng + 1 end
end
check(nEng == #(st.d.eng or {}) and nEng >= 2, "歼-20 两台发动机：两组油温 / 引擎（" .. nEng .. "）")
check(not T.visible(find("AirCard")) and not T.visible(find("AltBracket")) and not T.visible(find("AirWeapons")), "MWT 式的右上机型卡、高度速度括号、六边形武器键收起来了")
check(T.visible(find("WtBore")), "机头 ⊕")
check(T.visible(find("WtHeading")), "顶上航向罗盘")
local box = C.hudParts and C.hudParts.miniBox
check(box and box.AnchorPoint.X == 1, "圆形小地图在右上")

print("② 右侧雷达屏")
local scope = find("RadarScope")
check(scope and T.visible(scope) and scope.Position.X.Scale == 1 and scope.AnchorPoint.X == 1, "雷达屏贴着屏幕右边")
local mode = find("RadarMode")
check(mode and mode.Text == "RWS", "写 RWS（搜索，真机缩写：用户 11-27 定的）：" .. tostring(mode and mode.Text))
local zone, rng = find("RadarZone"), find("RadarRange")
local rdj = st.rd   -- 歼-20 的 KLJ-5（Radars.lua）：默认扫描方式 ±60° · 2 行
local sc1 = rdj and rdj.scans[1]
local zw = sc1 and string.format("%d°x%d°", 2 * math.min(sc1[1], rdj.az), math.floor(sc1[2] * 3.5 + 0.5)) or "?"   -- 战雷：宽 × 高（一行 3.5°）
check(sc1 ~= nil and zone and zone.Text == zw, "扫描区照战雷写宽 × 高（" .. zw .. "）：" .. tostring(zone and zone.Text))
local r0 = rng and rng.Text
-- 雷达键（用户 11-29「不要用到alt建」以后是单键：0 开关、7 量程、8 模式、9 扫描方式、Y 锁定；原来 Alt+R / Q / E / Z / F）
local RK = { Q = Enum.KeyCode.Seven, R = Enum.KeyCode.Zero, E = Enum.KeyCode.Eight, Z = Enum.KeyCode.Nine, F = Enum.KeyCode.Y }
local function altKey(code)
  T.tap(RK[code.Name] or code)
  R.run(0.2)
end
altKey(Enum.KeyCode.Q)
check(rng and rng.Text ~= r0, "7 换量程：" .. tostring(r0) .. " → " .. tostring(rng and rng.Text))
altKey(Enum.KeyCode.R)
check(mode.Text == "OFF" and C.radarOn and C.radarOn() == false, "0 关雷达：写 OFF")
altKey(Enum.KeyCode.R)
check(C.radarOn and C.radarOn() == true and mode.Text == "RWS", "再按一下又开了")
-- Alt+E 换模式：KLJ-5 有边扫边跟、近战；近战时平显上画扫描区（歼-20 第一种近战是平显视场：一个框）
altKey(Enum.KeyCode.E)
check(mode.Text == "TWS", "8：TWS（边扫边跟）：" .. tostring(mode.Text))
altKey(Enum.KeyCode.E)
local az = find("WtAcmZone")
local nEdge = 0
for _, d in ipairs(az and az:GetDescendants() or {}) do if d.Name == "AcmEdge" and T.visible(d) then nEdge = nEdge + 1 end end
check(mode.Text == "ACM HUD" and az and T.visible(az) and nEdge == 4, "再按：ACM HUD（近战平显视场），平显上画出扫描区的框（" .. nEdge .. " 条边）：" .. tostring(mode.Text))
altKey(Enum.KeyCode.Z)
nEdge = 0
for _, d in ipairs(az and az:GetDescendants() or {}) do if d.Name == "AcmEdge" and T.visible(d) then nEdge = nEdge + 1 end end
check(mode.Text == "ACM VS" and nEdge == 2, "9：ACM VS（竖扫），平显上两条竖线（" .. nEdge .. " 条）")
altKey(Enum.KeyCode.E)
check(mode.Text == "RWS" and not T.visible(az), "再按 8 回到 RWS，平显上的近战扫描区收起来")

print("③ 红外弹的大圈小圈：开了导引头才有，锁定前绿、锁上红；锁定框")
-- 靶机放在前面 3000 格（原来 600 格：歼-20 现在七百多格 / 秒，等界面那零点几秒就飞到它旁边了——离我 78 格、离轴 39°，导引头的圈里早没它了）
local fe = G.spawnAircraft("def", "f16", st.cf * CF(40, 15, -3000), nil, nil)
R.run(0.3)
for i, wid in ipairs(st.wl) do
  local w = AD.W[wid]
  if w and w.seeker == "ir" then st.wi = i end
end
st.lock, st.lockT = nil, 0
R.run(0.4)
local w = AD.W[st.wl[st.wi]]
check(w and w.seeker == "ir", "选了红外弹：" .. tostring(st.wl[st.wi]))
local cone, head = find("SeekerCone"), find("SeekerHead")
local function strokeOf(f) return f and f:FindFirstChildOfClass("UIStroke") end
-- 12-05 照战雷：导引头要先开（R）、冷却一秒；关着不画圈。这里把机头对准靶机以外的方向不好摆——先开导引头看冷却中的圈（常亮、绿），再让它锁
check(C.flySeeker() == "off" and not (head and T.visible(head)), "导引头关着：没有圈")
T.tap(Enum.KeyCode.R)
R.run(0.3)
check(C.flySeeker() == "warm" and cone and head and T.visible(cone) and T.visible(head), "按 R 开导引头（冷却中）：大圈、小圈都在")
local function isWhite(c) return c.R > 0.95 and c.G > 0.95 and c.B > 0.95 end
local function isRed(c) return c.R > 0.8 and c.G < 0.45 and c.B < 0.4 end   -- 12-05：红压了一档（Theme.C.BAD 216,84,68）
local function isGreen(c) return c.G > 0.7 and c.R < 0.6 and c.B < 0.6 end
check(cone and isGreen(strokeOf(cone).Color) and isGreen(strokeOf(head).Color), "锁定前：都是绿的（战雷：绿圈，锁上变红）")
C.flySeekerSkipWarm()
-- 小圈压到靶机上（机头朝它）：冷却完了进圈就锁
st.cf = R.CFrame.lookAt(st.cf.Position, fe.root.CFrame.Position)
R.run(0.3)
check(st.lock ~= nil and cone and isRed(strokeOf(cone).Color) and isRed(strokeOf(head).Color), "锁上了：都变红")
-- 12-03「雷达锁定框不要给我变大变小 保持那个大小 就用这三个锁定就行 其他图标去掉」：锁定框只给雷达锁着的那一架，导弹的锁看小圈
local lb = find("WtLockBox")
check(st.rdLock ~= nil or not (lb and T.visible(lb)), "红外弹锁上、雷达没锁：不套锁定框（只有大圈、小圈）")
local sel = find("WtSeeker")
check(sel and sel.Text == C.T("wt.seeker", C.T("wt.seekLock")), "底下写「导引头：已锁定」：" .. tostring(sel and sel.Text))

print("④ 雷达告警圆盘")
if fe then
  fe.root.CFrame = R.CFrame.lookAt(st.cf.Position + st.cf.RightVector * 900, st.cf.Position)   -- 在我右边、机头对着我
  R.run(0.3)
  R.as("client", function() C.wtRwrEvent("rwrLock", { by = fe.id }) end)
  R.run(0.2)
  local rwr = find("WtRwr")
  local tag, dash = nil, 0
  for _, d in ipairs(rwr:GetDescendants()) do
    if d:IsA("TextLabel") and d.Visible and d.Text == "F16" then tag = d end
    if d.Name == "RwrDash" and d.Visible then dash = dash + 1 end
  end
  check(tag ~= nil, "敌机雷达锁着我：标它的型号（F16）")
  check(tag and tag.Position.X.Offset > 75, "在圆盘右边（它在我右边）")
  check(dash >= 3, "锁着我：虚线连到中间（" .. dash .. " 段）")
  R.as("client", function() C.wtRwrEvent("rwr", { id = 1, w = "aim120" }) end)
  local msl = false
  for _ = 1, 8 do
    R.run(1 / 15)
    for _, d in ipairs(rwr:GetDescendants()) do if d:IsA("TextLabel") and d.Visible and d.Text == "MSL" then msl = true end end
  end
  check(msl, "导弹打过来：「MSL」")
  -- 敌机的雷达按科技树版本取：苏-30SM（借歼-16 的型号）机头对着我 → 告警器上标 N011M 的代号「30」
  local su = G.spawnAircraft("def", "j16", R.CFrame.lookAt(st.cf.Position - st.cf.RightVector * 1200, st.cf.Position), nil, nil)
  if su then su.model:SetAttribute("TreeKey", "ru_su30sm") end
  R.run(0.3)
  local tags = {}
  for _, d in ipairs(rwr:GetDescendants()) do if d:IsA("TextLabel") and d.Visible and d.Text ~= "" then tags[d.Text] = d end end
  check(tags["30"] ~= nil and tags["J16"] == nil, "苏-30SM 扫到我：标「30」（N011M），不是歼-16 的「J16」")
  check(tags["30"] and tags["30"].Position.X.Offset < 75, "在圆盘左边（它在我左边）")
  if su then G.removeEnt(su) end
end

print("⑤ 数据链：自己打出去的霹雳-15（真的打：服务器发弹、导引头开机时 shotAct）")
local pl15i = nil
for i, wid in ipairs(st.wl) do
  local ww = AD.W[wid]
  if ww and ww.seeker == "radar" then pl15i = pl15i or i end
end
check(pl15i ~= nil, "歼-20 挂着雷达弹")
if pl15i and fe then
  st.wi = pl15i
  local wid = st.wl[pl15i]
  local ww = AD.W[wid]
  fe.root.CFrame = st.cf * CF(30, 20, -3300)   -- 导引头开机距离（霹雳-15 2800 格）以外：先走数据链
  st.lock, st.lockT, st.rdSel = nil, 0, nil
  local locked = T.runUntil(function()
    fe.root.CFrame = C.fly.cf * CF(30, 20, -3300)   -- 自己在往前飞：敌机跟着摆在前方
    if not st.lock and C.radarHas(st, fe.model) then   -- 照战雷手动锁：雷达屏上有了它，R 选中、Alt+F 锁定
      T.tap(Enum.KeyCode.R)
      T.tap(Enum.KeyCode.Y)   -- Y 锁定（原来 Alt+F）
    end
    return st.lock ~= nil and st.lockT >= (ww.lockTime or 1)
  end, 8)
  check(locked, "雷达锁上了前方 3300 格的敌机（R 选中、Y 锁定）")
  if locked then
    R.as("client", function() C.R.Drive:FireServer({ op = "fire", w = wid, tgt = st.lock.id, aim = st.aimPt }) end)
    local fs = nil
    T.runUntil(function()
      for _, s in pairs(C.flyingShots) do if s.my and s.aw and s.aw.seeker == "radar" then fs = s end end
      return fs ~= nil
    end, 2)
    check(fs ~= nil, "打出去了（客户端收到这发弹）")
    R.run(0.1)
    local function scopeSegs()
      local dot, red, white = nil, 0, 0
      for _, d in ipairs(scope:GetDescendants()) do
        if d.Name == "Missile" and T.visible(d) then dot = d end
        if d.Name == "DlSeg" and T.visible(d) then
          local c = d.BackgroundColor3
          if c.R > 0.8 and c.G < 0.5 then red = red + 1 else white = white + 1 end
        end
      end
      return dot, red, white
    end
    local dot, red, white = scopeSegs()
    check(dot ~= nil, "雷达屏上有这发弹（一个点）")
    check(fs and not fs.act and white >= 2, "导引头开机前：虚线（" .. white .. " 段）")
    local act = T.runUntil(function() return fs.act == true end, 4)
    check(act, "飞近了、导引头开机：客户端收到 shotAct")
    R.run(1 / 30)   -- 收到 shotAct 的那一步雷达屏已经先画过了（模拟器一步里先 RenderStepped 再收事件）：再走一帧看（改之前在 6b254ba 上这一项也数出 0 段）
    dot, red, white = scopeSegs()
    check(red >= 6, "开机以后：红色实线（" .. red .. " 段）")
  end
end

T.summary()
