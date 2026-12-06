-- 战雷式的兵种图标（模拟器）：python3 tools/mock/run.py tools/mock/icons.lua
--   用户 12-01「然后你把图标也和战雷对其」（吊舱 / 平显瞄准标记、地图上的载具图标、头顶标记和击杀提示、武器栏 / 弹药 / 科技树）——WtIcons.lua：
--   ① 兵种：坦克 = 中坦、步战车 / 侦察车 = 轻坦、防空车、歼击车、自行火炮；战斗机、攻击机、轰炸机、直升机（按型号、科技树键、实体模型都认得）
--   ② 画出来：每种一组方块，颜色能换；同一个框换兵种重画
--   ③ 小地图：自己人的坦克画成兵种图标（不是方块）
--   ④ 击杀栏：「名字 [图标] 车名 击毁 [图标] 车名 名字」一行
--   ⑤ 被发现的敌人头顶：红色兵种图标 + 距离；自己人的车头顶：绿色兵种图标
local T = dofile(MOCK_DIR .. "/common.lua")
local R, V3 = T.R, T.V3
local check = T.check

local G = T.boot()
G.fortsHold = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 120)
local me = T.join("P1", 6303, true)
T.runUntil(function() return G.round and G.round.phase == "battle" end, 200)
local P = G.P[me]
P.team = "atk"
me.Team = G.TEAM.atk
me.Neutral = false
me:SetAttribute("Side", "atk")
G.pushOne(P)
R.run(1)
local C = T.C
T.act("deploy", "rifle", G.Map.LANDONLY and "baseAir" or "af2")
R.run(2)
check(P.alive, "出生了")
local VD = R.require(R.services.ReplicatedStorage:FindFirstChild("VehDefs"))

print("① 兵种")
check(C.unitClass ~= nil and C.unitGlyph ~= nil, "WtIcons 装上了")
if not C.unitClass then T.summary() return end
local want = { ztz99a = "mt", leo2a6 = "mt", bmp2 = "lt", hmmwv = "lt", m551 = "lt", su100 = "td", gepard1a1 = "spaa", m109a7 = "arty",
  j35 = "fighter", f16 = "fighter", a10c = "attacker", h6k = "bomber", ah64e = "heli", mi24 = "heli" }
local wrong = {}
for id, c in pairs(want) do
  local got = C.unitClass(id)
  if got ~= c then table.insert(wrong, id .. "=" .. tostring(got) .. "（该 " .. c .. "）") end
