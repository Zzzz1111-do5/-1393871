--!native
--!optimize 2
-- 全面大战场——阿哈加尔的地形（ReplicatedStorage.HoggarTerrain）：纯数学，服务器、客户端、测试台算出来一模一样
--   第三版（12-01 夜）。用户：「你就把这个地形当成8x8平方公里 然后 复制套用得了」「总之在能渲染非常远的基础上我不想看到任何棱角」
--   「两边交战的地图我觉得也是从简 但是地形多变…」「地形保持纯沙丘，全图一套光滑网格，远近一致」——
--   整张图（65 × 65 公里）就是一块沙丘地块（Rostenbach 的「Dune - Arrakis」，DuneTile.lua：约 8 公里见方、起伏 312 米）一块接一块平铺，
--   坦克交战区（8 × 8 公里，12-06 以前 6 × 6）也在里面、地形一点不改：远处画的光滑网格（Client/DuneTiles.lua，同一块地块切的 11 × 11 块重复摆）
--   和近处的体素、判撞地的高度是同一张面。原来雕的那一套（台地、火山高原、干河、石头城、村子脚下的平台……）都拿掉了：
--   掩体改成摆上去的大石头（MapHoggar.ROCKS），不再是地形的一部分。
--   T.sample(x, z, lod) → h 高, kind 种类（都是沙 0）, 其余 0（留着原来的八个返回值：HoggarFar 那边照旧接）；lod：采样间距（格）
--   T.natural(x, z, lod)：只要高；T.material(...)：材质名（"Sand"）；T.COLORS：材质颜色（World.lua SetMaterialColor、远处地形都用这张表）
local T = {}
local DT = require(script.Parent:WaitForChild("DuneTile"))
T.DUNE = DT

local function clamp(v, a, b) return v < a and a or (v > b and b or v) end
local function smooth(a, b, v)
  local t = (v - a) / (b - a)
  if t <= 0 then return 0 elseif t >= 1 then return 1 end
  return t * t * (3 - 2 * t)
end
local function lerp(a, b, t) return a + (b - a) * t end
T.clamp, T.smooth, T.lerp = clamp, smooth, lerp

local BASE = 12            -- 地块最低处落在多高（4 的倍数）
T.PLAIN, T.DUNE_BASE = BASE, BASE
T.DUNE0, T.DUNE1 = 0, 0    -- 「纯沙丘」从正中间起：整张图都是
T.HALF = 91000
-- 坦克交战区：8 × 8 公里（±ZONE；12-06 用户「交战区有点小 衔接有点不自然」：原来 6 × 6 公里、四周一道看不见的墙）——
--   照战雷：边上没有墙，出了界读秒（Armor.lua），小地图、大地图上界外画红色斜线（MapUI.lua）；正好一整块沙丘地块（22528 格）见方，交战区里地形不重复
-- 体素那一块：交战区外面再留 1088 格，按 2048 对齐（正好是地块网格的 12 × 12 块；原来 ±10240、10 × 10 块）
T.ZONE = 11200
T.CORE = { x0 = -12288, x1 = 12288, z0 = -12288, z1 = 12288 }
T.K = { sand = 0, rock = 9 }

local dh = DT.h
function T.sample(x, z, lod) return BASE + dh(x, z, lod), 0, 0, 0, 0, 0, 0, 0 end
function T.natural(x, z, lod) return BASE + dh(x, z, lod) end
function T.ground(x, z, lod) return BASE + dh(x, z, lod), 0, 0, 0, 0 end
function T.duneW() return 1 end
function T.material() return "Sand" end
-- 这一点的坡度（往 +X、+Z 每格升多少）
function T.grad(x, z) return DT.grad(x, z) end
T.bad = DT.bad   -- 取高函数收到过几次非数的坐标、头一次是谁传的（DuneTile.lua；性能面板、测试看）
T.DT = DT
T.MAXH = BASE + DT.RELIEF + 8

-- 材质颜色：别的几种只在弹坑、核爆的焦土、石头脚下用到（12-01 用户「你把这泛黑的地方也改成黄色吧」：都往黄里靠）
--   12-27 照微电影重配：原来沙是 (238,192,112)，再由客户端的「交战区沙色」默认 −20 压深、压黄——合起来又黄又艳。现在底色直接就是
--   片子里那种哑的浅褐黄，滑条默认归零（Client/Settings.lua）；白天的光照（LightLooks.HOGGAR.day）和这组颜色是一起解出来的，要改一起改。
--   别的几种照沙子退了多少艳就退多少，彼此的深浅关系没动
T.COLORS = {
  Sand = { 224, 186, 130 },
  Sandstone = { 206, 168, 122 },
  Rock = { 182, 148, 112 },
  Basalt = { 160, 134, 106 },
  Slate = { 174, 144, 112 },
  Ground = { 198, 162, 118 },
  Mud = { 188, 156, 118 },
  Limestone = { 214, 180, 136 },
  Cobblestone = { 194, 160, 120 },
  CrackedLava = { 144, 118, 94 },
}

return T
