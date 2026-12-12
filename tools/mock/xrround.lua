-- X 光回放里飞进去的那一发（模拟器）：python3 tools/mock/run.py tools/mock/xrround.lua
--   用户 12-03「现在导弹炮弹打中的x光里 我也要该型号武器的建模打进去的动画」：
--   ① 认得出每一发：科技树每门坦克炮前三种弹、车载反坦克导弹、机载导弹 / 炸弹 / 火箭都拼得出模型（XrRound.spec），弹长合理
--   ② 服务器真打一发（G.wtShellHit）：发给开炮的人的命中消息里带着这一发的弹种键、炮的型号（xr.am / xr.wid / xr.wk）
--   ③ 慢放（打穿）：尾翼脱壳长杆（DM43）一节节零件从来向飞到命中点（弹头离命中点越来越近），原来那根发光棍藏着；打上之后模型收起来
--   ④ 导弹（地狱火）打穿：拼的是 WeaponModels 的地狱火，飞进来、打上收起来
--   ⑤ 跳弹（静止的回放）：飞进来，打上以后顺着弹开的方向飞走，再收起来
local T = dofile(MOCK_DIR .. "/common.lua")
local R, V3, CF = T.R, T.V3, T.CF
local check = T.check

local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
if G.botsClear then G.botsClear() end
local me = T.join("P1", 8812, true)
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 30)
R.run(1)
local RS = R.services.ReplicatedStorage
local VD = R.require(RS:FindFirstChild("VehDefs"))
local B = R.require(RS:FindFirstChild("Ballistics"))
local AD = R.require(RS:FindFirstChild("AirDefs"))
local XR = R.require(R.services.StarterPlayer:FindFirstChild("StarterPlayerScripts"):FindFirstChild("Client"):FindFirstChild("XrRound"))

