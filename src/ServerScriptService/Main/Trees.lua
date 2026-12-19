--!optimize 2
-- 全面大战场——撞得倒、打得倒的树（服务器）：用户 11-26「要有可以撞倒的树，也可以被打倒」（钢城 MapCity.lua 的 Map.TREES）
--   树本身只在客户端画（Scenery.lua 按距离摆），这里只记哪一棵倒了、往哪边倒，广播给所有人：
--   · 车撞：玩家自己开的车客户端先倒（撞上那一下就倒，不等网络），再发 treeHit（服务器看车是不是真在旁边）；电脑开的车（AIVeh.lua）这里直接算
--   · 炸：爆炸（G.onExplode）半径里的树往外倒（半径按杀伤半径，最多 30 格）
--   · 炮弹、火箭弹、导弹飞过树干（Ents.lua 每步问 G.treeSeg）：一下打断，往弹飞的方向倒
--   · 机枪、步枪（Weapons.lua 的 G.treeRay）：打在树干上掉血，多打几下打断（大树要十来发重机枪）
--   · 新一局全部立回去；后进来的人看 workspace 属性 TreesDown（"编号:方位角度数[:没了的方式],…"，一秒最多写一次）
--   12-12 用户「仙人掌交互逻辑很奇怪」：原来仙人掌不管怎么碰（车轻轻蹭一下也算）都当场炸成一把满天飞的绿块、整棵没了。现在按怎么碰分三种（fx 的 g）：
--   · 车撞：大仙人掌（cactus1 柱状、cactus2 一丛柱子）从根上折断、往车走的方向倒下去，躺在地上（g 空，同树）；矮的一丛（cactus3）直接压扁（g = 2）
--   · 躺着的仙人掌倒地以后被车开上去：碾碎（g = 2，Scenery 画「噗嚓」：贴地挤出来的碎块、一摊压扁的肉）
--   · 炮弹穿过、近处爆炸：炸开（g = 1）；机枪打光血：炸开小一号的（g = 3）；爆炸外圈的只推倒（往外倒）
local Trees = {}

