-- 同一个原模型的几型车各自微调（VariantLooks，用户 11-29「很多载具用了同一建模 根据公开资料 对其进行微调建模微调 功能调整」）：
--   python3 tools/mock/run.py tools/mock/varlooks.lua
--   ① M1 / IPM1（105 毫米）炮管比 M1A1 细、略长，炮口跟着挪；北约绿色调
--   ② M1A2、SEP：没有 CROWS（原模型的武器站不画），车长舱口一挺手动 M2；机枪一栏并列机枪 + 车顶重机枪；SEPv2 照旧是 CROWS
--   ③ 豹 2A0 / 2A4 / 2A5：L/44 炮管比 2A6 的 L/55 短五分之一，炮口跟着挪
--   ④ T-72 乌拉尔 / A / B：炮右边的红外探照灯（B3 没有）；T-80B 也有
--   ⑤ 69 式：炮盾上的激光测距机；74 式改：侧裙板；BMP-2M：炮塔两侧的「短号」发射筒
--   ⑥ 功能对公开资料：T-72B 加速同 T-72A、M2A3 公路 61 公里 / 时；M1 一族、T-90 并列机枪 + 车顶重机枪
--   没有报错
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R = T.R
local check = T.check
local G = T.boot()
local e0 = #R.errors
local RS = R.services.ReplicatedStorage
local VD = R.require(RS:FindFirstChild("VehDefs"))
for _, k in ipairs({ "m1a1i", "m1a2dc", "leo2a6", "t72b3", "t80u", "bmp2", "type74", "type59", "m2a3" }) do T.fakeImport(k) end
-- 原模型的块带 SurfaceAppearance（看色调乘上去没有）
for _, f in ipairs(RS.Imported.Veh:GetChildren()) do
  for _, b in ipairs(f:GetChildren()) do
    local sa = R.Instance.new("SurfaceAppearance")
    sa.ColorMap = "rbxassetid://1"
    sa.Parent = b
  end
end
local VM
R.as("client", function() VM = R.require(R.services.StarterPlayer:FindFirstChild("StarterPlayerScripts"):FindFirstChild("Client"):FindFirstChild("VehModels")) end)
local function build(id)
  local M
  R.as("client", function() M = VM.build(VD.get(id), "def", nil, nil) end)
  return M
end
local function partNamed(M, nm)
  for _, it in ipairs(M.parts) do if it[1].Name == nm then return it[1], it end end
  return nil
end
local function count(M, grp, pred)
  local n = 0
  for _, it in ipairs(M.parts) do if it[2] == grp and (not pred or pred(it[1])) then n = n + 1 end end
  return n
end
local function isPart(p) return not p:IsA("MeshPart") end   -- 零件拼的（不是原模型的块）

print("① M1 / IPM1：105 毫米")
local Ma1, Mm1 = build("m1a1base"), build("m1")
local g1 = partNamed(Ma1, "V_m1a1i__Gun_1")
local g0 = partNamed(Mm1, "V_m1a1i__Gun_1")
check(g1 and g0 and math.abs(g0.Size.X / g1.Size.X - 0.86) < 0.01 and math.abs(g0.Size.Z / g1.Size.Z - 1.04) < 0.01,
  string.format("M1 的炮管：粗细 × %.2f、长 × %.2f（比 M1A1）", g0 and g1 and g0.Size.X / g1.Size.X or -1, g0 and g1 and g0.Size.Z / g1.Size.Z or -1))
local dM1, dA1 = VD.get("m1"), VD.get("m1a1base")
check(math.abs(dM1.gun.len / dA1.gun.len - 1.04) < 0.01, string.format("炮口跟着挪：%.2f / %.2f 格", dM1.gun.len, dA1.gun.len))
local sa = g0 and g0:FindFirstChildOfClass("SurfaceAppearance")
check(sa and sa.Color and math.abs(sa.Color.G * 255 - 176) < 2, "M1 乘了北约绿色调")
local saHc = partNamed(build("m1a1hc"), "V_m1a1i__Gun_1")
saHc = saHc and saHc:FindFirstChildOfClass("SurfaceAppearance")
check(saHc and (saHc.Color == nil or saHc.Color.G > 0.99), "M1A1 HC 照原模型的沙色")

