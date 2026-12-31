-- 子弹打在房子、石头、木头、玻璃上扬尘（模拟器）：python3 tools/mock/run.py tools/mock/walldust.lua
--   用户 11-28 夜「子弹打在物体上没有那种尘土飞扬的效果」：原来打在墙上只有两颗小灰团、半秒到一秒就散（木头一颗）。
--   镜头前摆四面墙（水泥灰、砖红、白灰墙、木头）和一块玻璃，别人的机枪各打一发：
--   ① 墙面粉尘（Imp_wall）四颗以上、留一秒以上；外面一层薄雾（Imp_wallHaze）留两秒半以上；碎屑（Imp_wallChips）
--   ② 颜色按打中的零件：水泥 c、砖 b、白墙 p、木头 o（木头另有木刺）；玻璃另有亮晶晶的碎片
--   ③ 粉尘顺着墙面往外喷（喷的方向朝着打过来的那边）
--   ④ 远处（400 格）打在墙上也有一团大一点的粉尘
--   没有报错
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3, CF = T.R, T.V3, T.CF
local check = T.check

local G = T.boot()
G.fortsHold = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
local me = T.join("P1", 7311, true)
T.runUntil(function() return G.round ~= nil and G.P[me] ~= nil end, 30)
local C = T.C
T.leaveMenu()
R.run(1)
local HitSurf = R.require(R.services.ReplicatedStorage:FindFirstChild("HitSurf"))
local cam = R.services.Workspace.CurrentCamera
local e0 = #R.errors

local tp = G.Map.POINTS and G.Map.POINTS[1] or { x = 0, z = 0 }
local base = V3(tp.x + 40, math.max(G.Map.ground(tp.x + 40, tp.z), 0) + 300, tp.z)   -- 半空里摆墙（不碰地形）
local function wall(name, pos, color, mat, size)
  local p = R.Instance.new("Part")
  p.Name = name
  p.Anchored = true
  p.Size = size or V3(2, 16, 16)
  p.CFrame = CF(pos)
  p.Color = color
  p.Material = mat
  p.Parent = R.services.Workspace
  return p
end
local walls = {
  { "水泥墙", R.Color3.fromRGB(150, 148, 144), R.Enum.Material.Concrete, "c" },
  { "砖墙", R.Color3.fromRGB(140, 70, 52), R.Enum.Material.Brick, "b" },
  { "白灰墙", R.Color3.fromRGB(226, 222, 214), R.Enum.Material.SmoothPlastic, "p" },
  { "木墙", R.Color3.fromRGB(120, 86, 52), R.Enum.Material.WoodPlanks, "o" },
  { "玻璃", R.Color3.fromRGB(200, 220, 230), R.Enum.Material.Glass, "g" },
}
local function shoot(target, from)
  local b = target.Position - V3(1, 0, 0)   -- 墙朝 −X 的那一面
  local h = HitSurf.of(target, target.Material)
  C.vfx.logOn = true
  C.vfx.log = {}
  R.as("client", function() C.gunFx("lmg", from, b, false, h, nil, nil, true) end)
  R.run(((b - from).Magnitude / 900) + 0.15, 1 / 60)
  local log = C.vfx.log
  C.vfx.log = {}
  C.vfx.logOn = false
  return log, h
end
local function pick(log, name)
  local n, e = 0, nil
  for _, x in ipairs(log) do if x.name == name then n = n + x.n e = x end end
  return n, e
end

print("① ② ③ 近处（60 格）打在各种墙上")
for i, wdef in ipairs(walls) do
  local pos = base + V3(0, 0, (i - 3) * 24)
  local p = wall(wdef[1], pos, wdef[2], wdef[3])
  local from = pos + V3(-60, 2, 0)
  cam.CFrame = R.CFrame.lookAt(from + V3(-4, 2, 0), pos)
  local log, h = shoot(p, from)
  local nW, eW = pick(log, "Imp_wall")
  local nH, eH = pick(log, "Imp_wallHaze")
  local nC = pick(log, "Imp_wallChips")
  local tint = eW and eW.var and eW.var:sub(1, 1) or "?"
  print(string.format("   %s（%s）：粉尘 %d 颗（留 %.1f～%.1f 秒，色 %s）、薄雾 %d（留 %.1f～%.1f 秒）、碎屑 %d", wdef[1], tostring(h), nW, eW and eW.life[1] or 0, eW and eW.life[2] or 0,
    tint, nH, eH and eH.life[1] or 0, eH and eH.life[2] or 0, nC))
  check(nW >= 4 and eW.life[1] >= 1 and nH >= 1 and eH.life[1] >= 2.5 and nC >= 4, wdef[1] .. "：粉尘、薄雾、碎屑都有，留得住")
  if wdef[4] ~= "g" then
    check(tint == wdef[4], wdef[1] .. "：颜色按墙（" .. tint .. "，该是 " .. wdef[4] .. "）")
  else
    check(pick(log, "Imp_glass") >= 4, "玻璃：亮晶晶的碎片")
  end
  if wdef[4] == "o" then check(pick(log, "Imp_splinter") >= 3, "木墙：木刺") end
  check(eW ~= nil and eW.up.X < -0.3, string.format("%s：粉尘朝打过来的那边喷（喷的方向 X %.2f）", wdef[1], eW and eW.up.X or 0))
  p:Destroy()
end

print("④ 远处（400 格）打在墙上")
do
  local pos = base + V3(0, 0, 80)
  local p = wall("远处的墙", pos, R.Color3.fromRGB(150, 148, 144), R.Enum.Material.Concrete)
  local from = pos + V3(-60, 2, 0)
  cam.CFrame = R.CFrame.lookAt(pos + V3(-400, 10, 0), pos)
  local log = shoot(p, from)
  local nW, eW = pick(log, "Imp_wall")
  check(nW >= 1 and eW.var:sub(2, 2) == "L", "远处也有一团大一点的粉尘（" .. nW .. " 颗）")
  p:Destroy()
end

R.run(1)
check(#R.errors == e0, "没有报错：" .. table.concat(R.errors, " | ", e0 + 1):sub(1, 600))
T.summary()
