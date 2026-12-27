-- 设置界面 + 兑换码（用户 11-25「设置一个兑换码 在设置里」「那个设置界面不好看 重做」「兑换码Zhengyongshuo直接解锁所有载具」）：
--   python3 tools/mock/run.py tools/mock/settings.lua
--   ① 进服不出主菜单，直接机库（用户 11-25「把游戏界面开头那个 play 啥的界面删了」）② 机库齿轮打开设置，四个页签；开关生效、存档 ③ 兑换码错的 / 对的 / 再兑
local T = dofile(MOCK_DIR .. "/common.lua")
local R = T.R
local check = T.check
if TEST_ARGS:match("touch") then
  R.touch = true
  R.vpW, R.vpH = 844, 390
end
T.wtMode = true
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
local TT = R.require(R.services.ReplicatedStorage:FindFirstChild("TechTree"))
local me = T.join("P1", 9701, true)
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 60)
local P = G.P[me]
T.leaveMenu()
R.run(1)
local C = T.C
print("① 进服：不出主菜单，直接是机库")
check(not (C.menuShown and C.menuShown()), "主菜单没出来")
check(C.hangarGui and C.hangarGui.Visible, "机库开着")
print("② 机库顶栏的齿轮打开设置")
local function find(root, name)
  for _, c in ipairs(root and root:GetDescendants() or {}) do if c.Name == name then return c end end
end
local sb = find(C.hangarGui, "SettingsBtn")
check(sb ~= nil, "机库顶栏有「设置」")
if sb then T.press(sb) end
R.run(0.3)
check(C.settingsShown and C.settingsShown(), "设置打开了")
-- 12-18 用户「聊天框的位置会挡住我输入兑换码的那个位置」：Roblox 自带的聊天窗、输入条（CoreGui，压在所有界面上面）开着设置时收起来
local TCS = R.services.TextChatService
local chatW = TCS and TCS:FindFirstChildOfClass("ChatWindowConfiguration")
local chatI = TCS and TCS:FindFirstChildOfClass("ChatInputBarConfiguration")
check(chatW ~= nil and chatW.Enabled == false and chatI ~= nil and chatI.Enabled == false and R.coreGui.Chat == false,
  string.format("开着设置：自带聊天窗、输入条收起来了（窗 %s、输入条 %s、CoreGui %s）", tostring(chatW and chatW.Enabled), tostring(chatI and chatI.Enabled), tostring(R.coreGui.Chat)))
