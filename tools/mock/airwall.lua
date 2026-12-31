-- 天上有没有看不见的墙（模拟器）：python3 tools/mock/run.py tools/mock/airwall.lua
--   用户 12-01「现在飞机召唤点往前开应该是空气墙」。客户端判撞（Fly.lua）是沿速度方向往 workspace.Map 里打一条射线——
--   真的 Roblox 里零件只要 CanQuery 开着（默认开）就打得到，透明、不碰撞的也一样（模拟器的射线原来把「全透明 + 不碰撞」的跳过了，测不出来）。
--   这里把阿哈加尔开起来，列出 workspace.Map 里所有 CanQuery 开着、顶在半空的零件；
--   ① 两边召唤点到战场这一路（左右 ±4000 格、离地 800 格以上到 6000 格）上不能有任何 CanQuery 开着的零件
--   ② 整张图离地 1500 格以上不能有 CanQuery 开着的零件
--   （12-02：CanQuery = false 只在 CanCollide = false 时管用——碰撞开着的零件照样算；交战区四周的墙 Bounds/Bound 飞机的射线跳过，不算）
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3 = T.R, T.V3
local check = T.check

T.mapName = "hoggar"
T.wtMode = true
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
local Map = G.Map
local me = T.join("P1", 9241, true)
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 60)
R.run(3)

local abs = math.abs
local function clamp(v, a, b) return math.max(a, math.min(b, v)) end
local function aabb(p)
  local cf, s = p.CFrame, p.Size
  local r, u, l = cf.RightVector, cf.UpVector, cf.LookVector
  local hx = (abs(r.X) * s.X + abs(u.X) * s.Y + abs(l.X) * s.Z) / 2
  local hy = (abs(r.Y) * s.X + abs(u.Y) * s.Y + abs(l.Y) * s.Z) / 2
  local hz = (abs(r.Z) * s.X + abs(u.Z) * s.Y + abs(l.Z) * s.Z) / 2
  local c = cf.Position
  return c, hx, hy, hz
end
local function path(o)
  local t = {}
  local n = 0
  while o and o ~= R.workspace and n < 5 do
    table.insert(t, 1, o.Name)
    o = o.Parent
    n = n + 1
  end
  return table.concat(t, "/")
end

local AS = Map.AIR_START
local function scan(root, label)
  local high, corridor = {}, {}
  local nAll, nQ = 0, 0
  for _, p in ipairs(root:GetDescendants()) do
    if p:IsA("BasePart") and not p:IsA("Terrain") then
      nAll = nAll + 1
      -- 真 Roblox：CanQuery = false 只在 CanCollide = false 时管用（碰撞开着的照样打得到）；交战区四周看不见的墙（Bounds/Bound）
      --   飞机的撞楼射线跳过去（Fly.lua，12-02 测试员两次被它判撞），这里不算
      local bound = p.Name == "Bound" and p.Parent and p.Parent.Name == "Bounds"
      if (p.CanQuery ~= false or p.CanCollide ~= false) and not bound then
        nQ = nQ + 1
        local c, hx, hy, hz = aabb(p)
        local zn = Map.Zones and Map.Zones.of(c.X, c.Z) or "battle"
        if zn == "battle" then
          local g = Map.height(c.X, c.Z)
          local top, bot = c.Y + hy, c.Y - hy
          if top - g > 1500 then
            local key = path(p.Parent) .. "/" .. p.Name
            local e = high[key] or { n = 0, top = -1e9 }
            e.n = e.n + 1
            if top - g > e.top then e.top, e.p, e.s, e.tr, e.cc = top - g, c, p.Size, p.Transparency, p.CanCollide end
            high[key] = e
          end
          -- 两边召唤点到战场这一路
          for _, B in pairs(Map.BASES or {}) do
            local face = B.face or 1
            local z0, z1 = B.z - face * (AS.back + 3000), B.z
            if z0 > z1 then z0, z1 = z1, z0 end
            if c.X + hx > B.x - 4000 and c.X - hx < B.x + 4000 and c.Z + hz > z0 and c.Z - hz < z1 then
              local gg = Map.height(clamp(c.X, B.x - 4000, B.x + 4000), clamp(c.Z, z0, z1))
              if top > gg + 800 and bot < gg + 6000 then
                local key = path(p.Parent) .. "/" .. p.Name
                local e = corridor[key] or { n = 0 }
                e.n = e.n + 1
                e.p, e.s, e.tr, e.cc, e.top = c, p.Size, p.Transparency, p.CanCollide, top - gg
                corridor[key] = e
              end
            end
          end
        end
      end
    end
  end
  print(string.format("   %s：零件 %d 个，CanQuery 开着的 %d 个", label, nAll, nQ))
  local nh, nc = 0, 0
  for key, e in pairs(high) do
    nh = nh + 1
    print(string.format("   【高】%s × %d：顶离地 %.0f 格，在 (%.0f, %.0f, %.0f)，大小 (%.0f, %.0f, %.0f)，透明 %s，碰撞 %s", key, e.n, e.top, e.p.X, e.p.Y, e.p.Z,
      e.s.X, e.s.Y, e.s.Z, tostring(e.tr), tostring(e.cc)))
  end
  for key, e in pairs(corridor) do
    nc = nc + 1
    print(string.format("   【挡路】%s × %d：顶离地 %.0f 格，在 (%.0f, %.0f, %.0f)，大小 (%.0f, %.0f, %.0f)，透明 %s，碰撞 %s", key, e.n, e.top, e.p.X, e.p.Y, e.p.Z,
      e.s.X, e.s.Y, e.s.Z, tostring(e.tr), tostring(e.cc)))
  end
  return nh, nc
end

local map = R.workspace:FindFirstChild("Map")
check(map ~= nil, "有 workspace.Map")
local nh, nc = scan(map, "workspace.Map")
check(nc == 0, "召唤点到战场这一路的半空没有射线打得到的零件（" .. nc .. " 种）")
check(nh == 0, "整张图离地 1500 格以上没有射线打得到的零件（" .. nh .. " 种）")
-- 参考：整个 workspace（不在 Map 里的不参加飞机的撞楼射线，只列出来看）
for _, ch in ipairs(R.workspace:GetChildren()) do
  if ch ~= map and not ch:IsA("Terrain") and not ch:IsA("Camera") and #ch:GetDescendants() > 0 then
    local a, b = scan(ch, "workspace." .. ch.Name)
  end
end
local errs = R.errors or {}
check(#errs == 0, "没有报错（" .. #errs .. "）" .. (errs[1] and ("：" .. tostring(errs[1]):sub(1, 400)) or ""))
if T.fails > 0 then TEST_CODE = 1 end
print(T.fails == 0 and "全部通过" or ("不对 " .. T.fails .. " 条"))
