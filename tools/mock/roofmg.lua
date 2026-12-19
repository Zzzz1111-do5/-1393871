-- 车顶机枪会转（用户 11-29「部分坦克机枪动不了」）：python3 tools/mock/run.py tools/mock/roofmg.lua
--   豹 2A6 / 2A7V、M60A3、T-80U、10 式、74 式、59 式（69-II 同一个模型）的原模型里，车顶机枪原来烘焙在炮塔那块网格里（转炮塔跟着转，自己不会转）；
--   tools/models/vehrws.py 照 M1A1 / 96 式的办法拆成 RwsGun（俯仰）、Rws（跟着转），元数据写上转轴：
--   ① 型号表：这几型（连同一个原模型的 A4、M60A1、T-80B、74G……）都有车顶机枪站，主炮、并列机枪都留着，车顶重机枪另加一栏
--   ② 导入了新 GLB：拆出来的机枪块在 rwg 组（自己俯仰）、座圈 / 枪架在 rws 组（自己转），炮塔那几块不带机枪
--   ③ Studio 里还没重新导入（没有 RwsGun 块）：改过的炮塔块按拆之前的大小摆（元数据的 s0），不被拉成新大小变形；整块拆走的（old）照旧画
local T = dofile(MOCK_DIR .. "/common.lua")
local R, V3 = T.R, T.V3
local check = T.check
local function has(t, v) for _, x in ipairs(t or {}) do if x == v then return true end end return false end

local KEYS = { "leo2a6", "leo2a7v", "m60a3", "t80u", "type10", "type74", "type59" }   -- type59：59 式 / 69-II 的 54 式高射机枪（12-01 夜，Codex 的 ec15f12 搬进来）
local G = T.boot()
G.fortsHold = true
G.aiVehOff = true
for _, k in ipairs(KEYS) do T.fakeImport(k) end
T.runUntil(function() return G.worldReady end, 900)
local me = T.join("P1", 9431, true)
R.run(1)
local RS = R.services.ReplicatedStorage
local VD = R.require(RS:FindFirstChild("VehDefs"))
local IM = R.require(RS:FindFirstChild("ImportedMeta"))
local VM = R.require(R.services.StarterPlayer:FindFirstChild("StarterPlayerScripts"):FindFirstChild("Client"):FindFirstChild("VehModels"))

print("① 型号表")
local ids = {}
for id, key in pairs(IM.alias) do
  for _, k in ipairs(KEYS) do if key == k and VD.D[id] then table.insert(ids, id) end end
end
table.sort(ids)
local bad = {}
for _, id in ipairs(ids) do
  local d = VD.D[id]
  if not (d.rws and has(d.weapons, "hmg") and has(d.weapons, "coax") and d.weapons[1] ~= "hmg") then table.insert(bad, id) end
end
check(#ids >= 14 and #bad == 0, string.format("%d 型都有会转的车顶机枪 + 并列机枪（%s）%s", #ids, table.concat(ids, "、"), #bad > 0 and ("——不对的：" .. table.concat(bad, "、")) or ""))

local function build(id)
  local M
  R.as("client", function() M = VM.build(VD.D[id], "atk", nil) end)
  return M
end
local function groups(M)
  local n = {}
  for _, it in ipairs(M.parts) do n[it[2]] = (n[it[2]] or 0) + 1 end
  return n
end

print("② 导入了新 GLB：机枪自己转、自己俯仰")
for _, k in ipairs(KEYS) do
  local M = build(k)
  local n = M and groups(M) or {}
  local info = IM.m[k]
  local wantRws = false
  for _, p in pairs(info.parts) do if p.g == "Rws" then wantRws = true end end
  check(M ~= nil and M.imported == k and (n.rwg or 0) > 0 and (not wantRws or (n.rws or 0) > 0),
    string.format("%s：机枪块 %d 块（rwg）、座圈 / 枪架 %d 块（rws）", k, n.rwg or 0, n.rws or 0))
  -- 拆出来的机枪块离元数据的俯仰轴不远（框没框错地方）
  local far = 0
  local rg = V3(info.rws.g[1], info.rws.g[2], info.rws.g[3])
  for name, p in pairs(info.parts) do
    if p.g == "RwsGun" then far = math.max(far, (V3(p.c[1], p.c[2], p.c[3]) - rg).Magnitude - V3(p.s[1], p.s[2], p.s[3]).Magnitude / 2) end
  end
  check(far < 0.6, string.format("%s：机枪块挨着俯仰轴（最远 %.2f 格）", k, far))
  -- 整块拆走了的旧块（元数据标 old）：导入了新块就不画
  local oldDrawn = 0
  for _, it in ipairs(M and M.parts or {}) do
    local nm = it[1].Name:match("__(.+)$")
    if nm and info.parts[nm] and info.parts[nm].old then oldDrawn = oldDrawn + 1 end
  end
  check(oldDrawn == 0, string.format("%s：整块拆走的旧块不画（画了 %d 块）", k, oldDrawn))
  if M and M.model then M.model:Destroy() end
end

print("③ 还没重新导入：炮塔块按拆之前的大小摆")
for _, k in ipairs(KEYS) do
  local f = RS.Imported.Veh:FindFirstChild(k)
  local info = IM.m[k]
  for name, p in pairs(info.parts) do
    if p.g == "RwsGun" or p.g == "Rws" then
      local c = f:FindFirstChild("V_" .. k .. "__" .. name)
      if c then c:Destroy() end
    elseif p.s0 then
      local c = f:FindFirstChild("V_" .. k .. "__" .. name)
      if c then c.Size = V3(p.s0[1], p.s0[2], p.s0[3]) end
    end
  end
  f:SetAttribute("N", #f:GetChildren())
  local M = build(k)
  local ok, nS0, nTur = M ~= nil and M.imported == k, 0, 0
  for name, p in pairs(info.parts) do
    local want = p.s0 or (p.old and p.s)   -- 改过的块按拆之前的大小；整块拆走的旧块（old）照旧画
    if want then
      nS0 = nS0 + 1
      for _, it in ipairs(M and M.parts or {}) do
        if it[1].Name == "V_" .. k .. "__" .. name then
          nTur = nTur + 1
          local s = it[1].Size
          if math.abs(s.X - want[1]) > 1e-3 or math.abs(s.Y - want[2]) > 1e-3 or math.abs(s.Z - want[3]) > 1e-3 then ok = false end
        end
      end
    end
  end
  local n = M and groups(M) or {}
  check(ok and nS0 > 0 and nTur == nS0 and (n.rwg or 0) == 0, string.format("%s：改过 / 拆走的 %d 块炮塔按原大小照画、没有机枪块", k, nS0))
  if M and M.model then M.model:Destroy() end
end
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | ", 1, math.min(#R.errors, 3)))
T.summary()