local sg = C.settingsGui
for _, k in ipairs({ "main", "ctl", "ground", "air", "snd", "code" }) do check(find(sg, "Nav_" .. k) ~= nil, "导航 " .. k) end
check(find(sg, "Search") ~= nil and find(sg, "Drop_lang") ~= nil and find(sg, "Drop_ui") ~= nil, "搜索框、语言和界面比例下拉框")
-- 勾选：反转 Y（操作设置）
T.press(find(sg, "Nav_ctl"))
R.run(0.2)
local seg = find(sg, "Check_invY")
if seg then T.press(seg) end
R.run(1)
check(C.invertY == true, "反转 Y 生效")
local js = me:GetAttribute("Prefs")
check(type(js) == "string" and js:find("invY") ~= nil and js:find("true") ~= nil, "服务器存下了设置：" .. tostring(js))
check(P.data and P.data.prefs and P.data.prefs.invY == true, "存在存档里")
-- 用户 11-28「默认飞机不要准心控制吧 就键盘控制」：默认纯键盘；12-06「直升机和战机都改成圆环跟着准心 然后右键摁住屏幕推动视角」：
--   默认改回战雷鼠标瞄准——设置版本 4 以前的存档里的 airAim（当时的默认纯键盘）不认，换成鼠标瞄准；新存档照存的
check(C.airMouseAim == true, "固定翼默认战雷鼠标瞄准（12-06）")
me:SetAttribute("Prefs", '{"airAim":"kb","pv":3,"sens":1}')
R.run(0.5)
check(C.airMouseAim == true, "老存档里的「纯键盘」（当时的默认值）换成鼠标瞄准")
R.run(1.5)   -- 换了新默认会马上存一次（带上 pv）：等它发完、服务器写回来
check(P.data and P.data.prefs and P.data.prefs.pv == 5 and P.data.prefs.airAim == "mouse", "换成新默认以后存了一次（带上设置版本 pv）")
me:SetAttribute("Prefs", '{"airAim":"kb","pv":4}')
R.run(0.5)
check(C.airMouseAim == false, "新存档里自己选的纯键盘照旧")
C.setPref("airAim", "mouse")
R.run(1)
-- 交战区沙色（只调本机体素）：12-27 沙子的底色和光照照微电影一起重配，默认归零——老存档里的 −20 是当时的默认，换成新的；
--   新存档里自己调过的照旧，本机体素的沙色压深、压黄
do
  local Mp = C.Map
  local base = Mp and Mp.COLORS and Mp.COLORS.Sand
  local Tn = R.workspace.Terrain
  local function sandNow() local okC, c = pcall(function() return Tn:GetMaterialColor(R.Enum.Material.Sand) end) return okC and c or nil end
  me:SetAttribute("Prefs", '{"sand":-20,"pv":5}')
  R.run(0.5)
  C.sandToneNow()
  local c = sandNow()
  check(base and c and c.R < base.R * 0.85 and c.B < base.B * 0.75 and c.R > base.R * 0.7,
    string.format("自己调到 −20 的：体素沙色压深压黄（%.2f,%.2f,%.2f ← %.2f,%.2f,%.2f）", c and c.R or -1, c and c.G or -1, c and c.B or -1,
      base and base.R or -1, base and base.G or -1, base and base.B or -1))
  check(C.sandBase == base, "记着调之前的原色（训练场远处照它上色）")
  C.setPref("sand", 0)
  R.run(1.5)
  me:SetAttribute("Prefs", '{"sand":-20,"pv":4}')
  R.run(0.5)
  C.sandToneNow()
  c = sandNow()
  check(base and c and math.abs(c.R - base.R) + math.abs(c.G - base.G) + math.abs(c.B - base.B) < 0.01,
    string.format("老存档的 −20 换成新默认 0：照原色（%.2f,%.2f,%.2f）", c and c.R or -1, c and c.G or -1, c and c.B or -1))
  R.run(1.5)   -- 老存档换了新默认会存一次：等它发完（发出去之前服务器回来的值不读）