function Trees.init(G)
  local Map = G.Map
  local down = {}   -- [编号] = 方位角（弧度）
  local gone = {}   -- [编号] = 没了的方式（只有仙人掌）：1 炸开、2 压扁 / 碾碎、3 机枪打爆（小一号）
  local downAt = {} -- [编号] = 倒下的时刻（躺着的仙人掌倒地以后才碾得碎）
  local hp = {}     -- [编号] = 剩下的血（子弹打的）
  local dirty, syncAt = false, 0
  local buf = {}
  local now = os.clock
  local FALL_T = 1.3      -- 倒下去要多久（同 Scenery.lua）：倒完了车开上去才碾碎
  local G_BURST, G_CRUSH, G_SMALL = 1, 2, 3

  local function treeList() return Map.TREES end
  local function isCactus(t) return type(t.k) == "string" and string.sub(t.k, 1, 6) == "cactus" end
  local function lowClump(t) return t.k == "cactus3" end   -- 矮胖的一丛：比车身还矮，撞上就压扁
  function G.treeIsDown(id) return down[id] ~= nil end
  function G.treeGone(id) return gone[id] end   -- 测试用
  -- 倒一棵：dx, dz 往哪边倒（不用是单位向量）；mode：nil 按 why 和种类定，"fall" 推倒，"burst" 炸开，"crush" 压扁 / 碾碎，"small" 小一号的炸开
  function G.treeFell(t, dx, dz, why, mode)
    if not t or gone[t.id] then return false end
    if not mode then
      if not isCactus(t) then mode = "fall"
      elseif why == "veh" then mode = lowClump(t) and "crush" or "fall"
      elseif why == "gun" then mode = "small"
      elseif why == "shell" or why == "boom" then mode = "burst"
      else mode = "fall" end
    end
    if not isCactus(t) and mode ~= "fall" then mode = "fall" end   -- 枯树、枯灌木只会倒
    local g = (mode == "burst" and G_BURST) or (mode == "crush" and G_CRUSH) or (mode == "small" and G_SMALL) or nil
    if down[t.id] and not g then return false end   -- 已经躺着了：再推一下没反应
    local m = math.sqrt(dx * dx + dz * dz)
    if m < 1e-4 or m ~= m then dx, dz, m = 0, 1, 1 end
    local yaw = down[t.id] or math.atan2(dx / m, dz / m)   -- 躺着的被碾碎 / 炸掉：方位照旧（客户端按躺着的样子撒碎块）
    if not down[t.id] then downAt[t.id] = now() end
    down[t.id] = yaw
    if g then gone[t.id] = g end
    dirty = true
    G.fx({ k = "tree", id = t.id, d = math.floor(yaw * 1000 + 0.5) / 1000, g = g })
    G.treesFelled = (G.treesFelled or 0) + 1
    local _ = why
    return true
  end

  -- 躺着的仙人掌（倒完了、还没没）有没有一段压在这块矩形里：沿躺着的方向取三个点（离根 1/4、1/2、3/4 树高）
  local function lyingUnder(t, px, pz, fx, fz, hl, hw)
    local yaw = down[t.id]
    if yaw == nil or gone[t.id] or not isCactus(t) then return false end
    if now() - (downAt[t.id] or 0) < FALL_T then return false end
    local sx, sz = math.sin(yaw), math.cos(yaw)
    local rr = t.r * 0.6
    for _, u in ipairs({ 0.25, 0.5, 0.75 }) do
      local qx, qz = t.x + sx * t.h * u - px, t.z + sz * t.h * u - pz
      local a = qx * fx + qz * fz
      local b = qx * fz - qz * fx
      if math.abs(a) < hl + rr and math.abs(b) < hw + rr then return true end
    end
    return false
  end
  G.treeLyingUnder = lyingUnder   -- 测试用

  -- 车的占地（按车头方向的矩形，四边各放宽树干半径）碰到的树都倒：电脑车每步调（玩家的车客户端算）
  function G.treeTouch(pos, d, look)
    if not treeList() or not d then return end
    local fx, fz = look.X, look.Z
    local m = math.sqrt(fx * fx + fz * fz)
    if m < 1e-3 then return end
    fx, fz = fx / m, fz / m
    local hl, hw = (d.L or 20) * 0.5, (d.W or 10) * 0.5
    -- 躺着的仙人掌根离车最远一个树高（大的 40 格左右）：多查一圈
    for _, t in ipairs(Map.treesNear(pos.X, pos.Z, hl + 6 + 42, buf)) do
      if not down[t.id] then
        local rx, rz = t.x - pos.X, t.z - pos.Z
        local a = rx * fx + rz * fz
        local b = rx * fz - rz * fx
        if math.abs(a) < hl + t.r and math.abs(b) < hw + t.r then G.treeFell(t, fx, fz, "veh") end
      elseif lyingUnder(t, pos.X, pos.Z, fx, fz, hl, hw) then
        G.treeFell(t, fx, fz, "veh", "crush")
      end
    end
  end

  -- 玩家的车撞倒的（客户端发来）：车在、离树不远才认；crush = 开上了躺着的仙人掌（倒完了才认，网络快慢差一点放宽到 0.6 秒）
  G.ACT.treeHit = function(P, id, dx, dz, crush)
    if type(id) ~= "number" or type(dx) ~= "number" or type(dz) ~= "number" or dx ~= dx or dz ~= dz then return end
    local T = treeList()
    local t = T and T[id]
    if not t or gone[id] then return end
    local e = P.vehicle
    if not e or not e.alive or not e.root or not e.root.Parent then return end
    local p = e.root.CFrame.Position
    if crush == true then
      if down[id] == nil or not isCactus(t) or now() - (downAt[id] or 0) < 0.6 then return end
      if (p.X - t.x) ^ 2 + (p.Z - t.z) ^ 2 > (70 + t.h) ^ 2 then return end
      G.treeFell(t, dx, dz, "veh", "crush")
      return
    end
    if down[id] then return end
    if (p.X - t.x) ^ 2 + (p.Z - t.z) ^ 2 > 70 * 70 then return end
    G.treeFell(t, dx, dz, "veh")
  end

  -- 线段 a → b 打在哪棵树的树干上（树干：竖的圆柱，半径 r，从地面到树高的六成）；返回树、打中的点、沿线段的比例
  local function segHit(a, b)
    local T = treeList()
    if not T then return nil end
    local d = b - a
    local L = math.sqrt(d.X * d.X + d.Z * d.Z)
    local best, bt, bp = nil, math.huge, nil
    local n = math.max(1, math.ceil(L / 64))
    for q = 0, n do   -- 沿线段每 64 格取一圈查
      local u = q / n
      local cx, cz = a.X + d.X * u, a.Z + d.Z * u
      for _, t in ipairs(Map.treesNear(cx, cz, 48, buf)) do
        if not down[t.id] then
          -- 二维：线段离树干中心最近的那一点
          local ex, ez = t.x - a.X, t.z - a.Z
          local L2 = d.X * d.X + d.Z * d.Z
          local s = (L2 > 1e-6) and math.clamp((ex * d.X + ez * d.Z) / L2, 0, 1) or 0
          local px, pz = a.X + d.X * s, a.Z + d.Z * s
          if (px - t.x) ^ 2 + (pz - t.z) ^ 2 < t.r * t.r then
            local y = a.Y + d.Y * s
            if y > t.y - 1 and y < t.y + t.h * 0.6 and s < bt then best, bt, bp = t, s, Vector3.new(px, y, pz) end
          end
        end
      end
    end
    return best, bp, bt
  end
  G.treeSegHit = segHit   -- 测试用

  -- 炮弹、火箭弹、导弹每一步（Ents.lua）：飞过树干就打断
  function G.treeSeg(s, a, b)
    if not treeList() then return end
    local t = segHit(a, b)
    if t then
      local v = b - a
      G.treeFell(t, v.X, v.Z, "shell")
    end
  end

  -- 机枪、步枪（Weapons.lua）：打在树干上掉血（伤害 × 0.35），血光了倒
  function G.treeRay(a, b, w)
    if not treeList() or not w then return end
    local t = segHit(a, b)
    if not t then return end
    local h0 = hp[t.id] or (60 + 80 * t.s)
    h0 -= (w.dmg or 30) * 0.35
    hp[t.id] = h0
    if h0 <= 0 then
      local v = b - a
      G.treeFell(t, v.X, v.Z, "gun")
    end
  end

  -- 爆炸：半径里的树往外倒（离地太高的空炸不算）
  local explode0 = G.onExplode
  G.onExplode = function(pos, w, src)
    if explode0 then explode0(pos, w, src) end
    if not treeList() or not w then return end
    G.try("炸树", function()
      local r = math.min(30, (w.splash or 8) * 0.9 + 3)
      if r < 4 then return end
      local gy = Map.ground(pos.X, pos.Z)
      if pos.Y - gy > 40 then return end
      -- 仙人掌：离炸点近（半径的一半以内）的炸开，外圈的只往外推倒；躺着的在内圈也炸掉。枯树照旧往外倒
      for _, t in ipairs(Map.treesNear(pos.X, pos.Z, r, buf)) do
        if not gone[t.id] then
          local dx, dz = t.x - pos.X, t.z - pos.Z
          local dd = math.sqrt(dx * dx + dz * dz)
          if dd < 1 then dx, dz = math.random() - 0.5, math.random() - 0.5 end
          local inner = dd < r * 0.5 + t.r
          if isCactus(t) then
            if inner then G.treeFell(t, dx, dz, "boom", "burst")
            elseif not down[t.id] then G.treeFell(t, dx, dz, "boom", "fall") end
          elseif not down[t.id] then
            G.treeFell(t, dx, dz, "boom")
          end
        end
      end
    end)
  end

  -- 新一局：全部立回去
  G.on("roundStart", function()
    if next(down) == nil and next(hp) == nil then return end
    table.clear(down)
    table.clear(gone)
    table.clear(downAt)
    table.clear(hp)
    dirty = true
    G.fx({ k = "treeReset" })
  end)

  -- 后进来的人看的属性（一秒最多写一次）
  G.onFrame(function()
    if not dirty then return end
    local t = now()
    if t < syncAt then return end
    syncAt = t + 1
    dirty = false
    local parts = {}
    for id, yaw in pairs(down) do
      local g = gone[id]
      table.insert(parts, id .. ":" .. math.floor(math.deg(yaw) + 0.5) .. (g and (":" .. g) or ""))
    end
    pcall(function() workspace:SetAttribute("TreesDown", table.concat(parts, ",")) end)
  end)
  G.treesDown = function() return down end   -- 测试用
end

return Trees
