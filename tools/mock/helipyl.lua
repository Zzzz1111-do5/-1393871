-- 直升机的挂点（用户 11-29「直升机挂载位置有问题」）：python3 tools/mock/run.py tools/mock/helipyl.lua
--   假装 Studio 里导入了原模型（T.fakeImportAir），每架直升机每个挂点挂上第一样弹，用 AirModels.build 拼出来，检查：
--   ① 成对的挂点（一左一右）弹左右对称（AH-1S 的原模型机身中线在 x = +0.5：对着它对称）
--   ② 弹挂在 ImportedAir 的 pyl 那个位置下面（原来 AH-1S 一边挂在滑橇上、外侧挂在半空，米-24 右翼尖低了 1.9 格，米-28 内侧挂到短翼后面 7 格）
--   ③ AH-1S 补了右边那根短翼；通用直升机拼的挂架贴着原模型的机身侧面、前后挪到原模型上；UH-60 / 直-20 不另拼（原模型自带 ESSS）
--   ④ 服务器从画着弹的地方打出去（Air.lua 的 stationWorld 照 pyl）
local T = dofile(MOCK_DIR .. "/common.lua")
local R, V3, CF = T.R, T.V3, T.CF
local check = T.check

local G = T.boot()
G.fortsHold = true
G.aiVehOff = true
local RS = R.services.ReplicatedStorage
local IA = R.require(RS:FindFirstChild("ImportedAir"))
local AD = R.require(RS:FindFirstChild("AirDefs"))
local IDS = { "ah1s", "ah1w", "ah64e", "ka52", "mi24", "mi28", "tiger", "uh60", "z20", "uh1n", "mi8", "z8",
  "ah1z", "oh58d", "rah66", "mh60l", "ah64a", "ah64d" }   -- 12-01 美国直升机
local CX = { ah1s = 0.5 }   -- 原模型机身中线（挂点对着它对称）
local UTIL = { uh60 = { own = true }, z20 = { own = true }, mh60l = { own = true }, uh1n = { side = 3.35, dz = -5.69 }, mi8 = { side = 3.39, dz = -8.6 }, z8 = { side = 4.6, dz = -4.85 } }
local keyOf = {}
for _, id in ipairs(IDS) do
  local d = AD.get(id)
  local k = IA.alias[id] or (d and d.like and IA.alias[d.like])
  if k then
    keyOf[id] = (k:gsub("~$", ""))
    T.fakeImportAir(keyOf[id])
  end
end
T.runUntil(function() return G.worldReady end, 900)
local me = T.join("P1", 8702, true)
local AM = R.require(R.services.StarterPlayer:FindFirstChild("StarterPlayerScripts"):FindFirstChild("Client"):FindFirstChild("AirModels"))
local V = function(x, y, z) return V3(x, y, z) end

