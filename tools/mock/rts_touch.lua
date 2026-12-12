-- 沙盘建国（模拟器）：手机操作（第八十六包）——python3 tools/mock/run.py tools/mock/rts_touch.lua [shot=目录]
--   模拟器设成只有触屏（R.touch = true：没有键盘鼠标），手指用 UserInputService.TouchStarted / Moved / Ended 打进去：
--   首都：一根手指拖平移、两根手指捏合推拉、摆放时左边有「取消」；沙盘：点一下选中建设车、点「展开」、
--   左边「全选部队」再点地面 = 走过去、「框选」拖框选兵、两根手指拧转镜头；引导的字换成「点」
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3 = T.R, T.V3
local check = T.check
local shotDir = TEST_ARGS:match("shot=(%S+)")
local dump = shotDir and dofile(MOCK_DIR .. "/uidump.lua")
R.touch = true
T.rts = true
local G = T.boot()
local S = T.S
check(S ~= nil, "沙盘建国的服务器起来了")
local me = T.join("P1", 7101, true)
R.run(1)
local C = T.C and (T.C.rtsC or T.C)
check(C ~= nil and C.cmd ~= nil, "客户端起来了")
if not C or not C.cmd then T.summary() return end
check(C.hasTouch == true and C.isTouch == true, "认出是手机（只有触屏）")
local UIS = R.services.UserInputService
local cam = R.workspace.CurrentCamera

-- 手指：down / move / up（同一根手指用同一个 InputObject）
local function finger(x, y) return { Position = V3(x, y, 0), UserInputType = R.Enum.UserInputType.Touch } end
local function down(f) R.as("client", function() UIS.TouchStarted:Fire(f, false) end) end
local function move(f, x, y) f.Position = V3(x, y, 0) R.as("client", function() UIS.TouchMoved:Fire(f) end) end
local function up(f) R.as("client", function() UIS.TouchEnded:Fire(f) end) end
local function tapAt(x, y)
  local f = finger(x, y)
  down(f)
  R.run(0.05)
  up(f)
  R.run(0.1)
end
local function drag(x0, y0, x1, y1, steps)
  local f = finger(x0, y0)
  down(f)
  for k = 1, steps or 6 do
    move(f, x0 + (x1 - x0) * k / (steps or 6), y0 + (y1 - y0) * k / (steps or 6))
    R.run(0.03)
  end
  up(f)
  R.run(0.1)
end
local function screenOf(p)
  local sp, on = cam:WorldToViewportPoint(p)
  return sp.X, sp.Y, on
end

---------------------------------------------------------------- 首都

T.runUntil(function() return C.cap ~= nil and C.capReady end, 200, 0.1)
check(C.capReady, "在首都")
-- 建国（不然弹窗挡着）
local lob = R.localPlayer.PlayerGui:FindFirstChild("RtsLobby")
for _, d in ipairs(lob and lob:GetDescendants() or {}) do if d.ClassName == "TextBox" then d.Text = "触屏国" end end
local found = T.findButton("^建国$")
if found then T.press(found) end
T.runUntil(function() return C.cap and C.cap.name ~= "" end, 10, 0.1)
R.run(0.5)
local tgui = R.localPlayer.PlayerGui:FindFirstChild("RtsTouch")
check(tgui ~= nil and tgui.Enabled, "首都里有手机按钮那一列（ScreenGui 开着）")
local x0, z0 = C.cam.tfx, C.cam.tfz
drag(500, 400, 700, 320)
R.run(0.3)
check(math.abs(C.cam.tfx - x0) + math.abs(C.cam.tfz - z0) > 5, string.format("首都：一根手指拖，镜头平移了（%.0f, %.0f → %.0f, %.0f）", x0, z0, C.cam.tfx, C.cam.tfz))
local d0 = C.cam.tdist
do
  local a, b = finger(560, 400), finger(720, 400)
  down(a) down(b)
  for k = 1, 6 do
    move(a, 560 - k * 15, 400)
    move(b, 720 + k * 15, 400)
    R.run(0.03)
  end
  up(a) up(b)
  R.run(0.2)
end
check(C.cam.tdist < d0 - 5, string.format("首都：两根手指张开，镜头推近了（%.0f → %.0f）", d0, C.cam.tdist))
R.as("client", function() C.capStartPlace("housing") end)
R.run(0.3)
local cancelB = C.touchBtns and C.touchBtns.cancel and C.touchBtns.cancel.b
check(cancelB ~= nil and cancelB.Visible, "首都摆放时左边有「取消」")
local tip = false
for _, t in ipairs(T.texts("点地面放下")) do tip = true end
check(tip, "摆放提示写「点地面放下」（不是左键右键）")
if cancelB then T.press(cancelB) end
R.run(0.2)
check(C.capPlace == nil, "点「取消」不摆了")

---------------------------------------------------------------- 出征、开局

