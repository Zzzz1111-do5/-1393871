-- Type 54 roof gun, including projects containing an older unsplit Type 59.
-- python3 tools/mock/run.py tools/mock/type54.lua
local T = dofile(MOCK_DIR .. "/common.lua")
local R, V, CF = T.R, T.V3, T.CF
T.boot()
local RS = R.services.ReplicatedStorage
local VD = R.require(RS:FindFirstChild("VehDefs"))
local IM = R.require(RS:FindFirstChild("ImportedMeta"))
local VM = R.require(R.services.StarterPlayer.StarterPlayerScripts.Client.VehModels)
local function has(list, value)
  for _, item in ipairs(list) do if item == value then return true end end
  return false
end

for _, id in ipairs({ "type59", "type69" }) do
  local d = VD.get(id)
  T.check(d.rws and d.rws.mk == "manual" and has(d.weapons, "coax") and has(d.weapons, "hmg"),
    id .. " 的车顶机枪和并列机枪分别可选")
  T.check(VD.mgWhich(d, "hmg") == "rws" and VD.mgWhich(d, "coax") == "coax", id .. " 两挺机枪使用各自枪口")
end

T.fakeImport("type59")
local folder = RS.Imported.Veh.type59
for _, name in ipairs(IM.m.type59.rws.required) do folder:FindFirstChild("V_type59__" .. name):Destroy() end
local legacy = R.Instance.new("MeshPart")
legacy.Name, legacy.Size, legacy.Parent = "V_type59__Turret_1", V(7.11, 3.343, 8.113), folder
folder:SetAttribute("N", #folder:GetChildren())
local old = VM.build(VD.get("type59"), "atk")
T.check(old.imported == nil and old.rpiv and old.rgpiv, "旧的整块炮塔使用可转动的简化模型")
old.model:Destroy()
folder:Destroy()

T.fakeImport("type59")
folder = RS.Imported.Veh.type59
legacy = R.Instance.new("MeshPart")
legacy.Name, legacy.Size, legacy.Parent = "V_type59__Turret_1", V(7.11, 3.343, 8.113), folder
for _, id in ipairs({ "type59", "type69" }) do
  local d = VD.get(id)
  local model = VM.build(d, "atk")
  local gun, base, obsolete, procedural = 0, 0, false, 0
  for _, it in ipairs(model.parts) do
    if it[2] == "rwg" then gun = gun + 1 end
    if it[2] == "rws" then base = base + 1 end
    if it[1].Name == legacy.Name then obsolete = true end
    if it[2] == "rwg" and it[1].ClassName == "Part" then procedural = procedural + 1 end
  end
  T.check(model.imported == "type59" and gun == 1 and base == 1 and procedural == 0 and not obsolete,
    id .. " 使用拆出的枪身和枪架，重导后只显示一挺机枪")
  local muzzle = VD.muzzle(d, CF(), 0, 0, "rws", 0, 0)
  T.check((muzzle.Position - V(2.325, 6.535, -2.456)).Magnitude < 0.01 and muzzle.LookVector.Z < -0.99,
    id .. " 发射位置位于重新朝前的模型枪口")
  model.model:Destroy()
end
T.check(#R.errors == 0, "无运行时错误")
T.summary()
