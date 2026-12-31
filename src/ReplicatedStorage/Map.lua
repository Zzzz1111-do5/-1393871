--!native
--!optimize 2
-- 全面大战场地图（ReplicatedStorage.Map）：纯数学，服务器、客户端算出来一样（地形、小地图、出生点、据点都用它）
--   坐标：X 东西（东为正），Z 南北（北是 −Z）；每张图的数学在自己的模块里（现在只有阿哈加尔 MapHoggar；训练场那一块是 MapRange，按 Zones 分区）
--   用户 11-29：「你把目前游戏里用不到的代码和模型都删了」——岛图（原来这个文件上半截的数学、MapRoads）、沙漠风暴、沙海、钢城都删了，
--   这里只剩：几个通用小函数、射线找地面（rayGround）、换图（Map.use）和训练场分区
local Map = {}
local function clamp(v, a, b) return v < a and a or (v > b and b or v) end
local function smooth(a, b, v) local t = clamp((v - a) / (b - a), 0, 1) return t * t * (3 - 2 * t) end
local function lerp(a, b, t) return a + (b - a) * t end
Map.clamp, Map.smooth, Map.lerp = clamp, smooth, lerp

-- 射线 o → o + v 第一次碰到地面（Map.height 的地形；有海的图还有海面 y = 0）的地方：返回落点、离 o 多远，碰不到返回 nil。
--   用户 11-24 晚要 streaming 优化（大地图流式加载）：开了以后客户端只有身边一片地形，远处的地形没加载，激光测距、瞄准、标点的射线打空——
--   地形本来就是按 Map.height 写的，算出来的落点和真地形一样。只在射线低于最高地形（MAXH）的那一段里一步步走，碰到了再二分 10 次
function Map.rayGround(o, v, step)
  local L = v.Magnitude
  -- 长度是 0、非数（NaN：比什么都是假，原来的 L < 1e-6 拦不住）、无穷大，起点不是正常的数：不查（12-02 凌晨用户截图的红字：
  --   非数的坐标一路传到取地形高度的函数里才报错，见 DuneTile.lua）
  if not (L >= 1e-6 and L < math.huge) then return nil end
  local oo = o.X + o.Y + o.Z
  if oo - oo ~= 0 then return nil end
  local d = v / L
  local inf = Map.info and Map.info[Map.id]
  local sea = not inf or inf.sea ~= false
  local top = (Map.MAXH or 600) + 60
  local t0, t1 = 0, L
  if o.Y > top then
    if d.Y >= -1e-6 then return nil end   -- 在最高地形上面、还朝上或水平：碰不到
    t0 = (top - o.Y) / d.Y
  end
  if d.Y > 1e-6 then t1 = math.min(L, (top - o.Y) / d.Y) end
  if t0 >= t1 then return nil end
  step = step or math.clamp((t1 - t0) / 160, 6, 60)
  local function below(t)
    local p = o + d * t
    local h = (Map.height(p.X, p.Z))
    if sea and h < 0 then h = 0 end
    return p.Y <= h, h, p
  end
  if below(t0) then return o + d * t0, t0 end
  local t = t0
  while t < t1 do
    local tn = math.min(t1, t + step)
    if below(tn) then
      local a, b = t, tn
      for _ = 1, 10 do
        local m = (a + b) / 2
        if below(m) then b = m else a = m end
      end
      local _, h, p = below(b)
      return Vector3.new(p.X, h, p.Z), b
    end
    t = tn
  end
  return nil
end

---------------------------------------------------------------- 几张地图（用户 11-22：「加一个沙漠地图」「进入界面点地图」）
-- 上面算的是「岛屿突击」；沙漠「沙海」在 MapSands（同一套接口：height / ground / material / POINTS / CAMP / AIRFIELD ……，岛上才有的海滩、舰队、港口是空的）。
--   Map.use(id)：把那张图的字段、函数就地换进 Map 表（各模块手里拿着的 Map 表不用重新 require）；服务器开服时定一张（init.server.lua 等第一个玩家选），
--   客户端看 ReplicatedStorage 的 MapId 属性跟着换（init.client.lua）
Map.id = nil
Map.ids = { "hoggar" }   -- 用户 12-01：雪山太卡删了，换成阿哈加尔（11-29 已经删了钢城、沙海、岛图）
-- 载得了、但不进投票列表的图（12-19《赤桥雪谷》）：给 Workspace 设属性 MapName = "vermilion"（tools/build.luau map=vermilion 出的地点文件写好了），
--   或者地点起名带「赤桥 / 雪谷 / vermilion」（Places.lua）就开它。不进 Map.ids：一台服务器烘焙好的地形只有一张图的
--   （地形版本对不上要现写十几分钟），两张图各用各的地点文件
--   12-21《雾冠河谷》（codex 的雨林河谷，MapMistfall）同样：MapName = "mistfall"，或地点起名带「雾冠 / 河谷 / 雨林 / mistfall」
Map.extra = { "vermilion", "mistfall" }
-- 地图的尺寸（公里）、模式
Map.info = {
  hoggar = { km = 65, mode = "assault", sea = false },   -- 「阿哈加尔」（MapHoggar）：撒哈拉（沙海、台地、火山高原），坦克打一条宽谷，飞机 65 × 65 公里
  vermilion = { km = 4, mode = "conquest", sea = true },  -- 《赤桥雪谷》（MapVermilion）：codex 的阿尔卑斯河谷，4 × 4 公里；河面 y = 0（射线打到水面算落点）
  mistfall = { km = 1.2, mode = "conquest", sea = true },   -- 《雾冠河谷》（MapMistfall）：codex 的雨林河谷，能开车的一块 800 × 550 米；河、海的水面 y = 0
}
local KEEP = { use = true, profile = true, ids = true, extra = true, id = true, info = true, clamp = true, smooth = true, lerp = true, rayGround = true,
  Zones = true, Range = true, zoneOf = true }
