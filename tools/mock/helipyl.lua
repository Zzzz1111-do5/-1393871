-- 直升机的挂点（用户 11-29「直升机挂载位置有问题」）：python3 tools/mock/run.py tools/mock/helipyl.lua
--   假装 Studio 里导入了原模型（T.fakeImportAir），每架直升机每个挂点挂上第一样弹，用 AirModels.build 拼出来，检查：
--   ① 成对的挂点（一左一右）弹左右对称（AH-1S 的原模型机身中线在 x = +0.5：对着它对称）
--   ② 弹挂在 ImportedAir 的 pyl 那个位置下面（原来 AH-1S 一边挂在滑橇上、外侧挂在半空，米-24 右翼尖低了 1.9 格，米-28 内侧挂到短翼后面 7 格）
--   ③ AH-1S 补了右边那根短翼；通用直升机拼的挂架贴着原模型的机身侧面、前后挪到原模型上；UH-60 / 直-20 不另拼（原模型自带 ESSS）
--   ④ 按实际剩余数量检查服务器坐标、发射事件，以及整备界面定位
local T = dofile(MOCK_DIR .. "/common.lua")
local R, V3, CF = T.R, T.V3, T.CF
local check = T.check

local G = T.boot()
G.fortsHold = true
G.aiVehOff = true
local RS = R.services.ReplicatedStorage
local IA = R.require(RS:FindFirstChild("ImportedAir"))
local AD = R.require(RS:FindFirstChild("AirDefs"))
local WM = R.require(RS:FindFirstChild("WeaponModels"))
local IDS = { "ah1s", "ah1w", "ah64e", "ah64dj", "ka52", "mi24", "mi28", "tiger", "uh60", "z20", "uh1n", "mi8", "z8" }
local CX = { ah1s = 0.5 }   -- 原模型机身中线（挂点对着它对称）
local UTIL = { uh60 = { own = true }, z20 = { own = true }, uh1n = { side = 3.35 }, mi8 = { side = 3.39 }, z8 = { side = 4.6 } }
local keyOf, imported = {}, {}
for _, id in ipairs(IDS) do
  local d = AD.get(id)
  local k = IA.alias[id] or (d and d.like and IA.alias[d.like])
  if k then
    keyOf[id] = (k:gsub("~$", ""))
    if not imported[keyOf[id]] then
      T.fakeImportAir(keyOf[id])
      imported[keyOf[id]] = true
    end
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
    check(pairsN > 0 and bad == nil, string.format("%s：%d 对挂点左右对称%s", id, pairsN, bad and ("——不对称：" .. bad) or ""))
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
          local anchor = M.stPos[k]
          if not c or math.abs(inner - (U.side - 0.1)) > 0.15 or math.abs(c.Z - anchor.Z) > 0.05
            or math.abs(c.Y - it.p.Size.Y / 2 - anchor.Y) > 0.05 or math.abs(c.X - anchor.X) > it.p.Size.X / 2 then
            ok3 = false
            print(string.format("    挂架 %d：内沿 %s，前后 %s", k, tostring(inner), c and tostring(c.Z) or "?"))
          end
        end
        check(ok3, string.format("%s：挂架从机身延伸到实际挂点，共 %d 个", id, #M.pylons))
      end
    end
  end
  local function visibleCenters(i)
    local w = AD.W[load[i]]
    local inverse = WM.offset(WM.spec(w, false)[1]):Inverse()
    local centers = {}
    for _, it in ipairs(M.stores[i]) do
      if not centers[it.k] then centers[it.k] = (it.cf0 * inverse).Position end
    end
    return centers
  end
  local e = G.spawnAircraft("atk", id, CF(300, 3000, 15) * R.CFrame.Angles(0.2, 0.5, 0.1), load, nil)
  if e then
    local worst = 0
    local slotByWeapon = {}
    for i, station in ipairs(d.st or {}) do
      local centers = visibleCenters(i)
      local old = e.stores[i]
      if not slotByWeapon[load[i]] or e.stores[slotByWeapon[load[i]]] < old then
        slotByWeapon[load[i]] = i
      end
      for slot, center in ipairs(centers) do
        e.stores[i] = slot
        local world = G.airStationWorld(e, station).Position
        worst = math.max(worst, (world - e.root.CFrame:PointToWorldSpace(center)).Magnitude)
        if id == "ka52" and load[i] == "vikhr" then
          check(math.abs(center.Z - M.stPos[i].Z) < 0.05, "卡-52 六联挂架的槽位与短翼对齐")
        end
      end
      e.stores[i] = old
    end
    check(worst < 0.05, string.format("%s：每个可见槽位与服务器坐标一致（差 %.3f 格）", id, worst))

    local P = G.P[me]
    local fired, launch = nil, G.launch
    G.launch = function(shot) fired = shot return shot end
    e.testDrive, e.driver, P.vehicle = true, P, e
    for wid, i in pairs(slotByWeapon) do
      local w = AD.W[wid]
      if w.kind == "aam" or w.kind == "agm" or w.kind == "rkt" then
        local count = e.stores[i]
        local pod = w.kind == "rkt"
        local expected = e.root.CFrame:PointToWorldSpace(visibleCenters(i)[pod and 1 or count])
        if pod then expected = expected + e.root.CFrame.LookVector * w.shape.L * 0.45 end
        e.nextStore, fired = 0, nil
        G.airInput(P, { op = "fire", w = wid })
        check(fired and (fired.pos - expected).Magnitude < 0.05 and e.stores[i] == count - 1,
          id .. "：" .. wid .. " 从所在槽位发射并扣除库存")
      end
    end
    G.launch, e.driver, P.vehicle = launch, nil, nil
    G.removeEnt(e)
  else
    check(false, id .. "：放不出来")
  end
  M.model:Destroy()
end

local C = T.C
R.as("client", function() C.openHangar("ka52") end)
local panel = me.PlayerGui:FindFirstChild("Spot1", true)
if panel then T.press(panel) end
local H = C.hangarState()
check(panel and H and H.sel == 1 and (H.tFocus - (H.M.stPos[1] + V(0, -0.8, 0))).Magnitude < 0.05,
  "整备点击挂点后，镜头对准导入模型的挂点")
check(#R.errors == 0, "无运行时错误")
T.summary()
