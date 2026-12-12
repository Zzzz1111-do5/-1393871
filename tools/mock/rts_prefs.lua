-- 沙盘建国（模拟器）：设置（第八十七包）——python3 tools/mock/run.py tools/mock/rts_prefs.lua [shot=目录]
--   首都顶栏「设置」打开窗；总音量 50% → SoundService.Master 0.5；移轴景深关 → C.settings.dof = false；阴影关 → Lighting.GlobalShadows = false；
--   界面大小「大」→ C.uiMul = 1.15、首都界面整体放大；一秒后存进首都存档；重新读档：设置还在；Esc 关窗
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R = T.R
local check = T.check
local shotDir = TEST_ARGS:match("shot=(%S+)")
local dump = shotDir and dofile(MOCK_DIR .. "/uidump.lua")
T.rts = true
local G = T.boot()
local S = T.S
local me = T.join("P1", 7201, true)
R.run(1)
local C = T.C and (T.C.rtsC or T.C)
check(C ~= nil and C.openPrefs ~= nil, "客户端起来了、有设置")
if not C or not C.openPrefs then T.summary() return end
T.runUntil(function() return C.cap ~= nil and C.capReady end, 200, 0.1)
local lob = R.localPlayer.PlayerGui:FindFirstChild("RtsLobby")
for _, d in ipairs(lob and lob:GetDescendants() or {}) do if d.ClassName == "TextBox" then d.Text = "设置国" end end
local found = T.findButton("^建国$")
if found then T.press(found) end
T.runUntil(function() return C.cap and C.cap.name ~= "" end, 10, 0.1)
R.run(0.5)
local hud = R.localPlayer.PlayerGui:FindFirstChild("RtsCapitalHud")
local function capScale()
  for _, d in ipairs(hud and hud:GetDescendants() or {}) do
    if d.ClassName == "UIScale" then return d.Scale end
  end
  return 0
end
local k0 = capScale()
local prefsB = T.findButton("^设置$")
check(prefsB ~= nil, "首都顶栏有「设置」")
if prefsB then T.press(prefsB) end
R.run(0.2)
local pgui = R.localPlayer.PlayerGui:FindFirstChild("RtsPrefs")
check(pgui ~= nil and pgui.Enabled, "点了打开设置窗")
if dump then dump(T, me, shotDir .. "/prefs.json", true) end
local function pick(text, nth)
  local n = 0
  for _, d in ipairs(pgui:GetDescendants()) do
    if d.ClassName == "TextLabel" and d.Text == text and d.Parent and d.Parent.ClassName == "TextButton" then
      n = n + 1
      if n == (nth or 1) then T.press(d.Parent) return true end
    end
  end
  return false
end
check(pick("50%"), "点了音量 50%")
R.run(0.1)
local master = R.services.SoundService:FindFirstChild("Master")
check(master ~= nil and math.abs(master.Volume - 0.5) < 0.01, "总音量：SoundService.Master = " .. tostring(master and master.Volume))
check(pick("关", 2), "点了移轴景深「关」")
R.run(0.1)
check(C.settings and C.settings.dof == false, "移轴景深关了")
check(pick("关", 3), "点了阴影「关」")
R.run(0.1)
check(R.services.Lighting.GlobalShadows == false, "阴影关了（Lighting.GlobalShadows）")
check(pick("大"), "点了界面大小「大」")
R.run(0.3)
check(C.uiMul == 1.15, "界面大小：C.uiMul = " .. tostring(C.uiMul))
local k1 = capScale()
check(k1 > k0 * 1.1, string.format("首都界面整体放大了（%.3f → %.3f）", k0, k1))
R.run(1.6)
local raw = S.capRaw(me)
local pr = raw and raw.prefs
check(pr and pr.vol == 0.5 and pr.dof == false and pr.shadow == false and pr.ui == 1.15, "一秒后存进了首都存档（" .. (pr and string.format("vol %.2f dof %s shadow %s ui %.2f", pr.vol, tostring(pr.dof), tostring(pr.shadow), pr.ui) or "无") .. "）")
-- 本机的设置改回默认、重新读档：设置照存的回来（存档两次写至少隔 7 秒：等这一次写进 DataStore）
R.run(8)
C.prefs.vol, C.prefs.dof, C.prefs.shadow, C.prefs.ui = 1, true, true, 1
C.applyPrefs()
R.as("server", function() S.capLoad(me) end)
R.run(1)
check(C.prefs.vol == 0.5 and C.prefs.dof == false and C.prefs.ui == 1.15, "重新读档：设置照存的回来了")
T.key(R.Enum.KeyCode.Escape, true)
R.run(0.1)
T.key(R.Enum.KeyCode.Escape, false)
check(not pgui.Enabled, "Esc 关掉设置窗")
-- 坏数据：服务器自己洗
local cp = S.capCleanPrefs({ vol = 7, ui = 3, dof = "x", edge = false })
check(cp.vol == 1 and cp.ui == 1.15 and cp.dof == true and cp.edge == false and cp.shadow == true, "服务器洗设置：音量夹到 0～1、界面大小取最近的一档、乱写的当默认")
check(#R.errors == 0, "没有脚本报错" .. ((#R.errors > 0) and ("：" .. tostring(R.errors[1])) or ""))
T.summary()
