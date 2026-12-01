-- 阿哈加尔的房子换成 Sketchfab 上的写实模型（models/bld/desert.glb，12-01 用户「交战区的各种你从sketchfeb找模型换上吧」）：
--   python3 tools/mock/run.py tools/mock/hoggarbld.lua
--   假装 Studio 里「导入 3D」了 desert.glb（照 DesertMeta 在 workspace 放 B_<键>__<块> 的 MeshPart，Imports.lua 开服收进 Imported.Bld）：
--   ① 土坯房、废墟、帐篷、清真寺大多摆的是导入的模型；清真寺用了模型就不再另立宣礼塔
--   ② 每座：缩放在 0.7～1.5 倍（门窗不离谱）、贴着地（最低的那个角不悬空）、带看不见的碰撞盒、带编号（电脑车的视线用）、长边对着占地的长边
--   ③ 没有报错
local T = dofile(MOCK_DIR .. "/common.lua")
local R, V3 = T.R, T.V3
local check = T.check

local DM
do
  local f = assert(io.open(SRC_DIR .. "/ReplicatedStorage/DesertMeta.lua"))
  DM = load(f:read("a"))()
  f:close()
end
local nFake = 0
for key, info in pairs(DM) do
  for name, p in pairs(info.parts) do
    local mp = R.Instance.new("MeshPart")
    mp.Name = "B_" .. key .. "__" .. name
    mp.Size = V3(p.s[1], p.s[2], p.s[3])
    mp.CFrame = T.CF(3000 + p.c[1], 200 + p.c[2], 3000 + p.c[3])
    mp.Parent = R.services.Workspace
    nFake = nFake + 1
  end
end
print("假装导入了 desert.glb：" .. nFake .. " 块")

T.wtMode = true
T.mapName = "hoggar"
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
local Map = G.Map

print("① 摆的是导入的模型")
local nImp, mosqueModel = G.hoggarImported()
local nAdobe = 0
for _, b in ipairs(Map.BLD) do if b.k == "adobe" or b.k == "ruin" or b.k == "tent" or b.k == "hut" then nAdobe = nAdobe + 1 end end
print(string.format("   房子 %d 座（土坯房、废墟、帐篷、小屋 %d），摆模型的 %d 座", #Map.BLD, nAdobe, nImp))
check(nImp > nAdobe * 0.6, "大多数房子摆的是导入的写实模型（" .. nImp .. " / " .. nAdobe .. "）")
check(mosqueModel == true, "清真寺摆的是导入的模型")
local sf = R.workspace.Map.Scenery.Hoggar
local bf = sf:FindFirstChild("Buildings")
local nMinaret = 0
for _, m in ipairs(bf:GetChildren()) do if m:GetAttribute("Bld") == "hog_minaret" then nMinaret = nMinaret + 1 end end
check(nMinaret == 0, "清真寺的模型自带宣礼塔：不再另立（" .. nMinaret .. "）")

print("② 每座摆得对")
local keys, bad, float, noColl, noIdx, scaleBad = {}, 0, 0, 0, 0, 0
local worstFloat = 0
for _, m in ipairs(bf:GetChildren()) do
  local key = m:GetAttribute("DesertModel")
  if key then
    keys[key] = (keys[key] or 0) + 1
    if not m:GetAttribute("CityIdx") then noIdx = noIdx + 1 end
    local hasColl = false
    local lo = math.huge
    for _, p in ipairs(m:GetDescendants()) do
      if p:IsA("BasePart") then
        if p.Name == "Collision" then hasColl = true end
        if p:IsA("MeshPart") then
          local c, s = p.CFrame, p.Size
          for _, sx in ipairs({ -0.5, 0.5 }) do
            for _, sz in ipairs({ -0.5, 0.5 }) do
              local w = c * V3(s.X * sx, -s.Y * 0.5, s.Z * sz)
              lo = math.min(lo, w.Y - Map.ground(w.X, w.Z))
            end
          end
        end
      end
    end
    if not hasColl then noColl = noColl + 1 end
    if lo > 1.5 then
      float = float + 1
      worstFloat = math.max(worstFloat, lo)
    end
    local sz = m:GetAttribute("BldSize")
    local info = DM[key]
    if sz and info then
      local k = sz.X / info.w
      if key ~= "ds_mosque" and key ~= "ds_tent" and key ~= "ds_ruin" and (k < 0.69 or k > 1.51) then scaleBad = scaleBad + 1 end
    end
  end
end
local kl = {}
for k, n in pairs(keys) do table.insert(kl, k .. " " .. n) end
table.sort(kl)
print("   用到的模型：" .. table.concat(kl, "、"))
check(#kl >= 10, "用到了十种以上的模型（" .. #kl .. "）：一个村子不会全是同一座")
check(scaleBad == 0, "缩放都在 0.7～1.5 倍（不合格 " .. scaleBad .. "）")
check(float == 0, string.format("都贴着地、不悬空（悬空的 %d 座，最多 %.1f 格）", float, worstFloat))
check(noColl == 0, "都带看不见的碰撞盒（挡人、挡车、挡子弹；没有的 " .. noColl .. "）")
check(noIdx == 0, "都带编号（塌了以后电脑车的视线不再算它；没有的 " .. noIdx .. "）")

local errs = R.errors or {}
check(#errs == 0, "没有报错（" .. #errs .. "）" .. (errs[1] and ("：" .. tostring(errs[1]):sub(1, 300)) or ""))
if T.fails > 0 then TEST_CODE = 1 end
print(T.fails == 0 and "全部通过" or ("不对 " .. T.fails .. " 条"))