for _, id in ipairs(IDS) do
  local d = AD.get(id)
  local key = keyOf[id]
  local info = key and IA.m[key]
  local adjs = info and info.pyl and (info.pyl[id] or (d.like and info.pyl[d.like])) or {}
  print("== " .. id .. "（原模型 " .. tostring(key) .. "，" .. #(d.st or {}) .. " 个挂点）")
  local load = {}
  for i, s in ipairs(d.st or {}) do load[i] = s.opts[1] end
  local M = AM.build(d, "atk", load)
  check(M and M.imported == key, id .. "：用的是原模型")
  if M and M.imported == key then
    local O = V(0, -d.gearH, 0)
    -- 每个挂点：弹的零件中心的平均（模型坐标）
    local avg = {}
    for i, list in pairs(M.stores) do
      if #list > 0 then
        local sum = V(0, 0, 0)
        for _, it in ipairs(list) do sum = sum + it.cf0.Position end
        avg[i] = sum / #list
      end
    end
    local cx = CX[id] or 0
    -- ① 对称：x 相反的一对
    local pairsN, bad = 0, nil
    for i, s in ipairs(d.st or {}) do
      for j, s2 in ipairs(d.st or {}) do
        if j > i and s.pos.X > 0 and math.abs(s.pos.X + s2.pos.X) < 1e-3 and math.abs(s.pos.Z - s2.pos.Z) < 1e-3 and avg[i] and avg[j] then
          pairsN = pairsN + 1
          local a, b = avg[i], avg[j]
          if math.abs((a.X - cx) + (b.X - cx)) > 0.05 or math.abs(a.Y - b.Y) > 0.05 or math.abs(a.Z - b.Z) > 0.05 then
            bad = string.format("%d (%.2f, %.2f, %.2f) / %d (%.2f, %.2f, %.2f)", i, a.X, a.Y, a.Z, j, b.X, b.Y, b.Z)
          end
        end
      end
    end
    if #(d.st or {}) == 1 then   -- 只有一个挂点（OH-58D：右挂架挂弹，左挂架固定挂 M296 机枪吊舱）：没有成对的
      check(bad == nil, id .. "：只有一个挂点（不成对）")
    else
      check(pairsN > 0 and bad == nil, string.format("%s：%d 对挂点左右对称%s", id, pairsN, bad and ("——不对称：" .. bad) or ""))
    end
    -- ② 挂在 pyl 的位置下面
    local far = nil
    for i, a in pairs(avg) do
      local adj = adjs[i]
      if adj then
        local top = adj[1] + O.Y
        if math.abs(a.X - adj[3]) > 1.2 or math.abs(a.Z - adj[2]) > 3.0 or a.Y > top or a.Y < top - 3.5 then
          far = string.format("%d 号弹 (%.2f, %.2f, %.2f)，挂点 (%.2f, %.2f, %.2f)", i, a.X, a.Y, a.Z, adj[3], top, adj[2])
        end
      end
    end
    check(next(adjs) ~= nil and far == nil, id .. "：弹都挂在量好的挂点下面" .. (far and ("——" .. far) or ""))
    -- ③ 补件、拼的挂架
    if id == "ah1s" then
      local wing = false
      for _, it in ipairs(M.items) do
        local sz = it.p.Size
        if math.abs(sz.X - 2.75) < 0.01 and math.abs(sz.Z - 0.5) < 0.01 and it.cf0.Position.X > 2 then wing = true end
      end
      check(wing, "ah1s：补了右边那根短翼（原模型缺）")
    end
    local U = UTIL[id]
    if U then
      if U.own then
        check(#M.pylons == 0, string.format("%s：不另拼挂架（原模型自带 ESSS）：%d 个", id, #M.pylons))
      else
        local ok3 = #M.pylons > 0
        for k, p in ipairs(M.pylons) do
          local it = (type(p) == "table" and p.p) and p or nil   -- box() 返回的是条目（.p 零件、.cf0 模型坐标）
          if not it then for _, x in ipairs(M.items) do if x.p == p then it = x end end end
          local c = it and it.cf0.Position
          local inner = c and (math.abs(c.X) - it.p.Size.X / 2)
          local s = d.st[(k - 1) % #d.st + 1]
          if not c or math.abs(inner - (U.side - 0.1)) > 0.15 or math.abs(c.Z - (s.pos.Z + U.dz)) > 0.05 then
            ok3 = false
            print(string.format("    挂架 %d：内沿 %s，前后 %s", k, tostring(inner), c and tostring(c.Z) or "?"))
          end
        end
        check(ok3, string.format("%s：拼的挂架贴着原模型的机身侧面（|x| %.2f）、前后挪了 %.2f 格：%d 个", id, U.side, U.dz, #M.pylons))
      end
    end
    if M.model then M.model:Destroy() end
  end
  -- ④ 服务器的发射点
  local e = G.spawnAircraft("atk", id, CF(0, 3000, 0), load, nil)
  if e then
    local worst = 0
    for i, s in ipairs(d.st or {}) do
      local adj = adjs[i]
      if adj and not s.bay then
        local p = e.root.CFrame:PointToObjectSpace(G.airStationWorld(e, s).Position)
        local want = V(adj[3], adj[1] - d.gearH - 0.4, adj[2])
        worst = math.max(worst, (p - want).Magnitude)
      end
    end
    check(worst < 0.05, string.format("%s：服务器从画着弹的地方打出去（差 %.2f 格）", id, worst))
    G.removeEnt(e)
  else
    check(false, id .. "：放不出来")
  end
end
T.summary()