print("② M1A2 / SEP：没有 CROWS，手动 M2")
local Mb, M2 = build("m1a2base"), build("m1a2")
local nR = 0
for _, it in ipairs(Mb.parts) do if string.match(it[1].Name, "^V_m1a2dc__Rws") then nR = nR + 1 end end
check(nR == 0 and count(Mb, "rwg", isPart) >= 4 and count(Mb, "rws", isPart) >= 2, string.format("M1A2：原模型的武器站块 %d 块，手动机枪 %d + %d 块", nR, count(Mb, "rwg", isPart), count(Mb, "rws", isPart)))
local nR2 = 0
for _, it in ipairs(M2.parts) do if string.match(it[1].Name, "^V_m1a2dc__Rws") then nR2 = nR2 + 1 end end
check(nR2 >= 5, "M1A2 SEPv2 照旧是 CROWS（" .. nR2 .. " 块）")
local function has(t, x) for _, v in ipairs(t) do if v == x then return true end end return false end
local dB = VD.get("m1a2base")
check(dB.rws and dB.rws.mk == "manual" and has(dB.weapons, "coax") and has(dB.weapons, "hmg"), "M1A2：并列机枪 + 车顶重机枪（" .. table.concat(dB.weapons, " ") .. "）")
check(has(VD.get("m1a2").weapons, "coax") and has(VD.get("m1a2").weapons, "hmg"), "M1A2 SEPv2：并列机枪 + CROWS 的重机枪")

print("③ 豹 2A4：L/44")
local Mf, M4 = build("leo2a6"), build("leo2a4")
local gf, g4 = partNamed(Mf, "V_leo2a6__Gun_1"), partNamed(M4, "V_leo2a6__Gun_1")
check(gf and g4 and math.abs(g4.Size.Z / gf.Size.Z - 0.82) < 0.01, string.format("炮管长 × %.2f", g4 and gf and g4.Size.Z / gf.Size.Z or -1))
check(math.abs(VD.get("leo2a4").gun.len / VD.get("leo2a6").gun.len - 0.82) < 0.01, "炮口跟着挪")

print("④ 红外探照灯")
check(count(build("t72a"), "gun", isPart) - count(build("t72b3"), "gun", isPart) == 3, "T-72A 炮右边一盏红外探照灯，B3 没有")
check(count(build("t72ural"), "gun", isPart) == count(build("t72a"), "gun", isPart), "T-72 乌拉尔也有")
check(count(build("t80b"), "gun", isPart) - count(build("t80u"), "gun", isPart) == 3, "T-80B 也有，T-80U 没有")

print("⑤ 测距机、侧裙、导弹发射筒")
check(count(build("type69"), "gun", isPart) - count(build("type59"), "gun", isPart) == 2, "69 式炮盾上的激光测距机")
check(count(build("type74g"), "hull", isPart) - count(build("type74"), "hull", isPart) == 2, "74 式改的侧裙板")
check(count(build("bmp2m"), "turret", isPart) - count(build("bmp2"), "turret", isPart) == 8, "BMP-2M 炮塔两侧的「短号」发射筒")
local sa0 = partNamed(build("m2a0"), "V_m2a3__Turret_1")
sa0 = sa0 and sa0:FindFirstChildOfClass("SurfaceAppearance")
check(sa0 and sa0.Color and sa0.Color.R < 0.7, "M2（1981）北约绿色调，M2A2 / A3 沙色")

print("⑥ 功能对公开资料")
check(math.abs(VD.get("t72b").accel - 4.2) < 0.05, "T-72B 加速 4.2（840 马力 / 44.5 吨）")
check(math.abs(VD.get("m2a3").speed - 47.4) < 0.05, "M2A3 公路 61 公里 / 时")
for _, id in ipairs({ "m1", "m1a1", "m1a1hc", "t90a", "t90m" }) do
  local d = VD.get(id)
  check(has(d.weapons, "coax") and has(d.weapons, "hmg"), id .. "：并列机枪 + 车顶重机枪（" .. table.concat(d.weapons, " ") .. "）")
end

R.run(0.5)
check(#R.errors == e0, "没有报错：" .. table.concat(R.errors, " | ", e0 + 1):sub(1, 900))
T.summary()
