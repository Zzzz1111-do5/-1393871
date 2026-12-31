--!optimize 2
-- Roblox全面大战场——守方工事的型号与摆放（服务器、客户端共用）：地图自带，每局开局时系统摆好，玩家不用（也不能）自己部署
--   工事：机枪碉堡（12.7 毫米机枪，从射孔里打，左右各 60°）、岸防炮（127 毫米舰炮改的岸炮，打登陆艇、舰艇，也打滩上的车）、
--     高炮（双联 35 毫米，近炸引信，只打飞机）、M777 榴弹炮阵地（155 毫米，山脊后面，曲射）；
--     没人操作时 AI 打，自己队的玩家走过去按 E 就能接手操作（F 离开）；能被打掉（伤害类别 fort：步枪几乎打不动，要火箭筒、炸药包、坦克炮、炮击、炸弹）；
--     据点被攻方拿下后，挨着这个据点的工事归攻方
--   障碍：钢刺猬（滩头水线一带，挡车）、铁丝网（滩后，人走进去慢、车压过去就压坏、炸一下就炸断、工兵能剪开）、
--     雷区（滩后两侧，有警示牌；只炸攻方，炮弹落在附近会被引爆，工兵能探出来、排掉）
--   单位：格（1 米约 2.8 格）。工事的坐标系同车辆：原点在底面中心（着地），X 右、Y 上、−Z 朝前（射孔、炮口的默认朝向）
--   摆放按 Map 算，每局一样：服务器开局时照 FortDefs.layout(Map) 建；客户端只按实体属性画样子
local FortDefs = {}
local V = Vector3.new

-- 武器：kind gun 直射（射线判定）、shell 有弹道的炮弹、flak 高炮弹（近炸引信）
--   rate 两发间隔、burst 一个点射几发、pause 点射之间歇多久；range 射程；spread 散布（度）、spreadPer 每格距离多几度
FortDefs.W = {
  hmg = { kind = "gun", dmg = 34, rate = 0.12, burst = { 5, 9 }, pause = { 1.0, 1.8 }, range = 820, spread = 1.2, spreadPer = 0.0035,
    vs = { inf = 1, light = 0.5, armor = 0.04, air = 0.4, ship = 0.05, fort = 0.12 }, fx = "lmg", head = 1, snd = "mg127" },   -- snd：客户端声音（Fx.lua G.gunSnd）
  naval127 = { kind = "shell", dmg = 520, speed = 950, gscale = 0.5, splash = 15, rate = 10, range = 3300, minR = 160,   -- rate 原来 8：攻方还没有舰艇压制岸防炮
    vs = { inf = 1, light = 1.4, armor = 0.9, air = 0, ship = 1.4, fort = 1 }, fx = "tank" },
  flak35 = { kind = "flak", dmg = 70, speed = 1150, gscale = 0.15, splash = 11, rate = 0.25, range = 2300, fuse = 9, spread = 1.1,
    vs = { inf = 0.6, light = 0.4, armor = 0.05, air = 2.2, ship = 0.1, fort = 0.2 }, fx = "ac" },
  how155 = { kind = "arty", dmg = 340, splash = 26, rate = 8, minR = 300, maxR = 3800, flight = 6, scatter = 14,
    vs = { inf = 1, light = 1, armor = 0.6, air = 0, ship = 0.5, fort = 1.2 } },
}
for id, w in pairs(FortDefs.W) do w.id = id end
-- 玩家操作时：弹匣（打空了换弹）；AI 打不用换弹
FortDefs.MAG = { hmg = { mag = 100, reload = 5 }, flak35 = { mag = 40, reload = 6 } }

-- 型号：size 命中盒（也挡人）；turret.pivot 转轴（相对底面中心）、trav 每秒转几度、arc 能转到正前方左右各几度（180 = 一圈）、elev 俯仰范围；
--   gun.pivot 耳轴（相对转轴）、len 炮管长；sight 看多远；targets 打哪些目标（inf 步兵、veh 地面车辆、boat 艇和舰、air 飞机）
FortDefs.D = {
  bunker = { hp = 1400, size = V(16, 7.2, 14), weapon = "hmg", sight = 820,
    turret = { pivot = V(0, 4.6, -5.2), trav = 70, arc = 60, elev = { -14, 18 } }, gun = { pivot = V(0, 0, 0), len = 4.4 },
    targets = { inf = true, veh = true } },
  coastal = { hp = 2600, size = V(20, 9, 20), weapon = "naval127", sight = 3300,
    turret = { pivot = V(0, 4.6, 0.6), trav = 18, arc = 150, elev = { -6, 40 } }, gun = { pivot = V(0, 1.6, -4.4), len = 20 },
    targets = { boat = true, veh = true } },
  aaa = { hp = 900, size = V(14, 6, 14), weapon = "flak35", sight = 2300,
    turret = { pivot = V(0, 2.4, 0), trav = 85, arc = 180, elev = { -4, 85 } }, gun = { pivot = V(0, 1.4, -0.6), len = 7.6 },
    targets = { air = true } },
  howitzer = { hp = 1000, size = V(12, 5, 22), weapon = "how155", sight = 3800,
    turret = { pivot = V(0, 3.0, 1.0), trav = 20, arc = 25, elev = { 0, 70 } }, gun = { pivot = V(0, 0.3, 0), len = 14.5 },
    targets = { arty = true } },
}
-- 玩家走到哪儿能接手（相对底面中心）：碉堡后门、炮塔后面、炮架旁边、大架尾巴
FortDefs.MAN = { bunker = V(0, 3, 8.2), coastal = V(0, 2, 11), aaa = V(5.5, 1.5, 3), howitzer = V(3.5, 1.5, 9) }
for id, d in pairs(FortDefs.D) do d.id = id end

