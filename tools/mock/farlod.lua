-- 远景替身（用户 11-26「streaming 太出戏了……很多游戏用了这种优化技术但还是很丝滑能看到远方的场景」）：python3 tools/mock/run.py tools/mock/farlod.lua
--   ① 开服摆完地图：服务器把整栋流进流出的楼、大块地面记成替身清单（ReplicatedStorage.FarLod），楼打标签 FarLod
--   ② 客户端照清单摆替身；真楼在本机（模拟器整个世界都在）时替身都藏着
--   ③ 一栋楼流出去（InstanceRemoved）：它的替身出来，摆的地方、大小跟真楼对得上；不挡人、不挡射线、不投影子；流回来（InstanceAdded）替身又藏起
--   ④ 楼被炸没了：替身跟着去掉，以后流进流出都不再出来
local T = dofile(MOCK_DIR .. "/common.lua")
local R, V3 = T.R, T.V3
local check = T.check

R.workspace.StreamingEnabled = true
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady and G.farLodInfo ~= nil end, 900)
print("① 服务器的清单")
local info = G.farLodInfo or {}
local RS = R.services.ReplicatedStorage
local H = RS:FindFirstChild("FarLod")
-- 阿哈加尔第三版（12-01 夜，纯沙丘）：图上没有楼了——清单里没有楼；客户端照样载、不报错。有楼的图照旧往下查
--   12-06（界外的大岩体）：没导入石头模型时服务器摆的是看得见的圆球，界外那圈放大的方山圆球最长边过了 160 格，记成「大块零件」的替身——
--   清单里只能是这些石头（Rock_…），真的都在本机时替身全藏着
if (info.models or 0) == 0 then
  local CS0 = R.services.CollectionService
  local tg = CS0:GetTagged("FarLod")
  local nonRock = 0
  for _, inst in ipairs(tg) do if not tostring(inst.Name):match("^Rock_") then nonRock = nonRock + 1 end end
  local cnt = H and H:GetAttribute("Count") or 0
  check(H ~= nil and cnt == #tg and nonRock == 0, string.format("这张图没有楼：清单里只有圆球代替的大石头（%s 条，不是石头的 %d 条）", tostring(cnt), nonRock))
  local me0 = T.join("P1", 8801, true)
  local C0 = T.C
  T.runUntil(function() return C0.farLodStats and C0.farLodStats().loaded end, 30)
  local st0 = C0.farLodStats and C0.farLodStats() or {}
  check(st0.loaded == true and (st0.total or 0) == cnt and (st0.shown or 0) == 0, string.format("客户端照样载完：替身 %s 个、露出来的 %s 个", tostring(st0.total), tostring(st0.shown)))
  local errs0 = R.errors or {}
  check(#errs0 == 0, "没有报错（" .. #errs0 .. "）" .. (errs0[1] and ("：" .. tostring(errs0[1]):sub(1, 300)) or ""))
  if T.fails > 0 then TEST_CODE = 1 end
  print(T.fails == 0 and "全部通过" or ("不对 " .. T.fails .. " 条"))
  return
end
check(H ~= nil and (info.models or 0) > 20, string.format("记了 %s 栋楼、%s 块大地面（%s 字，%s 段）", tostring(info.models), tostring(info.parts), tostring(info.bytes), tostring(info.chunks)))
local CS = R.services.CollectionService
local tagged = CS:GetTagged("FarLod")
check(#tagged == H:GetAttribute("Count"), "打了标签的数目 = 清单条数（" .. #tagged .. "）")

local me = T.join("P1", 8801, true)
local C = T.C
T.runUntil(function() return C.farLodStats and C.farLodStats().loaded end, 30)
print("② 客户端摆替身")
local st = C.farLodStats()
check(st.loaded and st.total == #tagged, string.format("替身 %d 个（清单 %d 条）", st.total, #tagged))
check(st.shown == 0, "真楼都在本机：替身都藏着（露出来的 " .. st.shown .. "）")

print("③ 一栋楼流出去 / 流回来")
-- 挑一栋带好几块零件的楼
local m = nil
for _, x in ipairs(tagged) do
  if x.ClassName == "Model" and #x:GetChildren() >= 3 then m = x break end
end
check(m ~= nil, "找到一栋楼（" .. tostring(m and m.Name) .. "）")
local id = m:GetAttribute("FarId")
R.as("client", function() CS:GetInstanceRemovedSignal("FarLod"):Fire(m) end)
R.run(0.1)
st = C.farLodStats()
local px = C.farLodProxy(id)
check(st.shown == 1 and px ~= nil and px.Parent ~= nil, "流出去：替身出来了（露出来的 " .. st.shown .. "）")
if px and px.Parent then
  -- 外框（所有零件八个角的轴对齐包围盒；模拟器没有 Model:GetBoundingBox）
  local function box(o)
    local lo, hi = V3(1e9, 1e9, 1e9), V3(-1e9, -1e9, -1e9)
    for _, p in ipairs(o:GetDescendants()) do
      if p:IsA("BasePart") and p.Transparency < 0.95 and p.Name ~= "Collision" then
        for _, sx in ipairs({ -0.5, 0.5 }) do for _, sy in ipairs({ -0.5, 0.5 }) do for _, sz in ipairs({ -0.5, 0.5 }) do
          local c = p.CFrame * V3(p.Size.X * sx, p.Size.Y * sy, p.Size.Z * sz)
          lo = V3(math.min(lo.X, c.X), math.min(lo.Y, c.Y), math.min(lo.Z, c.Z))
          hi = V3(math.max(hi.X, c.X), math.max(hi.Y, c.Y), math.max(hi.Z, c.Z))
        end end end
      end
    end
    return (lo + hi) / 2, hi - lo
  end
  local c0, s0 = box(m)
  local c1, s1 = box(px)
  local cf0, cf1 = { Position = c0 }, { Position = c1 }
  local dc = (cf0.Position - cf1.Position).Magnitude
  check(dc < math.max(6, s0.Magnitude * 0.25), string.format("替身摆在真楼的地方（中心差 %.1f 格，楼 %.0f×%.0f×%.0f）", dc, s0.X, s0.Y, s0.Z))
  local vol0, vol1 = s0.X * s0.Y * s0.Z, s1.X * s1.Y * s1.Z
  check(vol1 > vol0 * 0.35 and vol1 < vol0 * 1.6, string.format("替身的外框大小跟真楼差不多（%.0f / %.0f）", vol1, vol0))
  local okQ, nPart = true, 0
  for _, p in ipairs(px:GetDescendants()) do
    if p:IsA("BasePart") then
      nPart = nPart + 1
      if p.CanCollide or p.CanQuery or p.CanTouch or p.CastShadow or not p.Anchored then okQ = false end
    end
  end
  check(okQ and nPart > 0, "替身 " .. nPart .. " 块：不挡人、不挡射线、不投影子、不会掉")
end
R.as("client", function() CS:GetInstanceAddedSignal("FarLod"):Fire(m) end)
R.run(0.1)
-- 12-01（用户「我需要平滑的streaming 而不是移动到一块突然蹦出来一个东西」）：真楼是淡进来的（Client/Stream.lua），替身等它淡入完再收
check(C.streamFadeT > 0.5 and C.farLodStats().shown == 1 and px ~= nil and px.Parent ~= nil, "流回来：真楼还在淡入，替身先留着（不露空）")
R.run(C.streamFadeT + 0.3)
check(C.farLodStats().shown == 0 and (px == nil or px.Parent == nil), "真楼淡入完了：替身收起来")
-- 淡入的半道上又流出去：替身一直在，不会被那次迟到的「收」误收
R.as("client", function() CS:GetInstanceRemovedSignal("FarLod"):Fire(m) end)
R.run(0.1)
R.as("client", function() CS:GetInstanceAddedSignal("FarLod"):Fire(m) end)
R.run(0.3)
R.as("client", function() CS:GetInstanceRemovedSignal("FarLod"):Fire(m) end)
R.run(C.streamFadeT + 0.5)
check(C.farLodStats().shown == 1 and px ~= nil and px.Parent ~= nil, "淡入半道上又流出去：替身还在")
R.as("client", function() CS:GetInstanceAddedSignal("FarLod"):Fire(m) end)
R.run(C.streamFadeT + 0.3)
check(C.farLodStats().shown == 0, "再流回来、淡入完：替身收起来")
-- 导入的写实楼：替身照原网格摆
local meshOk, meshN = nil, 0
for _, x in ipairs(tagged) do
  if x:GetAttribute("Imported") == true then
    local p2 = C.farLodProxy(x:GetAttribute("FarId"))
    for _, q in ipairs(p2 and p2:GetDescendants() or {}) do if q.ClassName == "MeshPart" then meshN = meshN + 1 end end
    meshOk = meshN > 0
    break
  end
end
if meshOk ~= nil then check(meshOk, "导入的写实楼：替身是原网格（" .. meshN .. " 块）") end

print("④ 楼被炸没了")
local g0 = C.farLodStats().gone
R.as("server", function() m:Destroy() end)
R.run(0.3)
st = C.farLodStats()
check(st.gone == g0 + 1, "服务器记了这一栋没了（" .. st.gone .. "）")
R.as("client", function() CS:GetInstanceRemovedSignal("FarLod"):Fire(m) end)
R.run(0.1)
check(C.farLodStats().shown == 0, "炸没了的楼：流出去也不再摆替身")
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "))
T.summary()
