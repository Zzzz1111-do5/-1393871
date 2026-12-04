-- 防空车开镜（模拟器）：python3 tools/mock/run.py tools/mock/aascope.lua [shot=<目录>]
--   12-02 用户「防空车开镜是这样的」+ 截图（战雷防空车的瞄准镜）：
--   ① 坐上猎豹 1A2、开镜：分划是防空瞄准镜那套（SightDefs aa）——横线、竖线铺满全屏从中心穿过，横线上 8 16 24 32 密位写数；顶上航向带是绿的
--   ② 前面一架敌机、雷达扫到：整个方框（绿细线）、框里一个小三角，框边不写字；提前量是白色细圈，不拉连线、不写飞行时间
--   ③ Q 锁定：锁着的是一个大方框（不带三角），状态行只写距离
--   ④ 换毒刺（地空导弹）：大圈绿、导引头小圈白
--   ⑤ 关镜：回到原来那套（四角框、框下写型号和距离）
--   shot=：开镜、锁定两张界面写成 JSON（tools/mock/hud_render.py 画图）
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3, CF, Enum = T.R, T.V3, T.CF, T.Enum
local check = T.check
local SHOT = TEST_ARGS and TEST_ARGS:match("shot=(%S+)")

local G = T.boot()
R.services.Workspace:SetAttribute("DayFix", 12.5)
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
if G.botsClear then G.botsClear() end
local me = T.join("P1", 8147, true)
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
local RS = R.services.ReplicatedStorage
local VD = R.require(RS:FindFirstChild("VehDefs"))
local Map = G.Map
local cam = R.workspace.CurrentCamera

local VEH = "gepard1a2"
local def = VD.get(VEH)
local hrp = me.Character and me.Character:FindFirstChild("HumanoidRootPart")
local hp = hrp and hrp.Position or V3(Map.CAMP.x, 0, Map.CAMP.z)
local bx, bz = hp.X + 16, hp.Z
for k = 0, 23 do
  local a = k / 24 * math.pi * 2
  local x, z = hp.X + math.cos(a) * 20, hp.Z + math.sin(a) * 20
  if Map.isLand(x, z) and Map.slope(x, z) < 0.2 then bx, bz = x, z break end
end
local e = G.newVehicle("def", VEH, G.vehBaseAt(def, bx, bz, V3(0, 0, -1)))
if hrp then me.Character:PivotTo(CF(bx + def.W / 2 + 4, Map.height(bx, bz) + 3, bz)) end
R.run(0.5)
T.act("enterVeh", e.id)
R.run(0.5)
local st = C.drive
check(P.vehicle == e and st ~= nil, "坐上了猎豹 1A2")
if not st then T.summary() return end
T.runUntil(function() return G.round.phase == "battle" end, 60)
T.runUntil(function() local pw = C.aaRadarPower and C.aaRadarPower() return pw == "on" or pw == "none" end, 12, 0.1)

local function find(name, root)
  for _, d in ipairs((root or me.PlayerGui):GetDescendants()) do
    if d.Name == name then return d end
  end
end
local function shown(f) return f ~= nil and T.visible(f) end

print("① 开镜：防空瞄准镜的分划")
R.as("client", function() C.driveSetSight(true) end)
R.run(1.2)
check(st.sight == true, "开镜了")
check(C.gunSightFamily == "aa", "防空车用防空瞄准镜（" .. tostring(C.gunSightFamily) .. "）")
local vp = cam.ViewportSize
local rc = find("Reticle")
local fullH, fullV = false, false
local labs = {}
for _, f in ipairs(rc and rc:GetChildren() or {}) do
  if f.Visible and f.Name == "L" then
    if f.Size.X.Offset >= vp.X and math.abs(f.Position.Y.Offset) <= 0.5 then fullH = true end
    if f.Size.Y.Offset >= vp.Y and math.abs(f.Position.X.Offset) <= 0.5 then fullV = true end
  elseif f.Visible and f.Name == "T" then
    labs[f.Text] = (labs[f.Text] or 0) + 1
  end
end
check(fullH and fullV, "横线、竖线铺满全屏、从中心穿过")
check((labs["8"] or 0) >= 2 and (labs["16"] or 0) >= 2 and (labs["24"] or 0) >= 2 and (labs["32"] or 0) >= 2, "横线两边写着 8 16 24 32 密位")
local tape = find("Tape")
local green = 0
for _, f in ipairs(tape and tape:GetChildren() or {}) do
  if f.Visible and f.Name == "L" and f.BackgroundColor3.G > 0.6 and f.BackgroundColor3.R < 0.4 then green = green + 1 end