function FortDefs.get(id) return FortDefs.D[id] end

-- 炮塔、炮口的世界坐标：base 是底面中心的 CFrame（−Z 朝前）；ty 方位（度，正数往右）、gp 俯仰（度，正数往上）
function FortDefs.turretCF(d, base, ty)
  return base * CFrame.new(d.turret.pivot) * CFrame.Angles(0, -math.rad(ty or 0), 0)
end
function FortDefs.gunCF(d, base, ty, gp)
  return FortDefs.turretCF(d, base, ty) * CFrame.new(d.gun.pivot) * CFrame.Angles(math.rad(gp or 0), 0, 0)
end
function FortDefs.muzzle(d, base, ty, gp)
  return FortDefs.gunCF(d, base, ty, gp) * CFrame.new(0, 0, -d.gun.len)
end

-- 障碍
FortDefs.WIRE = { len = 16, slow = 0.35, r = 4.5 }          -- 一段铁丝网多长、人在里面走路速度乘多少、离铁丝网多近算在里面
FortDefs.MINE = {
  ap = { dmg = 150, splash = 9, vs = { inf = 1, light = 0.5, armor = 0.1, air = 0, ship = 0, fort = 0 }, trig = 3.2 },     -- 防步兵雷
  at = { dmg = 300, splash = 10, vs = { inf = 0.8, light = 3.5, armor = 3.2, air = 0, ship = 0, fort = 0 }, trig = 6.5 },   -- 防坦克雷（只有车压上去才炸）
  chain = 11,   -- 爆炸离雷多近会把它引爆（炮火准备能开出通路）
}

---------------------------------------------------------------- 摆放

-- (x, z) 附近找一块放工事的平地：陆地、四角高差小；返回 x, z（找不到就原地）
local function siteNear(Map, x, z, r, size)
  local best, bx, bz = 1e9, x, z
  local hx, hz = size.X * 0.5, size.Z * 0.5
  for i = 0, 30 do
    local a, rr = i * 2.39996, r * math.sqrt(i / 30)
    local px, pz = x + math.cos(a) * rr, z + math.sin(a) * rr
    local h0 = Map.height(px, pz)
    if h0 > 1.5 then
      local lo, hi = h0, h0
      for _, o in ipairs({ { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } }) do
        local h = Map.height(px + o[1] * hx, pz + o[2] * hz)
        if h < lo then lo = h end
        if h > hi then hi = h end
      end
      local s = (hi - lo) + rr * 0.015 + ((lo < 1) and 50 or 0)
      if s < best then best, bx, bz = s, px, pz end
    end
  end
  return bx, bz
end
FortDefs.siteNear = siteNear

-- 朝向：从 (x, z) 看向 (tx, tz) 的 CFrame（原点在地面上）
local function faceCF(Map, x, z, tx, tz)
  local y = Map.ground(x, z)
  local p = V(x, y, z)
  local look = V(tx - x, 0, tz - z)
  if look.Magnitude < 0.1 then look = V(0, 0, 1) end
  return CFrame.lookAt(p, p + look.Unit)
end
local function layoutBases(Map)
  local out = {}
  local n = 0
  for side, HB in pairs(Map.BASES) do
    for _, o in ipairs({ { -500, -100 }, { 500, 0 }, { -1500, 900 }, { 1500, 900 } }) do
      local x, z = Map.baseW(HB, o[1], o[2])
      local tx, tz = Map.baseW(HB, o[1], o[2] - 2000)
      local d = FortDefs.D.aaa
      local sx, sz = siteNear(Map, x, z, 26, d.size)
      n += 1
      table.insert(out, { id = "f" .. n, kind = "aaa", cf = faceCF(Map, sx, sz, tx, tz), tag = "base_" .. side, home = side })
    end
  end
  return out
end

-- 全部工事：{ id, kind（bunker / coastal / aaa）, cf（底面中心，−Z 朝前）, pt（附近的据点：据点被攻方拿下后这处工事就废了）, tag（位置名） }
-- 地图自带工事的布置：雪山两边主基地的防空阵地（岛图的岸防炮台、碉堡、沙海的阵地 11-29 删了）
function FortDefs.layout(Map)
  if Map.FORTS_NONE then return {} end   -- 赤桥雪谷（12-19）：基地的防空阵地是照阿哈加尔的大基地排的（横着一千五百格），小图上落在河里、山坡上——不摆
  if Map.BASES then return layoutBases(Map) end
  return {}
end

-- 障碍（钢刺猬、铁丝网、雷区、警示牌）：雪山没有（岛图的滩头、沙海的边境沙墙 11-29 删了）
function FortDefs.obstacles(Map)
  return { hog = {}, wire = {}, mines = {}, signs = {} }
end

return FortDefs
