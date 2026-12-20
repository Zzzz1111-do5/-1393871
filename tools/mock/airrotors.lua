-- 直接测试 Fly 的 viewKind.air 回调，无需在旧出生点部署步兵。
-- python3 tools/mock/run.py tools/mock/airrotors.lua
local T = dofile(MOCK_DIR .. "/common.lua")
local R, V, CF = T.R, T.V3, T.CF
local G = T.boot()
G.fortsHold, G.Config.Bots.minPerTeam = true, 0
T.join("FleetTest", 8627, true)
local C = T.C
R.as("client", function()
  local view = C.viewKind.air
  local AD = R.require(R.services.ReplicatedStorage.AirDefs)
  local ids = {}
  for id, d in pairs(AD.D) do if d.rotor then ids[#ids+1] = id end end
  table.sort(ids)
  for _, id in ipairs(ids) do
    local d = AD.get(id)
    local em, root = R.Instance.new("Model"), R.Instance.new("Part")
    local cf = CF(0, math.max(C.Map.height(0, 0), 0) + d.gearH + 1.1, 0)
    root.CFrame, root.Parent, em.Parent = cf, em, R.workspace
    em:SetAttribute("Model", id)
    em:SetAttribute("Thr", 100)
    em:SetAttribute("Rpm", 100)
    em:SetAttribute("Col", 0.5)
    em:SetAttribute("Gear", 1)
    local v = { em = em, root = root, kind = "air" }
    assert(view.build(v, em, "atk"))
    v.model.Parent = R.workspace
    local function tick(distance)
      view.step(v, 1 / 30, cf.Position + V(distance, 0, 0))
    end
    local turn = v.spin1
    tick(46)
    T.check(v.wash and v.wash.pe.Enabled and v.washK > 0 and v.spin1 ~= turn, id.." 主桨和近地下洗")
    if d.style == "chinook" then
      T.check(v.washRear and (v.washRear.part.CFrame.Position - v.wash.part.CFrame.Position).Magnitude > 20, id.." 前后两处下洗")
    else T.check(not v.washRear, id.." 不重复下洗") end
    tick(2700)
    T.check(not v.wash.pe.Enabled and not (v.washRear and v.washRear.pe.Enabled), id.." 远景关下洗")
    em:SetAttribute("Fuel", 0)
    tick(40)
    T.check(v.c.rpm > 0 and v.c.rpm < 100, id.." 断油后有惯性")
    v.model:Destroy()
    em:Destroy()
  end
end)
T.summary()