print("① 每一发都拼得出来")
local bad, n = {}, 0
for gid, list in pairs(B.GUN) do
  for i = 1, math.min(3, #list) do
    local am = list[i]
    local s = XR.spec({ am = am, wid = gid, wk = "shell" })
    n = n + 1
    if not s or #s.spec < 2 or not (s.L > 0.15 and s.L < 9) then table.insert(bad, gid .. ":" .. am .. "（" .. tostring(s and s.L) .. "）") end
  end
end
check(#bad == 0, string.format("坦克炮的弹 %d 种都拼得出来、弹长 0.15～9 格%s", n, #bad > 0 and ("：" .. table.concat(bad, "，")) or ""))
local s1 = XR.spec({ am = "dm43", wid = "gun120l44a5", wk = "shell" })
check(s1 and math.abs(s1.L - 120 / 1000 * 2.8 * 6) < 0.01, "DM43：120 毫米长杆，长 6 倍口径（" .. tostring(s1 and s1.L) .. " 格）")
local s2 = XR.spec({ am = "m392", wid = "gun105m60", wk = "shell" })
local s3 = XR.spec({ am = "of26", wid = "gun125r", wk = "shell" })
check(s2 and s3 and s2.L < s1.L and s3.L > s2.L, string.format("APDS 弹芯短（%.2f）、榴弹全口径长卵形头（%.2f）", s2 and s2.L or -1, s3 and s3.L or -1))
for _, wid in ipairs({ "kornet", "konkurs", "tow2", "milan", "hj73", "ataka", "malyutka" }) do
  local s = XR.spec({ wid = wid, wk = "missile" })
  check(s ~= nil and s.wm == true, wid .. "：借机载型号 " .. tostring(XR.ATGM_LIKE[wid]) .. " 的模型")
end
check((XR.spec({ am = "refleks", wid = "gun125r", wk = "missile" }) or {}).wm == true, "炮射导弹「反射」：也是导弹模型")
for _, wid in ipairs({ "agm114", "hj10", "kh29", "gbu12", "mk82", "hydra" }) do
  if AD.W[wid] then
    local s = XR.spec({ wid = wid, wk = AD.W[wid].kind == "bomb" and "bomb" or "missile" })
    check(s ~= nil and #s.spec > 0, wid .. "：拼得出来（" .. tostring(s and #s.spec) .. " 块）")
  end
end

print("② 服务器真打一发：命中消息带弹种、炮的型号")
local P = G.P[me]
local lastHit = nil
G.R.Drive.OnClientEvent:Connect(function(m) if type(m) == "table" and m.op == "wtHit" then lastHit = m end end)
local def = VD.get("t72b3")
local Map = G.Map
local e = G.newVehicle("atk", "t72b3", G.vehBaseAt(def, Map.CAMP.x + 60, Map.CAMP.z + 60, V3(0, 0, -1)))
R.run(0.05)
local base = e.root.CFrame * CF(0, -def.H / 2, 0)
local pos = base:PointToWorldSpace(V3(def.W / 2, (def.hullH or def.H * 0.55) * 0.8, 0))
local dir = base:VectorToWorldSpace(V3(-1, 0, 0))
local gun = VD.W.gun120l44a5
local w = setmetatable({ ammo = "dm43", base = gun, kind = "shell" }, { __index = gun })
local s = { w = w, vel = dir * 1500, p0 = pos - dir * 1000, kind = "shell", src = { P = P, name = "P1" } }
G.wtShellHit(e, s, { Position = pos, Normal = base:VectorToWorldSpace(V3(1, 0, 0)), Instance = e.root })
R.run(0.05)
local xr = lastHit and lastHit.xr
check(xr ~= nil and xr.am == "dm43" and xr.wid == "gun120l44a5" and xr.wk == "shell",
  string.format("xr.am %s、xr.wid %s、xr.wk %s", tostring(xr and xr.am), tostring(xr and xr.wid), tostring(xr and xr.wk)))
if e.alive then G.removeEnt(e) end
R.run(8)   -- 等这一发的回放放完

local function find(name)
  for _, d in ipairs(me.PlayerGui:GetDescendants()) do if d.Name == name then return d end end
end
local win = find("WtXray")
local wm = win and win:FindFirstChild("View") and win.View:FindFirstChildOfClass("WorldModel")
local function round()   -- 看得见的弹模型零件：个数、离命中点最近的一块
  local k, near, far = 0, math.huge, 0
  for _, p in ipairs(wm and wm:GetChildren() or {}) do
    if p:IsA("BasePart") and p:GetAttribute("XrRound") and p.Transparency < 0.99 then
      k = k + 1
      near = math.min(near, (p.Position - V3(0, 4.2, -5.5)).Magnitude)
      far = math.max(far, (p.Position - V3(0, 4.2, -5.5)).Magnitude)
    end
  end
  return k, near, far
end
local function rodLit(len)   -- 原来那根发光的棍（K.len 长）看不看得见
  for _, p in ipairs(wm and wm:GetChildren() or {}) do
    if p:IsA("BasePart") and p.Material == R.Enum.Material.Neon and p.Transparency < 0.95 and math.abs(p.Size.Z - len) < 0.05 and p.Size.X < 0.2 then return true end
  end
  return false
end
local function hit(r, xr2)
  local m = { op = "wtHit", id = 0, veh = "t90m", r = r, kill = false, parts = { { k = "gnr", kind = "crew", s = 1 } }, pen = 600, arm = 500, dist = 900,
    xr = xr2 }
  G.R.Drive:FireClient(me, m)
end

print("③ 长杆打穿：DM43 的模型飞进来")
hit("pen", { p = { 0, 4.2, -5.5 }, d = { 0.1, -0.05, 1 }, ty = 0, seed = 77, half = 14, n = 10, core = 3, sub = "fs", am = "dm43", wid = "gun120l44a5", wk = "shell" })
R.run(0.12)
local k1, n1 = round()
R.run(0.2)
local k2, n2 = round()
check(k1 >= 8 and k2 >= 8, string.format("飞的时候看得见弹模型（%d / %d 块：杆、风帽、六片尾翼、曳光）", k1, k2))
check(n2 < n1 - 2, string.format("弹头往命中点走（离命中点 %.1f → %.1f 格）", n1, n2))
check(not rodLit(2.6), "原来那根发光棍藏着（换成模型了）")
R.run(0.4)
local k3 = round()
check(k3 == 0, "打上以后模型收起来（还剩 " .. k3 .. " 块）——之后是弹芯红热往里钻")
R.run(7)

print("④ 地狱火打穿：WeaponModels 的地狱火飞进来")
hit("pen", { p = { 0, 4.2, -5.5 }, d = { 0.1, -0.05, 1 }, ty = 0, seed = 78, half = 16, n = 12, core = 4, jet = true, wid = "agm114", wk = "missile" })
R.run(0.3)
local k4 = round()
check(k4 >= 3, "飞的时候看得见地狱火（" .. k4 .. " 块）")
R.run(0.7)
check(round() == 0, "打上以后收起来")
R.run(7)

print("⑤ 跳弹：飞进来、弹开、收起来")
hit("ric", { p = { 0, 4.2, -5.5 }, d = { 0.6, -0.1, 0.8 }, ty = 0, seed = 79, half = 14, n = 0, core = 0, sub = "fs", am = "dm43", wid = "gun120l44a5", wk = "shell",
  nv = { 0, 0, -1 } })
R.run(0.25)
local k5, n5 = round()
check(k5 >= 8, "跳弹也有模型飞进来（" .. k5 .. " 块，离命中点 " .. string.format("%.1f", n5) .. " 格）")
R.run(0.55)
local k6, _, f6 = round()
R.run(0.3)
local k7, _, f7 = round()
check(k6 > 0 and k7 > 0 and f7 > f6, string.format("打上以后弹开飞走（离命中点 %.1f → %.1f 格）", f6, f7))
R.run(1.2)
check(round() == 0, "飞开以后收起来")

T.summary()