T.press(T.findButton("^出征$"))
R.run(0.3)
local btn = T.findButton("^开战$")
if btn then T.press(btn) end
T.runUntil(function() return C.phase == "play" end, 10)
T.runUntil(function() return C.worldReady end, 400, 1 / 10)
R.run(1.5)
check(C.worldReady, "沙盘铺好了")
local allB = C.touchBtns and C.touchBtns.all and C.touchBtns.all.b
check(allB ~= nil and allB.Visible and C.touchBtns.box.b.Visible and C.touchBtns.home.b.Visible, "沙盘上左边一列：框选、加选、全选部队、取消选中、回基地")
-- 引导换成「点」的说法
local gTxt = ""
for _, d in ipairs(R.localPlayer.PlayerGui:FindFirstChild("RtsGuide") and R.localPlayer.PlayerGui.RtsGuide:GetDescendants() or {}) do
  if d.ClassName == "TextLabel" and d.TextSize == 13 then gTxt = d.Text end
end
check(string.find(gTxt, "点一下", 1, true) ~= nil, "新手引导的提示换成了手机的说法（" .. gTxt .. "）")
-- 点一下建设车
local mcv
for _, v in pairs(C.units) do if v.owner == C.you and v.key == "mcv" then mcv = v end end
if mcv and mcv.cur then C.camJump(mcv.cur.p.X, mcv.cur.p.Z) end
R.run(1)
local mx, my, on = screenOf(mcv and mcv.cur and mcv.cur.p or V3())
check(on, "建设车在屏幕上")
tapAt(mx, my)
check(mcv and C.sel[mcv.id] == true, "点一下：选中了建设车")
if dump then dump(T, me, shotDir .. "/touch_mcv.json", true) end
local dep = T.findButton("展开")
if not dep then
  for _, d in ipairs(R.localPlayer.PlayerGui:GetDescendants()) do
    if d.ClassName == "TextLabel" and d.Text == "展开" and d.Parent and d.Parent.ClassName == "TextButton" then dep = d.Parent end
  end
end
check(dep ~= nil, "左下有「展开」按钮")
if dep then T.press(dep) end
R.run(4)
local hq
for _, b in pairs(C.blds) do if b.owner == C.you and b.key == "hq" then hq = b end end
check(hq ~= nil, "点「展开」：展开成指挥中心了")
-- 全选部队、点地面
T.press(allB)
R.run(0.2)
local nSel = 0
for id in pairs(C.sel) do if id > 0 then nSel = nSel + 1 end end
check(nSel >= 3, "「全选部队」选上了 " .. nSel .. " 个")
local movedIds = nil
local cmd0 = C.cmd
C.cmd = function(op, a, ...)
  if op == "move" and type(a) == "table" then movedIds = a end
  return cmd0(op, a, ...)
end
local vs = cam.ViewportSize
tapAt(vs.X * 0.55, vs.Y * 0.35)
C.cmd = cmd0
check(movedIds ~= nil and #movedIds >= 3, "点地面：选着的兵走过去（" .. (movedIds and #movedIds or 0) .. " 个）")
R.run(2)
-- 框选：先取消选中，开「框选」拖一个框盖住全屏
T.press(C.touchBtns.clear.b)
R.run(0.1)
local nAfterClear = 0
for _ in pairs(C.sel) do nAfterClear = nAfterClear + 1 end
check(nAfterClear == 0, "「取消选中」")
T.press(C.touchBtns.box.b)
R.run(0.1)
check(C.touchBox == true and C.touchBtns.box.u.Visible, "「框选」开着（按钮底下一道琥珀线）")
local camX0 = C.cam.tfx
drag(20, 60, vs.X - 330, vs.Y - 20, 8)
local nBox = 0
for id in pairs(C.sel) do if id > 0 then nBox = nBox + 1 end end
check(nBox >= 2, "框选开着拖一个框：框里的兵选上了（" .. nBox .. "）")
check(math.abs(C.cam.tfx - camX0) < 1, "框选开着拖的时候镜头不动")
T.press(C.touchBtns.box.b)
R.run(0.1)
-- 两根手指拧：镜头转
local yaw0 = C.cam.tyaw
do
  local a, b = finger(500, 360), finger(700, 360)
  down(a) down(b)
  for k = 1, 6 do
    local ang = k * 0.12
    move(a, 600 - 100 * math.cos(ang), 360 - 100 * math.sin(ang))
    move(b, 600 + 100 * math.cos(ang), 360 + 100 * math.sin(ang))
    R.run(0.03)
  end
  up(a) up(b)
  R.run(0.2)
end
check(math.abs(C.cam.tyaw - yaw0) > 0.3, string.format("两根手指拧：镜头转了（%.2f 弧度）", C.cam.tyaw - yaw0))
if dump then dump(T, me, shotDir .. "/touch_hud.json", true) end
check(#R.errors == 0, "没有脚本报错" .. ((#R.errors > 0) and ("：" .. tostring(R.errors[1])) or ""))
T.summary()