end
check(#wrong == 0, "型号 → 兵种都对" .. ((#wrong > 0) and ("：" .. table.concat(wrong, "、")) or ""))
check(C.unitClass("cn_h6k") == "bomber" and C.unitClass("us_a10c") == "attacker", "科技树键也认得（cn_h6k 轰炸机、us_a10c 攻击机）")

print("② 画出来")
local holder = R.Instance.new("Frame")
holder.Parent = me.PlayerGui
local g = C.unitGlyph(holder, "spaa", 20, R.Color3.new(1, 0, 0))
local n0 = #g:GetChildren()
check(n0 == #C.unitShapes.spaa and g:GetAttribute("Cls") == "spaa", "防空车图标：" .. n0 .. " 块")
C.unitGlyphColor(g, R.Color3.new(0, 1, 0))
check(g:GetChildren()[1].BackgroundColor3 == R.Color3.new(0, 1, 0), "换颜色")
C.unitGlyphSet(g, "heli", 20, R.Color3.new(1, 1, 1))
do
  -- 12-06（用户「飞机小图标太假」）：飞机的兵种图标是原模型的俯视剪影（一张图，AirTop.lua 的 cls/<兵种>16）
  local kids = g:GetChildren()
  local img = #kids == 1 and kids[1]:IsA("ImageLabel") and kids[1]:GetAttribute("AirTop") or nil
  check(img == "cls/heli32" and g:GetAttribute("Cls") == "heli", "同一个框换成直升机重画：一张俯视剪影（20 像素用 32 的那张缩小：" .. tostring(img or (#kids .. " 块")) .. "）")
  local f = C.unitGlyph(holder, "fighter", 14, R.Color3.new(1, 0, 0))
  local k2 = f:GetChildren()
  local im2 = #k2 == 1 and k2[1]:IsA("ImageLabel") and k2[1] or nil
  check(im2 ~= nil and im2:GetAttribute("AirTop") == "cls/fighter16" and im2.ImageColor3 == R.Color3.new(1, 0, 0), "战斗机图标：苏-35 的俯视剪影，染成红色")
  C.unitGlyphColor(f, R.Color3.new(0, 1, 0), 0.3)
  check(im2 ~= nil and im2.ImageColor3 == R.Color3.new(0, 1, 0) and math.abs(im2.ImageTransparency - 0.3) < 1e-6, "换颜色、透明度（图）")
  local b = C.unitGlyph(holder, "bomber", 32, R.Color3.new(1, 1, 1))
  local k3 = b:GetChildren()
  check(#k3 == 1 and k3[1]:GetAttribute("AirTop") == "cls/bomber32", "大一号的（32 像素）用 32 像素那张")
  local a = C.unitGlyph(holder, "attacker", 16, R.Color3.new(1, 1, 1))
  local k4 = a:GetChildren()
  check(#k4 == 1 and k4[1]:GetAttribute("AirTop") == "cls/attacker16", "击杀栏那么大（16 像素）用 16 像素那张")
end

print("③ 小地图：自己人的坦克画成兵种图标")
local hrp = me.Character.HumanoidRootPart.Position
local d = VD.get("ztz99a")
local tank = G.newVehicle("atk", "ztz99a", G.vehBaseAt(d, hrp.X + 60, hrp.Z + 40, V3(0, 0, -1)))
check(tank ~= nil, "旁边放一辆自己人的 99A")
R.run(1)
local seen = false
for _, r in ipairs(C.radarShown or {}) do if r.kind ~= "inf" and r.cls == "mt" and not r.enemy then seen = true end end
check(seen, "小地图上画成中坦图标")

print("④ 击杀栏")
local feed = C.hudParts and C.hudParts.feed
C.onMsg("feed", "ui.killedVeh", "甲", { k = "tree.cn_59" }, "乙", { k = "tree.us_a10c" })
R.run(0.1)
local row, ng = nil, 0
for _, c in ipairs(feed and feed:GetChildren() or {}) do if c.Name == "FeedRow" then row = c end end
if row then for _, c in ipairs(row:GetChildren()) do if c.Name == "FeedGlyph" then ng = ng + 1 end end end
check(row ~= nil and ng == 2, "击毁车的那一条：两边各一个兵种图标（" .. ng .. "）")

print("⑤ 头顶标记")
R.run(1)
local tag = nil
for _, d2 in ipairs(me.PlayerGui:GetDescendants()) do
  if d2.Name == "MateVeh" and d2.Enabled and d2.Adornee and d2.Adornee:IsDescendantOf(tank.model) then tag = d2 end
end
if not tag then
  local n = 0
  for _, d2 in ipairs(me.PlayerGui:GetDescendants()) do if d2.Name == "MateVeh" then n = n + 1 end end
  local hp = C.hudParts and C.hudParts.hud
  print(string.format("   （MateVeh %d 个；hud 显示 %s；活着 %s；菜单 %s；雷达里自己人的车 %d）", n, tostring(hp and hp.Visible), tostring(C.S and C.S.alive),
    tostring(C.menuOpen and C.menuOpen()), (function() local k = 0 for _, c in ipairs(C.radarContacts and C.radarContacts() or {}) do if c.kind ~= "inf" and c.team == "atk" then k = k + 1 end end return k end)()))
end
check(tag ~= nil and tag:FindFirstChild("TagGlyph") ~= nil, "自己人的车头顶一个兵种图标")

T.summary()
