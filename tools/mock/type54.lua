-- 59 式 / 69-II 式炮塔顶上的 54 式 12.7 毫米高射机枪能自己转（用户 11-29「部分坦克机枪动不了」；Codex 11-30 的 ec15f12 量的框和转轴，
--   12-01 夜按这棵树的办法搬进来：tools/models/vehrws.py type59）：python3 tools/mock/run.py tools/mock/type54.lua
--   ① 型号表：两型都有车顶机枪站，主炮、并列机枪留着，车顶重机枪另一栏；两挺机枪各用各的枪口
--   ② 导入了新的 type59.glb：枪身（RwsGun）在自己俯仰的那组、枪架（Rws）在自己转的那组，都是原模型拆出来的网格（不另拼一挺）；
--      枪口在转过来朝前的模型枪口上（原模型里枪管朝后收着）
--   ③ 地点里还是没拆过的旧 type59（只有整块的 Turret_1）：照旧画原模型（炮塔按拆之前的大小摆、机枪不动），不退回零件拼的车
--      （Codex 原来的做法是旧导入整辆车退回零件拼的；这里同别的拆过机枪的坦克：元数据里留 c0 / s0）
local T = dofile(MOCK_DIR .. "/common.lua")
local R, V, CF = T.R, T.V3, T.CF
local check = T.check
T.boot()
local RS = R.services.ReplicatedStorage
local VD = R.require(RS:FindFirstChild("VehDefs"))
local IM = R.require(RS:FindFirstChild("ImportedMeta"))
local VM = R.require(R.services.StarterPlayer:FindFirstChild("StarterPlayerScripts"):FindFirstChild("Client"):FindFirstChild("VehModels"))
local function has(list, value)
  for _, item in ipairs(list or {}) do if item == value then return true end end
  return false
end
local function build(id)
  local M
  R.as("client", function() M = VM.build(VD.get(id), "atk", nil) end)
  return M
end
local info = IM.m.type59

print("① 型号表")
check(info.rws ~= nil and info.rws.keep == true and info.rws.mk == nil, "元数据：有转轴、并列机枪留着、不另拼一挺（mk 空）")
for _, id in ipairs({ "type59", "type69" }) do
  local d = VD.get(id)
  check(d ~= nil and d.rws ~= nil and has(d.weapons, "coax") and has(d.weapons, "hmg") and d.weapons[1] ~= "hmg" and d.weapons[1] ~= "coax",
    id .. "：主炮打头，并列机枪、车顶重机枪各一栏（" .. table.concat(d and d.weapons or {}, "、") .. "）")
  check(VD.mgWhich(d, "hmg") == "rws" and VD.mgWhich(d, "coax") == "coax", id .. "：两挺机枪各用各的枪口")
end

print("② 导入了新的 type59.glb")
T.fakeImport("type59")
for _, id in ipairs({ "type59", "type69" }) do
  local d = VD.get(id)
  local M = build(id)
  local gun, base, made, turOk = 0, 0, 0, false
  for _, it in ipairs(M and M.parts or {}) do
    if it[2] == "rwg" then
      gun = gun + 1
      if it[1].ClassName == "Part" then made = made + 1 end
    end
    if it[2] == "rws" then
      base = base + 1
      if it[1].ClassName == "Part" then made = made + 1 end
    end
    if it[1].Name == "V_type59__Turret_1" then
      local s, w = it[1].Size, info.parts.Turret_1.s
      turOk = math.abs(s.X - w[1]) < 1e-3 and math.abs(s.Y - w[2]) < 1e-3 and math.abs(s.Z - w[3]) < 1e-3
    end
  end
  check(M ~= nil and M.imported == "type59" and gun == 1 and base == 1 and made == 0,
    string.format("%s：枪身 %d 块、枪架 %d 块，都是原模型拆出来的（另拼的 %d 块）", id, gun, base, made))
  check(turOk, id .. "：炮塔是拆掉机枪以后的大小")
  local muzzle = VD.muzzle(d, CF(), 0, 0, "rws", 0, 0)
  check((muzzle.Position - V(2.325, 6.535, -2.456)).Magnitude < 0.02 and muzzle.LookVector.Z < -0.99,
    string.format("%s：枪口在朝前的模型枪口上（%.3f, %.3f, %.3f）", id, muzzle.Position.X, muzzle.Position.Y, muzzle.Position.Z))
  -- 机枪转 40°、抬 20°：枪口跟着走，离俯仰轴还是那么远
  local m2 = VD.muzzle(d, CF(), 0, 0, "rws", 40, 20)   -- 度：往右为正、抬头为正（VehDefs.rwsCF）
  local piv = V(info.rws.g[1], info.rws.g[2], info.rws.g[3])
  check(math.abs((m2.Position - piv).Magnitude - info.rws.muz) < 0.05 and m2.Position.Y > muzzle.Position.Y + 0.5 and math.abs(m2.Position.X - muzzle.Position.X) > 0.5,
    string.format("%s：机枪自己转、自己抬，枪口跟着（离俯仰轴 %.2f 格）", id, (m2.Position - piv).Magnitude))
  if M and M.model then M.model:Destroy() end
end

print("③ 地点里还是没拆过的旧 type59")
local folder = RS.Imported.Veh.type59
for name, p in pairs(info.parts) do
  local c = folder:FindFirstChild("V_type59__" .. name)
  if p.g == "RwsGun" or p.g == "Rws" then
    if c then c:Destroy() end
  elseif p.s0 and c then
    c.Size = V(p.s0[1], p.s0[2], p.s0[3])
  end
end
folder:SetAttribute("N", #folder:GetChildren())
for _, id in ipairs({ "type59", "type69" }) do
  local M = build(id)
  local gun, turOk = 0, false
  for _, it in ipairs(M and M.parts or {}) do
    if it[2] == "rwg" then gun = gun + 1 end
    if it[1].Name == "V_type59__Turret_1" then
      local s, w = it[1].Size, info.parts.Turret_1.s0
      turOk = math.abs(s.X - w[1]) < 1e-3 and math.abs(s.Y - w[2]) < 1e-3 and math.abs(s.Z - w[3]) < 1e-3
    end
  end
  check(M ~= nil and M.imported == "type59" and turOk and gun == 0,
    string.format("%s：照旧画原模型（整块炮塔按原来的大小）、不另拼机枪（%d 块）", id, gun))
  if M and M.model then M.model:Destroy() end
end
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | ", 1, math.min(#R.errors, 3)))
T.summary()
