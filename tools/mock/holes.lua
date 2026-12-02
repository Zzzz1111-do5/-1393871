-- 弹孔贴在模型上（用户 11-29「坦克实体建模和模型位置不一致导致被击中弹孔浮在空气上」）：python3 tools/mock/run.py tools/mock/holes.lua
--   服务器按命中盒（方块）算的命中点发 wtHole；客户端（View.lua G.viewHole）顺着弹道往车里打射线，贴到这辆车自己的模型零件上：
--   ① 命中点在车身外面两格（命中盒比模型大的地方）：孔挪到模型表面上（离最近的模型零件表面不到 0.2 格），不浮在空中
--   ② 打在车顶上方的空处（方块角上擦过去、模型没打到）：不贴
--   ③ 贴上的孔跟着车走（车挪了，孔还在模型上）
local T = dofile(MOCK_DIR .. "/common.lua")
local R, V3, CF = T.R, T.V3, T.CF
local check = T.check

local G = T.boot()
G.fortsHold = true
G.aiVehOff = true
T.runUntil(function() return G.worldReady end, 900)
local me = T.join("P1", 8433, true)
local C = T.C
local VD = R.require(R.services.ReplicatedStorage:FindFirstChild("VehDefs"))
local d = VD.get("t72b3")
local x, z = 300, 300
local ve = G.newVehicle("def", "t72b3", G.vehBaseAt(d, x, z, V3(0, 0, -1)))
R.run(1.5)
local v = C.viewById and C.viewById(ve.id)
check(v ~= nil and v.M ~= nil and v.hullF ~= nil, "客户端画出了这辆车")
if not (v and v.M and v.hullF) then T.summary() return end

local function holes()
  local out = {}
  for _, it in ipairs(v.M.parts) do if it[1].Name == "Hole" then out[#out + 1] = it[1] end end
  return out
end
-- 打一发：车体坐标系里的命中点 lp、来向 ld
local function hit(lp, ld, ln)
  local a3 = function(q) return { q.X, q.Y, q.Z } end
  R.as("client", function() C.viewHole({ k = "wtHole", id = ve.id, lp = a3(lp), ln = a3(ln or -ld), ld = a3(ld), r = "pen" }) end)
  R.run(0.1)
end

print("① 命中点在车身外面：贴回模型表面")
-- 车体左侧：从模型的包围盒外面 2 格、往右打
local frame = v.hullF
local ext = 0
for _, it in ipairs(v.M.parts) do
  if it[2] == "hull" and it[1].Name ~= "Hole" then
    local lp = frame:PointToObjectSpace(it[1].Position)
    ext = math.max(ext, math.abs(lp.X) + it[1].Size.X / 2)
  end
end
local n0 = #holes()
hit(V3(-(ext + 2), 1.5, 0), V3(1, 0, 0))
local hs = holes()
check(#hs == n0 + 2, "贴上了（一个孔两块：熏黑的一圈 + 孔）：" .. (#hs - n0))
local h = hs[#hs]
if h then
  local lp = frame:PointToObjectSpace(h.Position)
  -- 往外打一条射线回来，看孔离模型表面多远
  local params = R.RaycastParams.new()
  params.FilterType = T.Enum.RaycastFilterType.Include
  local list = {}
  for _, it in ipairs(v.M.parts) do if it[1].Name ~= "Hole" then list[#list + 1] = it[1] end end
  params.FilterDescendantsInstances = list
  for _, q in ipairs(list) do q.CanQuery = true end   -- 画车的零件平时关着 CanQuery（射线打不到）：量的时候开一下
  local res = R.workspace:Raycast(h.Position - frame.RightVector * 4, frame.RightVector * 8, params)
  for _, q in ipairs(list) do q.CanQuery = false end
  local gap = res and (res.Position - h.Position).Magnitude or 99
  print(string.format("  孔在车体坐标 x %.2f（命中盒那一点在 %.2f），离模型表面 %.2f 格", lp.X, -(ext + 2), gap))
  check(gap < 0.3, "孔贴在模型表面上，不浮在空中")
end

print("② 打在车顶上方的空处：不贴")
local n1 = #holes()
local sk0 = C.holesSkipped or 0
hit(V3(0, 40, 0), V3(1, 0, 0))
check(#holes() == n1 and (C.holesSkipped or 0) == sk0 + 1, "没打到模型就不贴")

print("③ 孔跟着车走")
local hp0 = h and frame:PointToObjectSpace(h.Position)
G.moveEnt(ve, ve.root.CFrame * CF(0, 0, -30))
R.run(1.5)
local hp1 = h and v.hullF:PointToObjectSpace(h.Position)
check(hp0 and hp1 and (hp1 - hp0).Magnitude < 0.2, "车开走了，孔还在模型上的同一个地方")
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | ", 1, math.min(#R.errors, 3)))
T.summary()