end
-- 用户 11-28「设置里增加一个画质调整」：主要参数里「画质」；选了档 G.perfK 钉在那一档（自动画质不调），「低」关场景阴影；存档
T.press(find(sg, "Nav_main"))
R.run(0.2)
check(find(sg, "Drop_gfx") ~= nil, "主要参数里有「画质」下拉框")
C.setPref("gfx", "low")
R.run(1)
local Lt = R.services.Lighting
check(C.gfxK == 0.55 and C.perfK == 0.55 and Lt.GlobalShadows == false, string.format("画质「低」：画多细 %.2f、场景阴影 %s", C.perfK or -1, tostring(Lt.GlobalShadows)))
check(P.data and P.data.prefs and P.data.prefs.gfx == "low", "画质存进了存档")
C.setPref("gfx", "ultra")
R.run(0.5)
check(C.perfK == 1.2 and Lt.GlobalShadows == true, "画质「极高」：画多细 1.2、阴影开回来")
C.setPref("gfx", "auto")
R.run(0.5)
check(C.gfxK == nil, "画质「自动」：按帧率自己调")
do
  local search = find(sg, "Search")
  local ui = R.services.UserInputService
  local n = #ui.InputChanged.conns
  local gfx = find(sg, "Drop_gfx")
  for i = 1, 12 do search.Text = "sens" search.Text = "画质" end
  check(#ui.InputChanged.conns == n and T.findNamed("Drop_gfx") == gfx, "重复搜索复用设置项，输入监听数量不变")
  T.press(gfx)
  T.press(find(sg, "Opt_2"))
  check(gfx.Text == "低" and C.gfxK == 0.55, "在搜索结果里切画质，选项文字立即跟着更新")
  C.setPref("sand", -32)
  T.press(find(sg, "Done"))
  R.as("client", function() C.openSettings("gfx") end)
  check(C.gfxK == 0.55 and C.sandToneS == -0.32, "马上关掉重开设置，不读旧回显覆盖尚未发出的改动")
  R.run(1)
  check(P.data.prefs.sand == -32 and P.data.prefs.gfx == "low", "调整后的沙色和画质都存到服务器")
  check(find(sg, "FrameTime").Text:find("FPS") and not C.perfPanel.Enabled, "设置内查看帧率，不用打开调试面板")
  C.setPref("ui", 1.3)
  T.press(find(sg, "Drop_lang"))
  local list = find(sg, "DropList")
  local scale = find(sg, "Root"):FindFirstChildOfClass("UIScale").Scale
  check(list.Position.Y.Offset >= 0 and (list.Position.Y.Offset + list.Size.Y.Offset) * scale <= (R.vpH or 720), "界面特大档的语言选项仍在屏内")
  T.press(find(sg, "Nav_heli"))
  local content = find(sg, "Content")
  check(content:IsA("ScrollingFrame") and content.CanvasSize.Y.Offset > (R.vpH or 720) / scale - 200, "放大后可滚动到最后一行设置")
  T.press(find(sg, "Key_hkHover"))
  T.press(find(sg, "Nav_main"))
  T.tap(T.Enum.KeyCode.U)
  check(C.heliKeys.hover == T.Enum.KeyCode.H, "切换分类会取消等待中的改键")
  local track = find(sg, "Track_sand")
  local function finger(k)
    return { UserInputType = T.Enum.UserInputType.Touch, Position = T.V3(track.AbsolutePosition.X + track.AbsoluteSize.X * k, 0, 0) }
  end
  local finger1, finger2 = finger(0), finger(1)
  R.as("client", function()
    find(sg, "Hit_sand").InputBegan:Fire(finger1)
    ui.InputChanged:Fire(finger2)
    ui.InputEnded:Fire(finger2)
  end)
  check(C.sandToneS == -0.5, "第二根手指不会干扰滑块")
  R.as("client", function()
    finger1.Position = finger2.Position
    ui.InputChanged:Fire(finger1)
    ui.InputEnded:Fire(finger1)
  end)
  check(C.sandToneS == 0.2, "第一根手指仍能继续拖动")
  T.press(find(sg, "Reset"))
  R.run(0.8)
end
-- 兑换码：错的、对的
print("③ 兑换码")
T.press(find(sg, "Nav_code"))
R.run(0.2)
local box = C.settingsRedeemBox
box.Text = "wrongcode"
T.press(find(sg, "RedeemBtn"))
R.run(0.5)
local res = find(sg, "RedeemRes")
check(res and res.Text:find("不对") ~= nil, "错的码：" .. tostring(res and res.Text))
R.run(2.2)
box.Text = "  ZhengYongShuo "
T.press(find(sg, "RedeemBtn"))
R.run(0.8)
check(res and res.Text:find("兑换成功") ~= nil, "对的码：" .. tostring(res and res.Text))
local t = G.treeOf(P)
local all, n = true, 0
for key in pairs(TT.byKey) do
  n = n + 1
  if not (TT.researched(t, key) and TT.owned(t, key)) then all = false end
end
check(all, "科技树 " .. n .. " 辆全部研究完、买下")
R.run(2.2)
T.press(find(sg, "RedeemBtn"))
box.Text = "zhengyongshuo"
T.press(find(sg, "RedeemBtn"))
R.run(0.8)
print("  再兑一次：", res and res.Text)
-- 关掉
T.press(find(sg, "Done"))
R.run(0.2)
check(not C.settingsShown(), "「完成」关掉")
check(chatW and chatW.Enabled == true and chatI and chatI.Enabled == true and R.coreGui.Chat == true, "关了设置：聊天窗、输入条放回来")
-- 原来就关着的（车内视角把 CoreGui 整个关了）：开、关设置都不去动它
R.services.StarterGui:SetCoreGuiEnabled(R.Enum.CoreGuiType.Chat, false)
chatW.Enabled = false
R.as("client", function() C.openSettings("code") end)
R.run(0.2)
R.as("client", function() C.closeSettings() end)
R.run(0.2)
check(R.coreGui.Chat == false and chatW.Enabled == false and chatI.Enabled == true, "原来关着的聊天窗：关了设置照旧关着（不会被打开）")
R.services.StarterGui:SetCoreGuiEnabled(R.Enum.CoreGuiType.Chat, true)
chatW.Enabled = true
print(T.summary and T.summary() or "")
