-- python3 tools/mock/run.py tools/mock/afterburner.lua
-- 动态检查。原 abdia.lua 还单独覆盖导入模型、零件版、亮核尺寸、昼夜和推力矢量。
local T = dofile(MOCK_DIR .. "/common.lua")
local R, check = T.R, T.check
T.scripts = dofile(MOCK_DIR .. "/load.lua")(R, SRC_DIR)
local V, CF = R.Vector3.new, R.CFrame.new
local RS = R.services.ReplicatedStorage
local client = R.services.StarterPlayer.StarterPlayerScripts.Client
local AD, FM, AM, AB
R.as("client", function()
  AD, FM = R.require(RS.AirDefs), R.require(RS.FlightModel)
  AM, AB = R.require(client.AirModels), R.require(client.Afterburner)
end)
local lighting = R.game:GetService("Lighting")
local cam = R.workspace.CurrentCamera
local function build(id)
  local m, jets = nil, {}
  R.as("client", function() m = AM.build(AD.get(id), "atk", {}) end)
  m.model.Parent = R.workspace
  for _, it in ipairs(m.items) do if it.plume then jets[#jets + 1] = it end end
  return m, jets
end
local function pose(m, time, thr, pos, pitch, alt, power, world)
  local base = CF(0, alt or 300, 0)
  cam.CFrame = R.CFrame.lookAt(base * (pos or V(50, 4, 30)), base.Position)
  local c = { thr = thr, jetPower = power, rpm = power or thr, gear = 0, spinJ = 0, pit = pitch or 0 }
  R.as("client", function() AM.pose(m, base, c, time, world) end)
end
local function count(it)
  local n = 0
  for _, cell in ipairs(it.dia) do
    if cell.bm[1].Enabled then n = n + 1 end
    assert(cell.bm[1].Enabled == cell.bm[2].Enabled and cell.bm[1].Enabled == cell.bm[3].Enabled)
    assert(not (cell.halo and cell.halo.Enabled) or cell.bm[1].Enabled)
  end
  return n
end
local function cold(it)
  return count(it) == 0 and not it.fill.Enabled and not it.coreB.Enabled and not it.pe.Enabled and not it.tail.Enabled
end
local function level(it)
  local kp = it.dia[1].bm[1].Transparency.Keypoints
  return 1 - kp[#kp].Value
end
lighting.ClockTime = 14
local m, jets = build("j20")
local a, b = jets[1], jets[2]
local total = #m.model:GetDescendants()
check(a and b and a.burner ~= b.burner, "双发各有自己的状态")
pose(m, 0, 100)
pose(m, 0.01, 100.5)
check(cold(a), "军推附近的小抖动不会点火")
pose(m, 0.03, 125)
local first = count(a)
pose(m, 0.085, 125)
local nextN = count(a)
pose(m, 0.45, 125)
check(first == 1 and nextN > first and count(a) > nextN and a.pe.Enabled, "点火前沿依次点亮各节")
local hot = count(a)
local z0 = a.dia[1].p[1].Position.Z
local delta, split = 0, 0
for i = 1, 45 do
  pose(m, 0.45 + i / 60, 125)
  delta = math.max(delta, math.abs(a.dia[1].p[1].Position.Z - z0) / a.diaD)
  split = math.max(split, math.abs(a.diaL - b.diaL))
end
check(delta > 0.003 and delta < 0.05, "稳态有驻波微动，第一颗亮核不会漂走")
check(split > 0.12, "两台发动机有相位差")
pose(m, 1.22, 100)
check(cold(a) and cold(b) and a.burner.heat > 0, "收油后光带和粒子关闭，金属短暂余热")
pose(m, 1.23, 130)
check(a.burner.flash < 0.2, "热态复燃不会重复全亮闪光")
pose(m, 1.25, 130, nil, nil, nil, 0)
check(cold(a) and a.burner.heat == 0, "油门仍在满档但发动机断油时立即熄灭")
pose(m, 2.1, 130)
check(count(a) == hot and a.burner.flash == 0, "跳帧后直接恢复稳态")
pose(m, 2.12, 130, V(340, 0, 25))
check(count(a) > 0 and not a.dia[1].halo.Enabled, "中距离去掉光晕")
pose(m, 2.14, 130, V(480, 0, 25))
local near = level(a)
pose(m, 2.24, 130, V(605, 0, 25))
check(level(a) < near and not a.pe.Enabled, "远处先停粒子，亮核连续淡出")
pose(m, 2.25, 130, V(705, 0, 25))
check(count(a) == 0 and not a.tail.Enabled and a.fill.Enabled, "越过 700 格只保留底光")
pose(m, 2.26, 130, nil, nil, nil, nil, R.workspace)
check(count(a) == 0 and not a.pe.Enabled, "挂载预览不启动近景特效")
pose(m, 2.27, 130)
local sea = a.dia[1].p[1].Position.Z
pose(m, 2.28, 130, nil, nil, 31000)
check(count(a) < hot and a.dia[1].p[1].Position.Z > sea * 1.35, "高空波节拉开，数量减少")
pose(m, 0, 100)
check(cold(a), "回放倒带清理旧帧")
check(total == #m.model:GetDescendants(), "点火、复燃、切换视角没有增加实例")
-- 真实发动机模型，从慢车直接把油门杆推到 130。未跨过转速与点火延迟时不能亮。
local d, f = FM.get("j20"), { N = 0, abf = 0, abT = 0, abLit = false }
local early, lit = false, false
for i = 1, 150 do
  FM.engine(f, d, 1 / 20, 130, false)
  pose(m, i / 20, 130, nil, nil, nil, f.N * 100 + f.abf * 30)
  if not f.abLit and not cold(a) then early = true end
  if f.abLit and count(a) >= 4 then lit = true end
end
check(not early and lit, "飞行模型升转并点火之后才出现马赫环")
m.model:Destroy()

-- 固定时刻采样，同一条阶跃曲线在不同帧率下结果应一致。
local function sample(fps)
  local s = AB.new(1)
  AB.advance(s, 100, 0)
  for i = 1, fps / 5 do AB.advance(s, 125, i / fps) end
  return s.power, s.heat, s.wave
end
local p, h, w = sample(30)
for _, fps in ipairs({60, 120}) do
  local q, g, v = sample(fps)
  check(math.abs(p - q) + math.abs(h - g) + math.abs(w - v) < 1e-6, fps .. " 帧与 30 帧的热度、加力、波形一致")
end
local flat, pair = build("f22")
local nozzle = pair[1]
pose(flat, 1, 125, V(60, 0, 26))
local side = nozzle.fill.Width0
local straight = nozzle.p.CFrame.ZVector
pose(flat, 1.02, 125, V(0, 60, 26))
check(nozzle.fill.Width0 > 2 * side, "扁喷口俯视比侧视宽")
pose(flat, 1.04, 125, V(70, 0, 30), 1)
local axis = (nozzle.dia[1].p[1].WorldPosition - nozzle.p.Position).Unit
check(math.abs(axis:Dot(straight) - math.cos(math.rad(18))) < 0.001 and axis:Dot(nozzle.p.CFrame.ZVector) > 0.9999,
  "零件版 F-22 尾焰跟着喷口绕铰链转动 18 度")
flat.model:Destroy()
local turbofan, none = build("a10c")
check(#none == 0 and #turbofan.burners == 0, "无加力机型不建马赫环")
turbofan.model:Destroy()
check(#R.errors == 0, "脚本无错误 " .. table.concat(R.errors, " | "))
T.summary()
