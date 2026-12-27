-- python3 tools/mock/run.py tools/mock/dunedetail.lua
-- 在格线反复移动、跳转后立即折返。用已知倾斜平面验证每一颗碎石是否贴地。
local T = dofile(MOCK_DIR .. "/common.lua")
local R, ws, check, CF = T.R, T.R.workspace, T.check, T.CF
local RS = R.services.ReplicatedStorage
dofile(MOCK_DIR .. "/load.lua")(R, SRC_DIR)
local client = R.services.StarterPlayer.StarterPlayerScripts.Client
local function make(parent, name, kind)
  local o = R.Instance.new(kind or "Folder")
  o.Name, o.Parent = name, parent
  return o
end
local dune = make(make(make(RS, "Imported"), "Terrain"), "dune")
local meta = R.require(RS.ImportedDune)
for _, tag in ipairs({"H", "L", "X"}) do
  for i = 0, meta.PN - 1 do
    for j = 0, meta.PN - 1 do
      make(dune, "P_dune__" .. tag .. "_" .. i .. "_" .. j, "MeshPart")
    end
  end
end
local calls = 0
local function plane(x, z) return 15 + 0.22*x - 0.18*z end
local map = { NAME = "hoggar", HT = { DUNE = {}, DUNE1 = 0 }, height = function(x, z) calls = calls + 1; return plane(x, z) end }
local C = { Map = map, onMap = function() end, perfK = 1 }
ws:SetAttribute("DuneTilesCfg", "2,4,7")
local cam, ps = ws.CurrentCamera, meta.PS
cam.CFrame = CF(ps - 1, 70, 10)
R.as("client", function() R.require(client.DuneTiles).init(C) end)
R.run(0.6)
local d = C.duneTiles
if not check(d and d.on and d.queue == 0 and d.n == 225, "三档网格铺好") then T.summary(); return end
local before = d.center
for i = 1, 8 do
  cam.CFrame = CF(ps + (-1)^i * 8, 70, 10)
  R.step(0.24)
end
check(before == d.center and d.queue == 0, "在格线两侧来回晃动 8 格，不会反复换整圈")
cam.CFrame = CF(ps + 100, 70, 10)
R.step(0.24)
check(d.center[1] == 1 and d.center[2] == 0, "越过缓冲区后切换中心")
cam.CFrame = CF(ps * 5.2, 70, 10)
R.step(0.24)
check(d.queue > 0, "快速跨格时仍分帧加载")
cam.CFrame = CF(2, 70, 10)
R.run(0.75)
local errors = 0
for _, c in pairs(d.cells) do
  local dist = math.max(math.abs(c.i), math.abs(c.k))
  local want = dist <= 2 and "HI" or (dist <= 4 and "LO" or "XL")
  if c.next or c.set ~= want or not c.part or dist > 7 then errors = errors + 1 end
end
check(d.n == 225 and d.queue == 0 and errors == 0, "折返后没有残留的换档请求，三圈完整")
local tile = next(d.cells)
local original = d.cells[tile].part.Color
C.sandToneS = 0.4
R.run(0.4)
check(d.cells[tile].part.Color == original, "交战区滑条不改变外围沙色")
calls = 0
R.as("client", function() R.require(client.Pebbles).init(C) end)
R.run(1)
local stats = C.pebbleStats()
local seen, bad, shadows, flat = 0, 0, 0, 0
for _, p in ipairs(ws.Pebbles:GetChildren()) do
  local pos = p.CFrame.Position
  if pos.Y >= -1000 then
    seen = seen + 1
    if math.abs(pos.Y + p.Size.Y * 0.12 - plane(pos.X, pos.Z)) > 0.001 then bad = bad + 1 end
    if p.Size.Y < 0.5 * math.min(p.Size.X, p.Size.Z) then flat = flat + 1 end   -- 12-19 真机截图：平贴着地的薄片
    if p.CastShadow then shadows = shadows + 1 end
  end
end
check(stats.queue == 0 and seen > 50 and bad == 0 and seen == stats.shown, "斜坡上全部 " .. seen .. " 颗碎石在各自位置贴地")
check(shadows > 0 and shadows < seen * 0.4, "只有少数较大的碎石启用投影")
check(flat < seen * 0.12, "石头不是薄片（扁的 " .. flat .. " / " .. seen .. "）")
check(calls <= stats.shown * 1.1 + stats.blocks * 5 + 20, string.format("空的纯沙格子跳过高度采样（取了 %d 次高度；石子 %d、查坡度 %d 块）", calls, stats.shown, stats.blocks))
check(#R.errors == 0, "没有运行错误")
T.summary()