local PROFILES = {}
function Map.profile(id)
  if not table.find(Map.ids, id) and not table.find(Map.extra or {}, id) then return nil end   -- 不在列表里的不载（删掉的岛、沙漠风暴：只换脚本的地点里 MapDesert 模块可能还在）
  if PROFILES[id] == nil then
    local ok, mod = pcall(function()
      local name = "Map" .. string.upper(string.sub(id, 1, 1)) .. string.sub(id, 2)
      -- 客户端一进游戏就 require Map：ReplicatedStorage 里的东西还在往下传，地图模块可能还没到——等久一点
      local mod = script.Parent:WaitForChild(name, 60)
      if not mod then error("等了 60 秒还没有 ReplicatedStorage." .. name) end
      return require(mod)
    end)
    -- 没载上不记死（下次 Map.use 还会再试：客户端照 MapId 属性再换一次时就到了）
    if ok and type(mod) == "table" then PROFILES[id] = mod end
    if not ok then warn("[地图] " .. tostring(id) .. " 加载不了：" .. tostring(mod)) end
  end
  return PROFILES[id] or nil
end
-- 地图分区（Zones.lua，用户 11-26 晚「每个地图单独一个区块」）：训练场那一块（Zones.RANGE）里的点问训练场自己的图（MapRange），
--   别处照旧问战场那张——高度、地面、坡度、材质、视线这些函数按坐标分派。换图（Map.use）以后重新包一遍
local okZ, Zones = pcall(function() return require(script.Parent:WaitForChild("Zones", 30)) end)
local okR, Range = pcall(function() return require(script.Parent:WaitForChild("MapRange", 30)) end)
if okZ and okR and type(Zones) == "table" and type(Range) == "table" then
  Map.Zones, Map.Range = Zones, Range
  function Map.zoneOf(x, z) return Zones.of(x, z) end
else
  warn("[地图] 分区模块没载上：训练场照战场的图算")
end
local function zoneWrap()
  if not Map.Zones then return end
  local inR = Zones.inRange
  -- 训练场那一块的框直接在这里比（同 Zones.inRange；12-02 卡顿排查：取地形高度全图几十处在用，原来每次多调一层 inRange）
  local box = Zones.RBOX
  local abs = math.abs
  for _, k in ipairs({ "height", "ground", "isLand", "slope", "flatW", "material", "navBlocked", "roadDist" }) do
    local f, g = Map[k], Range[k]
    if type(f) == "function" and type(g) == "function" then
      if box then
        local rx, rz, rb = box.x, box.z, box.b
        Map[k] = function(x, z, ...)
          if type(x) == "number" and type(z) == "number" and abs(x - rx) <= rb and abs(z - rz) <= rb then return g(x, z, ...) end
          return f(x, z, ...)
        end
      else
        Map[k] = function(x, z, ...)
          if type(x) == "number" and type(z) == "number" and inR(x, z) then return g(x, z, ...) end
          return f(x, z, ...)
        end
      end
    end
  end
  local fs = Map.segBlocked
  if type(fs) == "function" then
    Map.segBlocked = function(ax, az, ...)
      if type(ax) == "number" and type(az) == "number" and inR(ax, az) then return false end
      return fs(ax, az, ...)
    end
  end
  local fl = Map.lineClear
  if type(fl) == "function" then
    Map.lineClear = function(a, b, step)
      if typeof(a) == "Vector3" and inR(a.X, a.Z) then return Range.lineClear(a, b, step) end
      return fl(a, b, step)
    end
  end
end

function Map.use(id)
  if Map.id == id then return true end
  local P = Map.profile(id)
  if not P then return false end
  for k in pairs(Map) do
    if not KEEP[k] then Map[k] = nil end
  end
  for k, v in pairs(P) do
    if not KEEP[k] then Map[k] = v end
  end
  Map.id = id
  zoneWrap()
  return true
end

-- 一载入就换成阿哈加尔（各模块 require 到的 Map 一开始就是它）
Map.use("hoggar")

return Map
