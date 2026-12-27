-- 资料卡装甲查看器：鼠标指哪显示那一块的厚度；各种炮弹都写穿深（模拟器）：python3 tools/mock/run.py tools/mock/armorhover.lua
--   用户 11-28 夜「然后各种炮弹类型都要显示穿深 载具各个面也要鼠标光标点哪显示那一块的厚度 根据公开资料做」：
--   ① 资料卡打开 96 式：鼠标指着车模正中（从右前方看过去）——提示框写这一块叫什么、装甲多少毫米（对动能弹）、入射角、等效厚度；
--      指着的那块提亮；数和实战判定一样（12-01 起 WtDamage.hitPlate 的真外形：板的名字、真板子的厚度和入射角，同服务器、准星的穿深指示）
--   ② 换「对破甲弹」：同一块的毫米数换成破甲那一列
--   ③ 鼠标移到车模外面：提示框收起、那块的颜色回去
--   ④ 机库配弹窗口：每种弹写 0 / 500 / 1000 / 2000 米的穿深，有表头
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R = T.R
local check = T.check
local V2 = R.Vector2.new

T.wtMode = true
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
local RS = R.services.ReplicatedStorage
local TT = R.require(RS:FindFirstChild("TechTree"))
local VD = R.require(RS:FindFirstChild("VehDefs"))
local WD = R.require(RS:FindFirstChild("WtDamage"))
local me = T.join("P1", 9941, true)
T.runUntil(function() return G.round ~= nil and G.P[me] ~= nil end, 30)
T.leaveMenu()
R.run(1)
local C = T.C

print("① 指着车模：提示这一块多厚")
local it = TT.get("cn_96")
check(it ~= nil, "有 96 式")
R.as("client", function() C.openInfo(it) end)
R.run(0.5)
local ip = C.infoGui
local vp
for _, x in ipairs(ip:GetDescendants()) do if x.Name == "ArmorView" then vp = x end end
check(vp ~= nil and vp:FindFirstChild("ArmorWorld") ~= nil, "车模放在 WorldModel 里（能打射线）")
local ap, as = vp.AbsolutePosition, vp.AbsoluteSize
print(string.format("   查看器 %.0f × %.0f @ (%.0f, %.0f)", as.X, as.Y, ap.X, ap.Y))
R.mouseAt = V2(ap.X + as.X / 2, ap.Y + as.Y * 0.52)
R.run(0.2)
local info, tip
R.as("client", function() info, tip = C.armorHover() end)
local function lab(name) for _, x in ipairs(tip and tip:GetDescendants() or {}) do if x.Name == name and x:IsA("TextLabel") then return x end end end
local t1, t2, t3 = lab("Plate"), lab("Mm"), lab("Eff")
print(string.format("   提示：%s / %s / %s", t1 and t1.Text or "?", t2 and t2.Text or "?", t3 and t3.Text or "?"))
check(tip and tip.Visible and info ~= nil, "提示框出来了")
-- 12-01 真外形：这一块板自己的厚度 = 表里那一类的数 × 弱点 × cos θ^0.82（θ：板的法线和那一类基准方向的夹角，WtDamage.hitPlate）；
--   车长塔 / 镜座按 cupMm；名字是板的名字（首上、炮塔正面……）
local function plateMm(d, info, t)
  if info.label == "cup" or info.label == "sight" then return math.floor(WD.cupMm(d, t) + 0.5) end
  local c = WD.cosA(info.theta)
  return math.floor(WD.armor(d, info.zone, info.face, t) * info.weak * ((t == "ce") and c or c ^ 0.82) + 0.5)
end
if info then
  local d = VD.get(it.play)
  local want = plateMm(d, info, "ke")
  check(info.mm == want and t2.Text:find(tostring(want), 1, true) ~= nil, string.format("毫米数同实战判定（%s：%d）", tostring(info.label), want))
  check(info.eff >= info.mm and t3.Text:find("°", 1, true) ~= nil, string.format("写着入射角 %.0f°、等效 %d 毫米（不小于 %d）", info.ang, info.eff, info.mm))
  check(t1.Text ~= "" and t1.Text ~= info.label, "写着这一块叫什么（" .. t1.Text .. "）")
end
print("② 换「对破甲弹」")
local ce
for _, x in ipairs(ip:GetDescendants()) do if x.Name == "CE" and x:IsA("TextButton") then ce = x end end
if ce then T.press(ce) end
R.run(0.3)
local info2, tip2
R.as("client", function() info2, tip2 = C.armorHover() end)
if info2 then
  local d = VD.get(it.play)
  local want2 = plateMm(d, info2, "ce")
  print(string.format("   对破甲弹：%s %d 毫米（对动能弹 %d）", tostring(info2.label), info2.mm, info and info.mm or -1))
  check(info2.mm == want2, "换成破甲那一列（" .. want2 .. "）")
else
  check(false, "换了以后还有提示")
end
print("③ 移到车模外面")
R.mouseAt = V2(ap.X + 3, ap.Y + 3)
R.run(0.2)
local _, tip3
R.as("client", function() _, tip3 = C.armorHover() end)
check(tip3 and not tip3.Visible, "提示框收起来了")

print("④ 配弹窗口：每种弹写四个距离的穿深")
local pg = me.PlayerGui
R.as("client", function() if C.openAmmo then C.openAmmo("cn_96", 5) end end)
R.run(0.5)
local head, rowsPen = nil, 0
for _, x in ipairs(pg:GetDescendants()) do
  if x.Name == "PenHead" then head = x end
  if x.Name == "Pen4" and x:IsA("TextLabel") and tonumber(x.Text) and x.Parent:FindFirstChild("Pen1") then rowsPen = rowsPen + 1 end
end
check(head ~= nil and T.say(head.Parent):find("500 m", 1, true) ~= nil and T.say(head.Parent):find("2000 m", 1, true) ~= nil, "表头：穿深（0 / 500 / 1000 / 2000 米）")
check(rowsPen >= 2, "每种弹一行四个距离的穿深（" .. rowsPen .. " 行）")
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "):sub(1, 800))
T.summary()
