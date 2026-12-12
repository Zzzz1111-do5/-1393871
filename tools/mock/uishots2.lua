-- 机库里各个窗口的截图（模拟器，一次开服拍完）：python3 tools/mock/run.py tools/mock/uishots2.lua dir=<输出目录>
--   12-04 用户「目前游戏ui ai感卡通感很强」第二轮：机库顶栏、科技树以外的窗口也要逐个看——
--   11 设置 · 12 改装 · 13 乘员 · 14 资料卡 / 装甲 · 15 配弹 · 16 金币充值 · 17 帮助。每张写成 JSON（tools/mock/uidump.lua），
--   tools/mock/hud_render.py 画成图：for f in <目录>/*.json; do SS=2 BIG=1 python3 -I tools/mock/hud_render.py $f ${f%.json}.png; done
local T = dofile(MOCK_DIR .. "/common.lua")
local R = T.R
local check = T.check
local dir = TEST_ARGS:match("dir=(%S+)") or "."
local only = TEST_ARGS:match("only=(%S+)")
local dump = dofile(MOCK_DIR .. "/uidump.lua")

T.wtMode = true
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
local me = T.join("P1", 9401, true)
local C = T.C
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 60)
local P = G.P[me]
P.team = "atk"
me.Team = G.TEAM.atk
me.Neutral = false
me:SetAttribute("Side", "atk")
G.pushOne(P)
R.run(1.5)
T.leaveMenu()
R.run(1)
T.runUntil(function() return type(me:GetAttribute("Tree")) == "string" end, 20)
R.run(1)
check(C.hangarGui ~= nil and C.hangarGui.Visible, "机库显示着")

local function want(tag) return not only or only:find(tag, 1, true) ~= nil end
local function shot(tag, name)
  if not want(tag) then return end
  local items = dump(T, me, dir .. "/" .. tag .. "_" .. name .. ".json", true)
  print(string.format("拍了 %s_%s（%d 个元素）", tag, name, #items))
end
local function closeAll()
  for _, k in ipairs({ "modsGui", "crewGui", "infoGui" }) do if C[k] then C[k].Visible = false end end
  for _, n in ipairs({ "Settings", "CoinShop", "WtAmmo" }) do
    local g = me.PlayerGui:FindFirstChild(n)
    if g and g:IsA("ScreenGui") then for _, c in ipairs(g:GetChildren()) do if c:IsA("GuiObject") then c.Visible = false end end end
  end
  R.run(0.3)
end
local it, key, slot = nil, nil, 1
R.as("client", function() it, key, slot = C.hangarSel() end)
check(it ~= nil, "阵容里选中了一辆：" .. tostring(key))

local function open(tag, name, fn)
  if not want(tag) then return end
  local ok, err = pcall(function() R.as("client", fn) end)
  if not ok then print("  打不开 " .. name .. "：" .. tostring(err)) end
  R.run(0.8)
  shot(tag, name)
  closeAll()
end
open("12", "mods", function() C.openMods(it) end)
open("13", "crew", function() C.openCrew(C.treeState().nat, slot, key) end)
open("14", "info", function() C.openInfo(it) end)
open("15", "ammo", function() if C.openAmmo then C.openAmmo(key, nil) end end)
open("16", "coinshop", function() if C.openCoinShop then C.openCoinShop() end end)
open("11", "settings", function() C.openSettings() end)   -- 设置放最后：它开着时把机库收起，关的时候要走它自己的关闭（这里只是藏起来）
T.summary()