end
check(shown(tape) and green >= 6, "顶上航向带是绿的（" .. green .. " 根刻度）")
-- 12-02 用户「它是圆形 非常细的线 清晰的线」：和十字同心的一个大圆圈（绿色、一像素），一直在
local ring = find("AaRing")
local rs = ring and ring:FindFirstChildOfClass("UIStroke")
check(shown(ring) and rs and rs.Thickness <= 1 and rs.Color.G > 0.6 and rs.Color.R < 0.4, "中间一个大圆圈：绿色、一像素")
check(ring and math.abs(ring.Size.X.Offset - vp.Y * 0.6) <= 2 and ring.Position.X.Scale == 0.5 and ring.Position.Y.Scale == 0.5,
  string.format("圆圈和十字同心、直径 %s 像素（屏高 %d 的 0.6；12-03「镜子太小了」从 0.43 放大）", ring and tostring(ring.Size.X.Offset) or "-", vp.Y))
-- 12-03「aa车那个也没有渐变现在」：圆形渐暗——一圈套一圈（每圈伸到外面黑圈底下），从屏高 45% 的半径开始暗，外面纯黑
do
  local sv = me.PlayerGui:FindFirstChild("SightVig")
  local gs = sv and sv:FindFirstChild("Vig")   -- 12-04：暗角单独一层、垫在界面下面
  local rs, inner, outerBlack = {}, nil, nil
  for _, f in ipairs(gs and gs:GetChildren() or {}) do
    if f.Name == "VigR" and f.Visible then table.insert(rs, f) if not inner or f.Size.X.Offset < inner.Size.X.Offset then inner = f end end
    if f.Name == "VigOut" and f.Visible then outerBlack = f end
  end
  local nested = outerBlack ~= nil
  for _, f in ipairs(rs) do
    local k = f:FindFirstChildOfClass("UIStroke")
    if not k or f.Size.X.Offset + 2 * k.Thickness < outerBlack.Size.X.Offset then nested = false end
  end
  check(#rs >= 16 and nested, string.format("防空镜：%d 圈套着的圆形渐暗，每圈伸到外面的黑圈底下（不对缝）", #rs))
  check(inner and inner.Size.X.Offset >= vp.Y * 0.88, string.format("中间清楚的圆够大（直径 %s，屏高 %d）", inner and tostring(inner.Size.X.Offset) or "-", vp.Y))
  local edge = 0
  for _, f in ipairs(gs and gs:GetChildren() or {}) do if f.Name == "VigG" and f.Visible then edge = edge + 1 end end
  check(edge == 0, "防空镜不用坦克镜的四边渐黑")
end

print("② 前面一架敌机：整个绿方框带小三角，不写字")
local base = st.root * CF(0, -def.H / 2, 0)
local fwd = V3(base.LookVector.X, 0, base.LookVector.Z).Unit
local right = V3(-fwd.Z, 0, fwd.X)
local gy = Map.height(bx, bz)
local p0 = V3(bx, gy + 500, bz) + fwd * 2600 - right * 100   -- 搜索雷达有最近距离（同 radarsync ⑥ 的摆法）
local foe = G.newEnt({ kind = "air", team = "atk", cat = "air", hp = 900, size = V3(16, 6, 24), cf = R.CFrame.lookAt(p0, p0 + right), air = true })
foe.model:SetAttribute("Model", "j20")
local fly = { p = p0, v = right * 40 }
R.Heartbeat:Connect(function(dt)
  if foe.alive then
    fly.p = fly.p + fly.v * dt
    G.moveEnt(foe, R.CFrame.lookAt(fly.p, fly.p + fly.v))
  end
end)
local function lookAt(p)
  local d = (p - cam.CFrame.Position).Unit
  st.camYaw = math.atan2(-d.X, -d.Z)
  st.camPitch = math.max(-0.75, math.min(0.6, math.asin(d.Y)))
end
lookAt(fly.p)
R.run(2.5)
local gui = me.PlayerGui:FindFirstChild("AaFcs")
-- 画着的目标框：有 UIStroke（开镜的整框）或者四个角
local function boxesNow()
  local out = {}
  for _, f in ipairs(gui and gui:GetChildren() or {}) do
    if f:IsA("Frame") and f.Visible and f.Name == "AaBox" then
      local sk = f:FindFirstChildOfClass("UIStroke")
      local txt = nil
      for _, l in ipairs(f:GetChildren()) do if l:IsA("TextLabel") and l.Visible and l.Text:find("km", 1, true) then txt = l.Text end end
      local tri = 0
      for _, c in ipairs(f:GetChildren()) do if c:IsA("Frame") and c.Visible and math.abs(c.Rotation) > 30 then tri = tri + 1 end end
      if (sk and sk.Enabled and f.Size.X.Offset >= 20) or txt then
        table.insert(out, { f = f, full = sk ~= nil and sk.Enabled, txt = txt, tri = tri, col = sk and sk.Color })
      end
    end
  end
  return out
end
local bs = boxesNow()
local b1 = bs[1]
check(b1 ~= nil and b1.full and b1.txt == nil, "敌机画了整个方框、框边不写字（" .. tostring(b1 and b1.txt) .. "）")
check(b1 ~= nil and b1.tri == 0, "框里不再画小三角（12-03「其他图标去掉」；斜线 " .. tostring(b1 and b1.tri) .. "）")
check(b1 ~= nil and b1.col and b1.col.G > 0.45 and b1.col.G > b1.col.R * 1.5, "方框是绿的（射程外暗一点的绿）")
if SHOT then dofile(MOCK_DIR .. "/uidump.lua")(T, me, SHOT .. "/aascope.json", true) end

print("③ Q 锁定：大方框、状态行只写距离")
T.tap(Enum.KeyCode.Q)
R.run(0.4)
local fs = C.aaFcsState and C.aaFcsState()
check(fs and fs.lockId ~= nil, "锁定了")
bs = boxesNow()
-- 12-03「雷达锁定框不要给我变大变小 保持那个大小」：锁上了框还是原来那么大
local sizes, same = {}, #bs > 0
for _, b in ipairs(bs) do
  table.insert(sizes, b.f.Size.X.Offset)
  if b.f.Size.X.Offset ~= math.floor(vp.Y * 0.045) or b.tri ~= 0 then same = false end
end
check(same, "锁着的框和没锁的一样大（" .. table.concat(sizes, "、") .. " 像素）、不带三角")
local status = gui:FindFirstChild("AaStatus")
check(status and status.Text:match("^%d+%.%d km"), "状态行只写距离：" .. tostring(status and status.Text))
-- 提前量（锁着的那个一直算）：白色细圈（压上了变绿），不拉连线、不写飞行时间
local leadF, leadTxt = nil, nil
for _, f in ipairs(gui:GetChildren()) do
  if f:IsA("Frame") and f.Visible and f.Size.X.Offset == 20 and f:FindFirstChildOfClass("UIStroke") then leadF = f end
  if f:IsA("TextLabel") and f.Visible and f.Text:match("^%d+%.%ds$") then leadTxt = f.Text end
end
local ls = leadF and leadF:FindFirstChildOfClass("UIStroke")
check(ls ~= nil and ls.Color.G > 0.75 and ls.Color.B > 0.35, "提前量：白色（压上了绿色）细圈")
check(leadTxt == nil, "不写飞行时间（" .. tostring(leadTxt) .. "）")
if SHOT then dofile(MOCK_DIR .. "/uidump.lua")(T, me, SHOT .. "/aascope_lock.json", true) end

print("④ 换毒刺：大圈是镜上那个圆、导引头小圈白")
st.wi = 2
R.run(0.4)
check(def.weapons[st.wi] == "sfim92", "换成毒刺（" .. tostring(def.weapons[st.wi]) .. "）")
local cone, head = gui:FindFirstChild("AaMslCone"), gui:FindFirstChild("AaMslHead")
local sc = cone and cone:FindFirstChildOfClass("UIStroke")
local sh = head and head:FindFirstChildOfClass("UIStroke")
check(cone and not cone.Visible and shown(find("AaRing")), "开镜：大圈就是瞄准镜上那个圆（火控不再画第二个）")
local mouse = find("AaMouse")
local msk = mouse and mouse:FindFirstChildOfClass("UIStroke")
-- 12-03「小圈 没锁上时停在圈中间 白色；锁上以后滑到目标身上跟着它走、变红」：开镜没锁时正中那个白色细圈（鼠标）就是它，锁着就多一个红的小圈压在目标上
local lk4 = C.aaFcsState and C.aaFcsState().lockId ~= nil
if lk4 then
  R.run(0.4)
  local tp = cam:WorldToViewportPoint(fly.p)
  local dd = math.sqrt((head.Position.X.Offset - tp.X) ^ 2 + (head.Position.Y.Offset - tp.Y) ^ 2)
  check(head and head.Visible and sh and sh.Color.R > 0.9 and sh.Color.G < 0.4 and dd < 40, string.format("锁着：导引头小圈滑到那一架身上、红的（离目标 %.0f 像素）", dd))
else
  check(head and not head.Visible and shown(mouse) and msk and msk.Color.R > 0.9 and msk.Thickness <= 1, "没锁：正中白色细圈（鼠标）就是导引头小圈")
end
if SHOT then dofile(MOCK_DIR .. "/uidump.lua")(T, me, SHOT .. "/aascope_sam.json", true) end
st.wi = 1
R.run(0.3)

print("⑤ 关镜：回到原来那套")
R.as("client", function() C.driveSetSight(false) end)
R.run(0.6)
bs = boxesNow()
local corner = nil
for _, b in ipairs(bs) do if not b.full and b.txt then corner = b end end
check(corner ~= nil, "四角框、框下写型号和距离（" .. tostring(corner and corner.txt) .. "）")
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "):sub(1, 600))
T.summary()
