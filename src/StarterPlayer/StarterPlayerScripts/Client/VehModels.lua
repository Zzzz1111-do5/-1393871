--!optimize 2
-- Roblox全面大战场（客户端）——地面载具的样子：导入了原模型就用原模型（见下），没有就按 VehDefs 的尺寸用零件拼——车体（首上装甲、侧裙、发动机舱、反应装甲块）、
--   履带车的负重轮 / 主动轮 / 诱导轮 / 履带（下面一段段跟着负重轮上下）、轮式车的车轮（带轮毂、挡泥板，前轴转向）、
--   各式炮塔（楔形、圆形、艾布拉姆斯、步战车、遥控武器站、自行高炮、火神炮、自行榴弹炮、发射箱）、炮管（抽烟装置、炮口制退器）、
--   烟幕弹发射筒（就装在 VehDefs 规定的位置、朝规定的方向）
--   返回 { model, parts = { { 零件, 组, 相对位置 } }, wheels = { … } }：组是 hull（车体）/ turret / gun / wheel（第几个轮）/ seg（履带段）
--   每帧由 View 按车体、炮塔、炮、各轮的姿态算出零件位置（BulkMoveTo）
local VehModels = {}

-- 原模型（网页版装备模型原样转的 models/veh/<模型键>.glb，Studio 里导入后由 Imports.lua 收进 ReplicatedStorage.Imported.Veh.<模型键>）：
--   有就整辆换成它（真实尺寸，不缩放；车体、炮塔、炮、各个车轮照元数据 ImportedMeta 摆、按各自的转轴动），没有就用下面零件拼的
local RS = game:GetService("ReplicatedStorage")
local VL = nil   -- 同模型各型的外观微调（VariantLooks，用户 11-29）
pcall(function() VL = require(game:GetService("ReplicatedStorage"):WaitForChild("VariantLooks", 5)) end)
local Tint = require(script.Parent:WaitForChild("Tint"))   -- 导入的贴图没出来时的底色（原贴图的平均色）
local TURN = require(RS:WaitForChild("ImportTurn")).TURN   -- 导入的每块网格被 Roblox 转了半圈（ImportTurn.lua）：摆的时候转回来
local TM = require(RS:WaitForChild("TankMods"))   -- 坦克改装：爆反块、主动防御、车顶加特林（用户 11-19）
local VD = require(RS:WaitForChild("VehDefs"))   -- 支腿怎么折（VehDefs.legCF，12-11 第七十六包）
local VehFx = require(script.Parent:WaitForChild("VehFx"))   -- 排气口在哪（VehFx.exhaustOf，12-27 第一百零四包）
-- 按原模型拟合的车体外形（ArmorMeta：车体凸多面体）——车灯贴在真车头、车尾表面上用（12-12 用户「坦克灯光位置不对」）
local ARMOR = nil
local function armorMeta()
  if ARMOR == nil then
    local ok, r = pcall(function() return require(RS:WaitForChild("ArmorMeta", 3)) end)
    ARMOR = (ok and type(r) == "table") and r or false
  end
  return ARMOR or nil
end
-- 车体多面体在 (x, y) 这条前后线上：车头表面的 z（−Z 朝前，越小越靠前）、车尾表面的 z；这条线碰不到车体返回 nil
local function hullFaceZ(am, x, y)
  local zf, zb = nil, nil
  for _, poly in ipairs(am.h or {}) do
    local lo, hi, inside = -math.huge, math.huge, true
    for i = 1, #poly - 5, 6 do
      local nx, ny, nz, dd = poly[i], poly[i + 1], poly[i + 2], poly[i + 3]
      local r = dd - nx * x - ny * y
      if math.abs(nz) < 1e-4 then
        if r < 0 then inside = false break end
      elseif nz < 0 then
        lo = math.max(lo, r / nz)
      else
        hi = math.min(hi, r / nz)
      end
    end
    if inside and lo <= hi and lo > -math.huge and hi < math.huge then
      zf = zf and math.min(zf, lo) or lo
      zb = zb and math.max(zb, hi) or hi
    end
  end
  return zf, zb
end
VehModels.hullFaceZ = hullFaceZ
local IM = nil
do
  local ok, r = pcall(function() return require(RS:WaitForChild("ImportedMeta", 3)) end)
  if ok and type(r) == "table" then IM = r end
end
-- 型号 → 原模型：先找 alias 的模型键；那个模型还没导入（Studio 里没导新 GLB）就退回 old 的旧模型键
--   （用户 11-23「原模型也换成这个」：M1A1 换成从 Sketchfab 原文件直接转的 m1a1i，没重新导入的照旧用以前的 m1a1）
local function importedFor(d, pri)
  if not IM then return nil end
  local imp = RS:FindFirstChild("Imported")
  local veh = imp and imp:FindFirstChild("Veh")
  local keys = { IM.alias and IM.alias[d.id] }
  local old = IM.old and IM.old[d.id]
  if type(old) == "string" then table.insert(keys, old) end
  for _, key in ipairs(keys) do
    local info = IM.m[key]
    local f = info and veh and veh:FindFirstChild(key)
    if f then
      local n = f:GetAttribute("N")   -- 服务器记的块数：还没全复制过来就先不用（View 等块齐了再重建）
      if n and #f:GetChildren() < n then
        if f:GetAttribute("Art") and VehModels.wantArt then VehModels.wantArt(key, pri) end   -- 地点文件里带着的真模型（VehArt.lua）：去装，好了再重搭
        return nil
      end
      return key, info, f
    end
  end
  return nil
end
VehModels.importedFor = importedFor

local V = Vector3.new
local CF = CFrame.new
local RGB = Color3.fromRGB
local MAT = Enum.Material
local CYL, BALL = Enum.PartType.Cylinder, Enum.PartType.Ball
-- 「窗帘-1」红外干扰灯在各原模型上的位置（车坐标，炮塔转角 0；用户 11-28「t90我记得有一对红色的车灯 这个一定要还原的跟原车一样」）：
--   gx 炮的横坐标、sx 灯离炮多远、y 灯的中心高、zf 灯盒正面（朝前 −Z）、w / h / d 灯盒宽高深——tools/models 的射线量的：
--   坐在炮塔正面防护块的上沿、紧挨着炮盾两边（T-90A 借 T-90M 的模型）
local SHTORA = { t90m = { gx = -0.094, sx = 1.5, y = 5.86, zf = -4.35, w = 0.85, h = 0.72, d = 0.75 } }
local ALONG_Z = CFrame.Angles(0, math.pi / 2, 0)   -- 圆柱的轴（X）转到 Z（炮管、烟幕弹管）
local UPRIGHT = CFrame.Angles(0, 0, math.pi / 2)  -- 圆柱的轴转到 Y（竖着的圆盘、舱盖）

local CAMO = {
  atk = { base = RGB(86, 100, 68), dark = RGB(60, 70, 48), light = RGB(118, 126, 90) },   -- 解放军：林地绿
  def = { base = RGB(176, 158, 116), dark = RGB(128, 114, 84), light = RGB(198, 184, 146) },   -- 美军：沙色
}
local TRACK, RUBBER, STEEL, GLASS = RGB(44, 44, 46), RGB(28, 28, 30), RGB(70, 72, 74), RGB(40, 54, 62)

-- 载具的质感照微电影（用户 12-27「把宣传片的画质……以及你做的载具和飞机的质感」）：
--   Roblox 的 Metal 是一面镜子（粗糙度 0.18、整块当金属反光），拿它当车漆就是一层亮铁皮；SmoothPlastic 发亮发油。真车是哑光迷彩漆，上面落一层土。
--   · 漆面一律 Concrete：粗糙度 0.71、不反金属光，自己的底色最接近白——迷彩颜色不走样；
--   · 深色的枪管、枪架、履带、轮胎用 Rubber：粗糙度 0.58、只带一点点金属光（磷化钢、橡胶）；
--   · 土：车轮和履带盖四成，车体越靠近地面越多（离地 1.5 米以下三成渐变到一成），炮塔、炮薄薄一层
local PAINT, DULL = MAT.Concrete, MAT.Rubber
local function matte(mat, c)
  if mat == nil or mat == MAT.Metal or mat == MAT.SmoothPlastic or mat == MAT.Plastic or mat == MAT.DiamondPlate then
    return (c.R + c.G + c.B < 0.72) and DULL or PAINT
  end
  return mat
end
VehModels.matte = matte
-- 土的颜色跟着图走：沙漠是沙尘，别的图是干泥巴
local function dustColor()
  local ok, Cfg = pcall(function() return require(RS:WaitForChild("Config", 3)) end)
  if ok and type(Cfg) == "table" and Cfg.Map == "hoggar" then return RGB(188, 156, 112) end
  return RGB(122, 106, 84)
end

-- paint：科技树暂用车的真车涂装（TechTree.paint，{ base, dark, light } 各是 RGB 三元组）；没给就按阵营
function VehModels.build(d, team, mods, paint)
  local C = CAMO[team] or CAMO.atk
  if type(paint) == "table" and paint.base then
    local function c3(t, dflt) return (type(t) == "table") and RGB(t[1], t[2], t[3]) or dflt end
    C = { base = c3(paint.base, C.base), dark = c3(paint.dark, C.dark), light = c3(paint.light, C.light) }
  end
  local m = Instance.new("Model")
  m.Name = d.id
  local parts, wheels = {}, {}
  local rng = Random.new(#d.id * 7919 + (team == "def" and 1 or 0))
  local DUSTC = dustColor()

  local function add(group, size, off, color, mat, shape, idx)
    local mt = matte(mat, color)
    if mt == PAINT or mt == DULL then   -- 落土（见 matte 上面的说明）
      local k = (group == "wheel" or group == "seg") and 0.4
        or (group == "hull") and 0.1 + 0.24 * math.clamp((4.2 - off.Y) / 3.2, 0, 1) or 0.08
      color = color:Lerp(DUSTC, k)
    end
    local p = Instance.new((shape == "wedge") and "WedgePart" or "Part")
    if shape and shape ~= "wedge" then p.Shape = shape end
    p.Size = size
    p.Color = color
    p.Material = mt
    p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch = true, false, false, false
    p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
    p.CFrame = off
    p.Parent = m
    table.insert(parts, { p, group, off, idx })
    return p
  end
  local function hull(size, off, color, mat, shape) return add("hull", size, off, color or C.base, mat or MAT.Metal, shape) end
  local function tur(size, off, color, mat, shape) return add("turret", size, off, color or C.base, mat or MAT.Metal, shape) end
  local function gun(size, off, color, mat, shape) return add("gun", size, off, color or C.base, mat or MAT.Metal, shape) end
  -- 一根沿 −Z 的圆管：从 z0 到 z1（z1 更靠前），直径 dia
  local function tube(fn, x, y, z0, z1, dia, color, mat)
    local L = math.abs(z1 - z0)
    return fn(V(L, dia, dia), CF(x, y, (z0 + z1) / 2) * ALONG_Z, color, mat, CYL)
  end
  -- 零件拼的车顶遥控武器站（原模型上没有机枪、或者机枪和炮塔分不开的坦克：99A2、15 式、零件拼的 M10；用户 11-19：坦克的机枪要能转，开火位置要在机枪）：
  --   座圈、武器站的罩子、光电盒子跟着底座转（rws，原点在座圈中心），12.7 毫米机枪（机匣、散热套筒、枪管、弹箱）跟着俯仰（rwg，原点在俯仰轴）；
  --   gunOff 俯仰轴相对座圈中心，muz 枪口在俯仰轴前面多远——枪口正好在服务器算的枪口上（VehDefs.muzzle 的 rws）
  local function rwsMg(gunOff, muz)
    local GM, BL = RGB(54, 56, 52), RGB(30, 31, 30)
    local function rw(size, off, color, mat, shape) return add("rws", size, off, color or C.base, mat or MAT.Metal, shape) end
    local function rg(size, off, color, mat, shape) return add("rwg", size, off, color or GM, mat or MAT.Metal, shape) end
    local gy, gz = gunOff.Y, gunOff.Z
    rw(V(0.22, 1.7, 1.7), CF(0, 0.11, 0) * UPRIGHT, C.dark, MAT.Metal, CYL)   -- 座圈
    rw(V(1.0, math.max(0.3, gy - 0.25), 1.1), CF(0, 0.22 + math.max(0.3, gy - 0.25) / 2, gz * 0.45), C.base)   -- 武器站的罩子（底座）
    rw(V(0.2, 0.55, 0.5), CF(0.42, gy - 0.12, gz), C.base)   -- 枪架右侧板
    rw(V(0.2, 0.55, 0.5), CF(-0.42, gy - 0.12, gz), C.base)   -- 枪架左侧板
    rw(V(0.5, 0.42, 0.58), CF(-0.78, gy + 0.05, gz + 0.05), GM)   -- 光电盒子（左边）
    rw(V(0.22, 0.2, 0.06), CF(-0.78, gy + 0.08, gz - 0.25), RGB(18, 22, 26), MAT.Glass)   -- 镜头
    rg(V(0.42, 0.44, 1.35), CF(0, 0, 0.35), GM)   -- 机匣
    rg(V(0.16, 0.3, 0.26), CF(0, -0.08, 1.12), BL)   -- 后部握把
    tube(rg, 0, 0.04, -0.32, -1.25, 0.26, BL)   -- 散热套筒
    tube(rg, 0, 0.04, -1.25, -muz, 0.14, BL)   -- 枪管
    rg(V(0.11, 0.2, 0.2), CF(0, 0.04, -muz + 0.08), BL)   -- 枪口制退器
    rg(V(0.36, 0.44, 0.62), CF(0.44, -0.04, 0.3), C.base)   -- 弹箱（右边供弹）
  end
  -- 手动的车长重机枪（99A 的 QJC-88 12.7 毫米，用户 11-21 晚：照真车加回车顶机枪）：车长舱口的座圈、枪架立柱和叉架、
  --   机匣、粗枪管、枪口制退器、左边弹箱、后面两个握把、环形瞄具——没有遥控武器站的罩子和光电盒子；照样跟着瞄准转、从枪口开火
  local function manualMg(gunOff, muz)
    local GM, BL, OD = RGB(52, 54, 50), RGB(28, 29, 28), RGB(76, 82, 58)
    local function rw(size, off, color, mat, shape) return add("rws", size, off, color or C.base, mat or MAT.Metal, shape) end
    local function rg(size, off, color, mat, shape) return add("rwg", size, off, color or GM, mat or MAT.Metal, shape) end
    local gy, gz = gunOff.Y, gunOff.Z
    rw(V(0.16, 1.6, 1.6), CF(0, 0.08, 0) * UPRIGHT, C.dark, MAT.Metal, CYL)   -- 舱口座圈
    local postH = math.max(0.3, gy - 0.2)
    rw(V(0.16, postH, 0.16), CF(0, 0.16 + postH / 2, gz), GM)   -- 枪架立柱
    rw(V(0.5, 0.1, 0.2), CF(0, gy - 0.2, gz), GM)   -- 叉架
    rg(V(0.34, 0.36, 1.2), CF(0, 0, 0.32), GM)   -- 机匣
    for sx = -1, 1, 2 do rg(V(0.07, 0.2, 0.07), CF(sx * 0.11, -0.08, 1.0), BL) end   -- 两个握把
    tube(rg, 0, 0.03, -0.28, -muz + 0.25, 0.16, BL)   -- 粗枪管
    rg(V(0.2, 0.2, 0.3), CF(0, 0.03, -muz + 0.12), BL)   -- 枪口制退器
    rg(V(0.32, 0.4, 0.55), CF(-0.36, -0.06, 0.28), OD)   -- 弹箱（左边供弹）
    rg(V(0.03, 0.16, 0.16), CF(0, 0.28, -0.25), BL)   -- 环形瞄具
  end
  -- 一组迷彩斑块（贴在一个面上的薄片）
  local function blotches(fn, cx, cy, cz, w, h, axis, n)
    for _ = 1, n do
      local u, v = (rng:NextNumber() - 0.5) * w, (rng:NextNumber() - 0.5) * h
      local sw, sh = rng:NextNumber(1.2, 3.2), rng:NextNumber(0.6, 1.6)
      if axis == "x" then fn(V(0.06, sh, sw), CF(cx, cy + v, cz + u), C.dark, MAT.SmoothPlastic)
      elseif axis == "y" then fn(V(sw, 0.06, sh), CF(cx + u, cy, cz + v), C.dark, MAT.SmoothPlastic) end
    end
  end

  local W, L, H, hh, clear = d.W, d.L, d.H, d.hullH, d.clear
  local extra = {}   -- 原模型的炮塔 / 炮转轴、悬架行程（View 用）
  -- 原模型上逐块切出来的爆反（12-04，tools/models/erasplit.py；用户：「把那一块建模单独截取 然后做出爆反效果」）：
  --   eraG[组] = 平时画的合成块（同一区同一侧的砖合成一个网格：没挨打的车只多这几块零件）；
  --   eraT[块号] = 那一块砖自己的网格（模板名、元数据）——这一组有块被炸掉了才克隆出来换上（VehModels.eraBlown）
  local eraG, eraT, eraSpawn = {}, {}, nil

  ---------------------------------------------------------------- 原模型
  local ikey, info, folder = importedFor(d)
  if ikey then
    local function v3(t) return V(t[1], t[2], t[3]) end
    -- 整车偏移（元数据 off，12-11 第七十五包：M270 原模型整车往右偏了 1.1 格——tools/models/llmsplit.py 写的）：
    --   原模型坐标里的位置（各块的中心、炮塔转轴、炮耳轴、车轮、补的小件）都加上它，挪回车中心；大小、相对偏移不加
    local OFF = info.off and v3(info.off) or V()
    local function v3o(t) return v3(t) + OFF end
    -- 同一个原模型的几型车各自的外观微调（VariantLooks：炮管长短粗细、车顶机枪换手动的、补的小件、整车色调；用户 11-29）
    local LK = VL and VL.get(d.id) or nil
    local lkGun = LK and LK.gun
    local lkHide = LK and LK.hide or {}
    local lkManual = LK and LK.rws == "manual"
    -- 原模型里抬着的发射架（爱国者：VehDefs gun.rest = 原模型发射箱的仰角，12-09 第七十四包）：绕型号表里量的铰链转回放平当零位（行军姿势），
    --   转轴也用型号表的（元数据里那个耳轴是网页版估的，不在铰链上）
    local gRest = d.gun and d.gun.rest
    local tpiv = (gRest and d.turret.pivot) or (info.tur and v3o(info.tur)) or d.turret.pivot
    local gpiv = (gRest and (d.turret.pivot + d.gun.pivot)) or (info.gun and v3o(info.gun)) or (tpiv + d.gun.pivot)
    -- 遥控武器站（M1A2 的 CROWS）：底座转轴、M2 俯仰轴（用户：机枪也要能转动）
    local rpiv = info.rws and info.rws.p and v3o(info.rws.p) or nil
    local rgpiv = info.rws and info.rws.g and v3o(info.rws.g) or nil
    local laspiv = info.las and info.las.p and v3o(info.las.p) or nil
    local lahpiv = laspiv and v3o(info.las.g) or nil
    -- 坦克不带机枪（VehDefs.TANK_MG，用户 11-22「坦克不要弄哪个机枪」）：原模型里拆出来的机枪（RwsGun）不画，
    --   座圈、观察镜、舱盖（Rws）照旧画、焊死在炮塔上；元数据要求拼的机枪（mk）也不拼
    local noMg = d.noRoofMg == true and d.cat == "tank"
    if noMg then rpiv, rgpiv = nil, nil end
    if lkManual and rpiv and rgpiv then   -- CROWS 换成手动机枪：原模型的武器站、机枪不画（下面照 99A 拼一挺）
      lkHide = setmetatable({ Rws = true, RwsGun = true }, { __index = lkHide })
    end
    -- 车轮：每个轮一个弹簧（中心、半径照原模型）；轮式车最前面 d.steer 排转向
    local wix, names = {}, {}
    for g in pairs(info.wheels or {}) do table.insert(names, g) end
    table.sort(names)
    local zs = {}
    for _, g in ipairs(names) do
      local w = info.wheels[g]
      local c = v3o(w.c)
      local wi = #wheels + 1
      wheels[wi] = { x = c.X, z = c.Z, r = c.Y, rad = math.max(w.r, 0.3), side = (c.X < 0) and -1 or 1, dy = 0, vy = 0, spin = 0, steer = false }
      wix[g] = wi
      table.insert(zs, c.Z)
    end
    if #wheels == 0 then
      -- 原模型的车轮和车身是一整块（JLTV、M270、M1150、M1A1、96 式……）：照型号表的轮位（按原模型的长宽缩放）放几个看不见的弹簧，
      --   车身照样随地面起伏、俯仰、侧倾
      local hb = info.hull or { info.w, info.h, info.len }   -- 车身的宽、高、长
      local kz, kx = hb[3] / math.max(d.L, 1), hb[1] / math.max(d.W, 1)
      local function spring(x, z, r) wheels[#wheels + 1] = { x = x * kx, z = z * kz, r = r, rad = r, side = (x < 0) and -1 or 1, dy = 0, vy = 0, spin = 0, steer = false } end
      if d.arch == "tracked" and d.rw then
        local R = d.rw
        for s = -1, 1, 2 do
          for i = 1, R.n do spring(s * R.x, R.z0 + (i - 1) * (R.z1 - R.z0) / math.max(R.n - 1, 1), R.r) end
        end
      elseif d.axles then
        for _, z in ipairs(d.axles) do
          for s = -1, 1, 2 do spring(s * d.wx, z, d.wr) end
        end
      end
    end
    if d.arch == "wheeled" and #zs > 0 then
      table.sort(zs)
      local axles = {}
      for _, z in ipairs(zs) do
        if #axles == 0 or z - axles[#axles] > 1.5 then table.insert(axles, z) end
      end
      local lim = axles[math.min(#axles, d.steer or 1)] + 0.75
      for _, w in ipairs(wheels) do w.steer = w.z <= lim end
    end
    local carve = { cav = {}, glass = {}, inside = {} }
    local nBarrels = nil   -- 双联炮单独拆出来的炮管有几根（Gun1 / Gun2）
    local hasAgl = nil     -- 车头的自动榴弹发射器单独拆出来了（BMPT 的 Agl1 / Agl2）
    local legs = nil       -- 切出来的支腿（爱国者，元数据 g = "Leg"）：{ [第几条] = { h = 铰链, side = 左 −1 右 +1 } }
    local ammoVis = nil    -- 发射架上看得见的弹（M-SHORAD：毒刺前盖 mk = "sam"、地狱火 mk = "atgm"）：{ [mk] = { [第几个] = { 零件… } } }
    -- carve.py 改过的块换了新名字（rep = 它顶替的旧块）：导入了新块就不用旧块；没重新导入的照旧用旧块
    local replaced = {}
    for name, p in pairs(info.parts) do
      if p.rep and folder:FindFirstChild("V_" .. ikey .. "__" .. name) then
        for _, old in ipairs(p.rep) do replaced[old] = true end
      end
    end
    -- 车顶机枪拆出来了（tools/models/vehrws.py，元数据里改过的块带着拆之前的 c0 / s0）：Studio 里还没重新导入这个 GLB（找不到拆出来的 RwsGun 块）
    --   就按拆之前的中心、大小摆旧块（不然旧块被拉成新块的大小、变形）；机枪还是焊在炮塔上，等重新导入
    local splitIn = false
    for name, p in pairs(info.parts) do
      if p.g == "RwsGun" and folder:FindFirstChild("V_" .. ikey .. "__" .. name) then splitIn = true break end
    end
    -- 真车没有这些爆反块的同模型型号（VehDefs 的 noEra：T-72 乌拉尔 / A / B、T-80B、M1A2 早期型……）：切出来的爆反块不画——
    --   块底下的车体表面原模型是完整的（T-72 的光首上、艾布拉姆斯的光裙板）；侧裙板本身那几组（eo）照画
    local noEraLook = d.noEra == true
    for name, p in pairs(info.parts) do
      local src = folder:FindFirstChild("V_" .. ikey .. "__" .. name)
      if p.g == "Link" then src = nil end   -- 履带板的模板（VehArt.lua / Tracks.lua）：不是车身上的块
      if p.k == "era" then   -- 一块块的砖：先只记下模板，炸到这一组才用
        if (src and src:IsA("BasePart")) or folder:GetAttribute("Art") then   -- 现场装配的：砖晚一点才烤好，用的时候再找
          eraT[p.ek] = eraT[p.ek] or {}
          table.insert(eraT[p.ek], { src = src, p = p, nm = "V_" .. ikey .. "__" .. name })
        end
        src = nil
      elseif p.k == "erag" and noEraLook and not p.eo then
        src = nil
      end
      if p.s0 and not splitIn then p = setmetatable({ s = p.s0, c = p.c0 }, { __index = p }) end
      if p.old and splitIn then src = nil end   -- 整块拆走了的旧块（元数据标 old）：导入了拆过的新块就不画它
      -- k = int：原模型自带的车内（M1A1 的炮塔内饰，拆成 Int_* 十几块）不放进车模——坐进车里时内饰（InteriorAbrams）自己克隆、按组摆（炮尾后坐、握把摆）
      if src and src:IsA("BasePart") and not (noMg and p.g == "RwsGun") and not replaced[name] and p.k ~= "int" and not lkHide[p.g] and not lkHide[name] then
        local mp = Tint.fix(src:Clone(), src)
        mp.Anchored, mp.CanCollide, mp.CanQuery, mp.CanTouch = true, false, false, false
        mp.Size = v3(p.s)
        -- 炮管长短粗细（VariantLooks.gun）：只动长条的那几块（长 ≥ 宽、高的 2.5 倍），沿炮管方向从耳轴往前伸缩
        local gunScaled = nil
        if lkGun and (p.g == "Gun" or p.g == "Gun1" or p.g == "Gun2") then
          local sz = v3(p.s)
          if sz.Z >= 2.5 * math.max(sz.X, sz.Y) then
            local kl, kd = lkGun.len or 1, lkGun.dia or 1
            mp.Size = V(sz.X * kd, sz.Y * kd, sz.Z * kl)
            local c0 = v3o(p.c)
            gunScaled = V(c0.X, c0.Y, gpiv.Z + (c0.Z - gpiv.Z) * kl)
          end
        end
        -- 原模型里这块本来就没贴图（JLTV、M270 整车都是）：照原材质的颜色上色——Studio 导入时不一定把材质颜色带过来
        local okT, tid = pcall(function() return mp.TextureID end)   -- 不是 MeshPart 的没有这个属性
        local hasSA = mp:FindFirstChildOfClass("SurfaceAppearance") ~= nil
        if p.col and not hasSA and (not okT or (tid or "") == "") then
          mp.Color = Color3.fromRGB(p.col[1], p.col[2], p.col[3])
          mp.Material = p.a and Enum.Material.SmoothPlastic or matte(nil, mp.Color)   -- 12-27 哑光（见 matte）；透明的（玻璃）照旧
          if p.a then mp.Transparency = 1 - p.a end
        elseif p.k ~= "glass" and p.k ~= "cav" and mp.Transparency < 0.1 and mp.Material ~= MAT.Neon and mp.Material ~= MAT.Glass then
          mp.Material = PAINT   -- 有贴图的：导入器给的塑料换成哑光漆（颜色还是贴图的；自带粗糙度贴图的照它自己的）
        end
        local c = gunScaled or v3o(p.c)
        local grp, off, wi = "hull", CF(c), nil
        if p.g == "Turret" or (noMg and p.g == "Rws") then grp, off = "turret", CF(c - tpiv)
        elseif p.g == "Gun" then
          grp, off = "gun", CF(c - gpiv)
          if gRest then off = CFrame.Angles(-math.rad(gRest), 0, 0) * off end   -- 绕铰链压平（见上面 gRest）
        elseif p.g == "Gun1" or p.g == "Gun2" then   -- 双联炮单独拆出来的两根炮管（blveh.json split；BMPT）：跟着炮俯仰、各自后坐（View vehRecoil）
          grp, off, wi = "gun", CF(c - gpiv), (p.g == "Gun1") and 1 or 2
          nBarrels = math.max(nBarrels or 0, wi)
        elseif (p.g == "Agl1" or p.g == "Agl2") and d.agl and d.agl.piv then   -- BMPT 车头两具 AG-30M 的炮管、炮座（blveh.json）：绕各自的转轴转（View 的 agl 组）
          wi = (p.g == "Agl1") and 1 or 2
          grp, off = "agl", CF(c - d.agl.piv[wi])
          hasAgl = true
        elseif (p.g == "Las" or p.g == "LasH") and laspiv then   -- 炮塔顶的激光压制装置（99A，LasHead.lua）：底座转、机头俯仰
          grp, off = (p.g == "Las") and "las" or "lah", CF(c - ((p.g == "Las") and laspiv or lahpiv))
        elseif p.g == "Las" or p.g == "LasH" then grp, off = "turret", CF(c - tpiv)
        elseif p.g == "Rws" and rpiv then grp, off = "rws", CF(c - rpiv)
        elseif p.g == "RwsGun" and rgpiv then grp, off = "rwg", CF(c - rgpiv)
        elseif p.g == "Rws" or p.g == "RwsGun" then grp, off = "turret", CF(c - tpiv)   -- 元数据里没写转轴的车顶机枪：至少跟着炮塔转（原来落到车体上，转炮塔它不动；用户 11-29「机枪不会旋转」）
        elseif wix[p.g] then
          wi = wix[p.g]
          local w = wheels[wi]
          grp, off = "wheel", CF(c - V(w.x, w.r, w.z))
        end
        -- 支腿（爱国者，tools/models/legsplit.py，12-11 第七十六包）：横梁 Leg_A、千斤顶 Leg_J 各一块，绕铰链折起 / 放下（View 的 leg 组）。
        --   零件表里 off 是收起来的样子（行军：科技树、装甲查看器这些不认 leg 组的照 off 摆，看到的就是收起来的），
        --   第 5 项是放下时相对铰链的 CFrame、第 6 项是不是千斤顶
        local legLoc = nil
        if p.g == "Leg" and p.hp and p.lg and d.legs then
          local h = v3o(p.hp)
          legs = legs or {}
          legs[p.lg] = legs[p.lg] or { h = h, side = (h.X < 0) and -1 or 1 }
          grp, wi, legLoc = "leg", p.lg, CF(c - h)
        end
        off = off * TURN   -- 绕这块自己的中心补回导入时转掉的半圈
        if p.fl then off = off * TURN end   -- 借另一边车轮网格的（VehArt.lua）：再转半圈，外面还朝外
        if legLoc then
          legLoc = legLoc * TURN
          off = VD.legCF(d, legs[wi].h, legs[wi].side, 0, p.lk == "j") * legLoc
        end
        mp.CFrame = off
        -- 从原车挖出来的内腔（tools/models/carve.py，用户 11-23「在原车内部雕刻出来内饰」）：k = cav 内壁（平时藏着，坐进车里 Interior 显示）、
        --   glass 车窗玻璃（透明：车里看出去、车外看进来）、inside 原模型自带的简易内饰（坐进车里时藏起来，换成真内饰）
        if p.k == "cav" then
          if p.col then mp.Color = Color3.fromRGB(p.col[1], p.col[2], p.col[3]) end
          mp.Material = (p.m and Enum.Material[p.m]) or MAT.SmoothPlastic
          mp.CastShadow = false
          mp.Transparency = 1
          table.insert(carve.cav, mp)
        elseif p.k == "glass" then
          mp.Transparency = math.max(mp.Transparency, 1 - (p.a or 0.35))
          mp.CastShadow = false
          table.insert(carve.glass, mp)
        elseif p.k == "inside" then
          table.insert(carve.inside, mp)
        elseif p.k == "radar" then   -- 原模型拆出来的搜索雷达天线（铠甲-S1，blveh.json 的 label Radar）：View.lua 让带 Radar 的块一直转
          mp:SetAttribute("Radar", true)
          -- 12-02：天线的转轴不在这一块的中心的（红旗-17、猎豹：天线面板在桅杆的一侧，绕自己的中心转就成了原地打转、离了桅杆）——
          --   元数据 ax = 转轴相对这块中心的偏移（blveh.json spinAxis），换到这一块自己的坐标里（导入时转掉的半圈）给 View 用
          if p.ax then mp:SetAttribute("RadarAx", TURN:Inverse():VectorToWorldSpace(v3(p.ax))) end
        end
        mp.Parent = m
        table.insert(parts, { mp, grp, off, wi, legLoc, legLoc and p.lk == "j" or nil })
        if p.mk and p.mi then   -- 打掉以后要藏起来的弹（View 照车模属性 Sf / Af）
          ammoVis = ammoVis or {}
          ammoVis[p.mk] = ammoVis[p.mk] or {}
          ammoVis[p.mk][p.mi] = ammoVis[p.mk][p.mi] or {}
          table.insert(ammoVis[p.mk][p.mi], mp)
        end
        if p.k == "erag" then
          eraG[p.eg] = eraG[p.eg] or { parts = {} }
          table.insert(eraG[p.eg].parts, mp)
        end
      end
    end
    -- 一块砖的网格（可能两三种材质各一块）克隆出来摆好：返回 { { 零件, 组, 相对位置 }… }（接进零件表，View 以后照样跟着车体 / 炮塔摆）
    eraSpawn = function(ek)
      local out = {}
      for _, t in ipairs(eraT[ek] or {}) do
        t.src = t.src or folder:FindFirstChild(t.nm)
        if t.src then
          local mp = Tint.fix(t.src:Clone(), t.src)
          mp.Anchored, mp.CanCollide, mp.CanQuery, mp.CanTouch = true, false, false, false
          mp.Size = v3(t.p.s)
          local c = v3o(t.p.c)
          local grp, off = "hull", CF(c)
          if t.p.g == "Turret" then grp, off = "turret", CF(c - tpiv) end
          off = off * TURN
          mp.CFrame = off
          mp.Parent = m
          table.insert(out, { mp, grp, off })
        end
      end
      return out
    end
    -- 原模型没有机枪的（悍马 M998 软篷）：篷顶上补一挺零件拼的 M2——座圈、枪盾、枪架跟着炮塔转，枪身跟着俯仰，
    --   枪口正好在服务器算的炮口上（耳轴前 d.gun.len；用户：很多载具的机枪塔没法旋转、开火位置要对）
    if info.mg == "m2" then
      local GM, BL, OD = RGB(46, 48, 46), RGB(28, 29, 28), RGB(74, 80, 58)
      local gy = (gpiv - tpiv).Y   -- 枪架高
      tur(V(0.3, 3.0, 3.0), CF(0, 0.15, 0) * UPRIGHT, C.dark, MAT.Metal, CYL)   -- 座圈
      for sx = -1, 1, 2 do   -- 正面枪盾：左右两块，中间留出枪管的缝
        tur(V(1.05, 1.25, 0.12), CF(sx * 0.66, 0.95, -1.3), C.base)
        tur(V(0.12, 1.1, 0.8), CF(sx * 1.22, 0.9, -0.95) * CFrame.Angles(0, sx * 0.45, 0), C.base)   -- 侧翼
      end
      tur(V(0.24, gy, 0.24), CF(0, gy / 2, 0.1), GM)   -- 枪架立柱
      gun(V(0.5, 0.58, 1.7), CF(0, 0.1, 0.1), GM)   -- 机匣
      gun(V(0.14, 0.36, 0.26), CF(0, 0.05, 1.05), BL)   -- 握把
      tube(gun, 0, 0.12, -0.75, -1.85, 0.3, BL)   -- 散热套筒
      tube(gun, 0, 0.12, -1.85, -d.gun.len, 0.17, BL)   -- 枪管
      gun(V(0.4, 0.5, 0.78), CF(-0.48, -0.06, 0.05), OD)   -- 弹箱（M2 从左边供弹）
    end
    -- 原模型上没有机枪（或者去掉了）的坦克：元数据的 rws.mk——在座圈上拼一个遥控武器站（tools/models/vehrws.py）
    if info.rws and info.rws.mk and rpiv and rgpiv then
      if info.rws.mk == "manual" then manualMg(rgpiv - rpiv, info.rws.muz or 2.45) else rwsMg(rgpiv - rpiv, info.rws.muz or 2.45) end
    elseif lkManual and rpiv and rgpiv then   -- 早期型没有 CROWS（M1A2、SEP）：车长舱口一挺手动 M2
      manualMg(rgpiv - rpiv, (info.rws and info.rws.muz) or 2.45)
    end
    -- 补的小件（VariantLooks.add）：红外探照灯、激光测距机、侧裙板、导弹发射筒……按组跟着炮塔、炮、车体
    if LK and LK.add then
      for _, a in ipairs(LK.add) do
        local at, sz = v3o(a.at), v3(a.s)
        local col = (a.col == "dark" and C.dark) or (type(a.col) == "table" and RGB(a.col[1], a.col[2], a.col[3])) or C.base
        local mat = (a.mat and MAT[a.mat]) or MAT.Metal
        local shape, rot = nil, CFrame.new()
        if a.shape == "cylz" then shape, rot = CYL, ALONG_Z elseif a.shape == "cyly" then shape, rot = CYL, UPRIGHT end
        local g = a.g or "hull"
        local base = (g == "turret" and (at - tpiv)) or (g == "gun" and (at - gpiv)) or at
        local bp = add(g, sz, CF(base) * rot, col, mat, shape)
        if a.mat == "Glass" then bp.Transparency = 0.25 end
      end
    end
    -- 整车色调（VariantLooks.tint）：贴图乘一个颜色（机库里自己选了涂装的，View.lua 随后照涂装再乘一遍）
    if LK and LK.tint then
      local tc = RGB(LK.tint[1], LK.tint[2], LK.tint[3])
      for _, it in ipairs(parts) do
        local sa = it[1]:FindFirstChildOfClass("SurfaceAppearance")
        if sa and not it[1]:GetAttribute("KitNat") then
          local k = it[1]:GetAttribute("KitTint")
          pcall(function() sa.Color = k and Color3.new(k.R * tc.R, k.G * tc.G, k.B * tc.B) or tc end)
        end
      end
    end
    -- 火箭炮打过的管口（M270，12-11 第七十六包）：原模型的管口露着火箭头、和管子是同一块网格（藏不掉）——每个管口备一块黑的短圆柱
    --   （罩住火箭头：比管子外径小一点、从弹头尖往后 0.31 格），平时透明；View 照车模属性 Tf（打了几个管子）把前 Tf 个显出来，换完发射箱再藏回去
    local tubeCaps = nil
    if d.mlrs and d.mlrs.tubes and d.gun then
      tubeCaps = {}
      for i, tp in ipairs(d.mlrs.tubes) do
        local cp = Instance.new("Part")
        cp.Name = "TubeCap" .. i
        cp.Shape = Enum.PartType.Cylinder
        cp.Size = V(0.33, 1.18, 1.18)   -- 圆柱的轴是 X：长 0.33、直径 1.18（管子外径 1.24）
        cp.Color = RGB(17, 16, 15)
        cp.Material = MAT.SmoothPlastic
        cp.Anchored, cp.CanCollide, cp.CanQuery, cp.CanTouch = true, false, false, false
        cp.CastShadow = false
        cp.Transparency = 1
        local off = CF(tp.X, tp.Y, tp.Z + 0.145) * CFrame.Angles(0, math.rad(90), 0)   -- 型号表的管口 = 弹头尖（俯仰轴系）；X 轴转到 −Z
        cp.CFrame = off
        cp.Parent = m
        table.insert(parts, { cp, "gun", off })
        tubeCaps[i] = cp
      end
    end
    extra = { imported = ikey, tpiv = tpiv, gpiv = gpiv - tpiv, travel = (d.arch == "tracked") and 0.12 or d.travel, nBarrels = nBarrels, agl = hasAgl, legs = legs, tubeCaps = tubeCaps, ammoVis = ammoVis,
      rpiv = rpiv and (rpiv - tpiv) or nil, rgpiv = (rpiv and rgpiv) and (rgpiv - rpiv) or nil, laspiv = laspiv and (laspiv - tpiv) or nil, lahpiv = laspiv and (lahpiv - laspiv) or nil, carve = (#carve.cav > 0) and carve or nil }
  end

  if not ikey then
  -- 零件拼的：炮塔、炮按型号表原来的转轴摆（VehDefs 的转轴照原模型改过，给导入了原模型的用；服务器的炮口照原模型，差一两格）
  extra.tpiv, extra.gpiv = d.turret and d.turret.pivot0, d.gun and d.gun.pivot0
  ---------------------------------------------------------------- 行走部分

  if d.arch == "tracked" then
    local R = d.rw
    local tw = math.max(1.2, W * 0.16)   -- 履带宽
    local spacing = (R.z1 - R.z0) / (R.n - 1)
    for s = -1, 1, 2 do
      local x = s * R.x
      for i = 1, R.n do
        local z = R.z0 + (i - 1) * spacing
        local wi = #wheels + 1
        wheels[wi] = { x = x, z = z, r = R.r, side = s, dy = 0, vy = 0, spin = 0, steer = false }
        add("wheel", V(tw * 0.8, R.r * 2, R.r * 2), CF(), RUBBER, MAT.SmoothPlastic, CYL, wi)
        add("wheel", V(tw * 0.84, R.r * 1.2, R.r * 1.2), CF(), C.dark, MAT.Metal, CYL, wi)
        add("wheel", V(tw * 0.86, R.r * 1.5, 0.25), CF(), STEEL, MAT.Metal, nil, wi)   -- 辐条（看得出在转）
        add("seg", V(tw, 0.32, spacing * 1.04), CF(x, 0.16, z), TRACK, MAT.DiamondPlate, nil, wi)   -- 下面这一段履带跟着轮
      end
      -- 上面一段履带、主动轮（前）、诱导轮（后）、前后斜着的两段
      local ytop = R.r * 2 + 0.18
      local zf, zb = R.z0 - R.r * 1.35, R.z1 + R.r * 1.25
      hull(V(tw, 0.32, R.z1 - R.z0 + R.r * 1.6), CF(x, ytop, (R.z0 + R.z1) / 2), TRACK, MAT.DiamondPlate)
      hull(V(tw * 0.9, R.r * 1.7, R.r * 1.7), CF(x, R.r * 1.35, zf), STEEL, MAT.Metal, CYL)
      hull(V(tw * 0.9, R.r * 1.6, R.r * 1.6), CF(x, R.r * 1.3, zb), STEEL, MAT.Metal, CYL)
      for _, e in ipairs({ { R.z0, zf, -1 }, { R.z1, zb, 1 } }) do
        local a = V(x, 0.2, e[1] + e[3] * R.r * 0.3)
        local b = V(x, ytop, e[2] + e[3] * R.r * 0.2)
        local mid, len = (a + b) / 2, (b - a).Magnitude
        hull(V(tw, 0.32, len), CFrame.lookAt(mid, b), TRACK, MAT.DiamondPlate)
      end
      if d.skirt then   -- 侧裙板：盖住负重轮上半截
        hull(V(0.3, R.r * 1.25, R.z1 - R.z0 + R.r * 2.4), CF(s * (W / 2 - 0.15), R.r * 1.75, (R.z0 + R.z1) / 2 - R.r * 0.3), C.base, MAT.Metal)
        blotches(hull, s * (W / 2), R.r * 1.75, (R.z0 + R.z1) / 2, R.z1 - R.z0, R.r, "x", 3)
      end
    end
  else
    local wx, wr, ww = d.wx, d.wr, d.ww
    for ai, z in ipairs(d.axles) do
      for s = -1, 1, 2 do
        local wi = #wheels + 1
        wheels[wi] = { x = s * wx, z = z, r = wr, side = s, dy = 0, vy = 0, spin = 0, steer = ai <= (d.steer or 1) }
        add("wheel", V(ww, wr * 2, wr * 2), CF(), RUBBER, MAT.SmoothPlastic, CYL, wi)
        add("wheel", V(ww + 0.06, wr * 1.1, wr * 1.1), CF(), C.dark, MAT.Metal, CYL, wi)
        add("wheel", V(ww + 0.1, wr * 0.45, wr * 0.45), CF(), STEEL, MAT.Metal, CYL, wi)
        add("wheel", V(ww + 0.08, wr * 1.6, 0.22), CF(), RUBBER, MAT.SmoothPlastic, nil, wi)   -- 胎面花纹（看得出在转）
        -- 挡泥板（跟车体）
        hull(V(ww + 0.5, 0.25, wr * 2.3), CF(s * wx, wr * 2 + 0.55, z), C.dark, MAT.Metal)
      end
    end
  end

  ---------------------------------------------------------------- 车体

  if d.arch == "tracked" then
    local tw = math.max(1.2, W * 0.16)
    local inner = W - 2 * tw - 0.3
    hull(V(inner, hh - clear - 0.7, L * 0.94), CF(0, clear + (hh - clear - 0.7) / 2, 0), C.base)   -- 下车体
    hull(V(W, 0.75, L * 0.9), CF(0, hh - 0.375, L * 0.03), C.base)   -- 上车体（翼子板一直伸到履带上面）
    -- 首上（斜面朝前上）、首下（斜面朝前下）
    hull(V(W * 0.96, 1.5, 3.2), CF(0, hh - 0.75 - 0.75 + 0.75, -L / 2 + 1.0), C.base, MAT.Metal, "wedge")
    hull(V(inner, hh - clear - 1.2, 2.0), CF(0, clear + (hh - clear - 1.2) / 2, -L / 2 + 0.2) * CFrame.Angles(0, 0, math.pi), C.dark, MAT.Metal, "wedge")
    -- 发动机舱：散热格栅、排气口
    for i = 0, 3 do hull(V(W * 0.62, 0.12, 0.5), CF(0, hh + 0.06, L * 0.18 + i * 1.1), C.dark, MAT.DiamondPlate) end
    hull(V(W * 0.7, 0.9, 0.35), CF(0, hh - 0.9, L / 2 - 0.1), C.dark)
    hull(V(1.2, 0.5, 0.4), CF(W * 0.28, hh - 0.6, L / 2 + 0.1), RGB(36, 36, 36))
    -- 车灯、牵引钩、工具箱
    for s = -1, 1, 2 do
      hull(V(0.5, 0.35, 0.3), CF(s * W * 0.36, hh - 0.5, -L / 2 + 0.3), RGB(220, 220, 200), MAT.Glass)
      hull(V(0.5, 0.5, 0.6), CF(s * W * 0.22, clear + 0.5, -L / 2 - 0.1), STEEL)
      hull(V(0.9, 0.7, 3.2), CF(s * (W / 2 - 0.5), hh + 0.35, L * 0.22), C.dark)
    end
    if d.era then   -- 首上的反应装甲块
      for i = -3, 3 do
        for j = 0, 1 do hull(V(0.95, 0.35, 0.9), CF(i * 1.05, hh - 0.35 + j * 0.15, -L / 2 + 1.9 + j * 1.0), C.light, MAT.Metal) end
      end
    end
    if d.plow then   -- 扫雷犁
      hull(V(W * 0.92, 1.4, 0.4), CF(0, 0.9, -L / 2 - 1.6) * CFrame.Angles(math.rad(-25), 0, 0), STEEL, MAT.DiamondPlate)
      for i = -3, 3 do hull(V(0.28, 1.0, 1.2), CF(i * 1.3, 0.45, -L / 2 - 2.1), STEEL) end
    end
    if d.boat then   -- 两栖车：前面的防浪板
      hull(V(W * 0.9, 1.8, 0.3), CF(0, hh - 0.3, -L / 2 - 0.3) * CFrame.Angles(math.rad(35), 0, 0), C.dark)
    end
    if d.cab then   -- M270：前面的驾驶室
      hull(V(W * 0.86, 2.6, 5.6), CF(0, hh + 1.3, -L / 2 + 3.2), C.base)
      hull(V(W * 0.8, 1.0, 0.1), CF(0, hh + 1.9, -L / 2 + 0.38), GLASS, MAT.Glass)
    end
    blotches(hull, 0, hh + 0.01, 0, W * 0.8, L * 0.6, "y", 4)
  else
    local bw = W * 0.9
    if d.light then   -- 悍马、JLTV：低车身 + 发动机罩 + 乘员舱
      hull(V(bw, hh * 0.38, L * 0.96), CF(0, clear + hh * 0.19 + 0.3, 0), C.base)
      hull(V(bw * 0.96, 1.2, L * 0.36), CF(0, clear + hh * 0.38 + 0.9, -L * 0.3), C.base, MAT.Metal, "wedge")
      hull(V(bw, hh * 0.42, L * 0.56), CF(0, clear + hh * 0.38 + hh * 0.21 + 0.3, L * 0.14), C.base)
      for s = -1, 1, 2 do
        hull(V(0.08, hh * 0.24, L * 0.36), CF(s * (bw / 2 + 0.02), clear + hh * 0.66, L * 0.12), GLASS, MAT.Glass)
      end
      hull(V(bw * 0.86, hh * 0.24, 0.1), CF(0, clear + hh * 0.66, -L * 0.15), GLASS, MAT.Glass)
    elseif d.truck then   -- 卡车底盘：驾驶室在前、后面平板上装家伙
      hull(V(bw, 0.9, L * 0.96), CF(0, clear + 0.45, 0), C.dark)
      hull(V(bw, 3.4, 5.4), CF(0, clear + 0.9 + 1.7, -L / 2 + 2.8), C.base)
      hull(V(bw * 0.9, 1.2, 0.1), CF(0, clear + 3.0, -L / 2 + 0.06), GLASS, MAT.Glass)
      hull(V(bw, 0.5, L - 6), CF(0, hh - 0.25, 3.0), C.base)
      for s = -1, 1, 2 do hull(V(0.6, 0.35, 0.25), CF(s * bw * 0.36, clear + 1.4, -L / 2 + 0.05), RGB(220, 220, 200), MAT.Glass) end
    else   -- 装甲车：车身 + 前面的斜板 + 车顶
      hull(V(bw, hh - clear - 0.9, L * 0.94), CF(0, clear + (hh - clear - 0.9) / 2, 0.2), C.base)
      hull(V(bw, 1.8, 3.4), CF(0, hh - 0.9 - 0.9 + 0.9, -L / 2 + 1.5), C.base, MAT.Metal, "wedge")
      hull(V(bw, hh - clear - 2.6, 1.6), CF(0, clear + (hh - clear - 2.6) / 2, -L / 2 + 0.7) * CFrame.Angles(0, 0, math.pi), C.dark, MAT.Metal, "wedge")
      hull(V(bw * 0.96, 0.9, L * 0.78), CF(0, hh - 0.45, L * 0.08), C.base)
      hull(V(bw * 0.5, hh - clear - 1.4, 0.3), CF(0, clear + (hh - clear - 1.4) / 2 + 0.3, L / 2 + 0.05), C.dark)   -- 后门
      for s = -1, 1, 2 do
        hull(V(0.5, 0.3, 0.25), CF(s * bw * 0.34, hh - 1.4, -L / 2 + 0.25), RGB(220, 220, 200), MAT.Glass)
        hull(V(0.9, 0.8, 3.0), CF(s * (bw / 2 + 0.2), hh - 1.3, L * 0.2), C.dark)
      end
      if d.boat then hull(V(bw, 1.6, 0.3), CF(0, hh - 0.6, -L / 2 - 0.4) * CFrame.Angles(math.rad(35), 0, 0), C.dark) end
    end
    blotches(hull, 0, hh + 0.01, 0, bw * 0.7, L * 0.5, "y", 3)
  end

  ---------------------------------------------------------------- 炮塔（坐标系：转轴在原点，−Z 朝前）

  local T = d.turret
  local s = T.size
  local st = T.style
  if st == "wedge" or st == "round" or st == "abrams" then
    if st == "round" then
      tur(V(s.Y, s.X * 0.95, s.X * 0.95), CF(0, s.Y / 2, s.Z * 0.02) * UPRIGHT, C.base, MAT.Metal, CYL)
    else
      tur(V(s.X * 0.86, s.Y, s.Z * 0.66), CF(0, s.Y / 2, s.Z * 0.1), C.base)
    end
    -- 前面两块斜的（楔形装甲 / 反应装甲）
    for sx = -1, 1, 2 do
      local blk = tur(V(s.X * 0.36, s.Y * 0.92, s.Z * 0.42), CF(sx * s.X * 0.24, s.Y * 0.47, -s.Z * 0.33) * CFrame.Angles(0, sx * math.rad(st == "abrams" and 12 or 26), 0),
        (d.era and C.light) or C.base)
      if d.era then
        for i = 0, 2 do tur(V(s.X * 0.37, 0.12, 0.9), CF(sx * s.X * 0.24, s.Y * 0.95, -s.Z * 0.2 - i * 1.0), C.dark, MAT.SmoothPlastic) end
      end
    end
    if T.bustle then tur(V(s.X * 0.72, s.Y * 0.78, T.bustle), CF(0, s.Y * 0.45, s.Z / 2 + T.bustle / 2 - 0.4), C.base) end
    -- 舱盖、观瞄、天线
    tur(V(0.25, 1.4, 1.4), CF(d.cupola and d.cupola.X or 1.4, s.Y + 0.12, d.cupola and d.cupola.Z or 0.2) * UPRIGHT, C.dark, MAT.Metal, CYL)
    tur(V(0.25, 1.2, 1.2), CF(-1.2, s.Y + 0.12, 0.6) * UPRIGHT, C.dark, MAT.Metal, CYL)
    tur(V(0.9, 0.8, 1.1), CF(d.sight.X, s.Y + 0.4, d.sight.Z), C.dark)   -- 炮长镜
    tur(V(0.15, 0.15, 1.4), CF(d.sight.X, s.Y + 0.4, d.sight.Z - 0.6) * CFrame.Angles(0, 0, 0), GLASS, MAT.Glass)
    if d.citv then tur(V(1.0, 1.2, 1.0), CF(d.citv.X, s.Y + 0.6, d.citv.Z), C.dark) end
    if not d.rws and not d.noRoofMg then   -- 车长机枪（有遥控武器站的换成会转的，下面拼；99A 车顶不放机枪）
      tur(V(0.6, 0.6, 1.4), CF((d.cupola and d.cupola.X or 1.4), s.Y + 0.6, (d.cupola and d.cupola.Z or 0.2) - 0.6), RGB(40, 42, 44))
    end
    for sx = -1, 1, 2 do tur(V(0.1, 7, 0.1), CF(sx * s.X * 0.32, s.Y + 3.5, s.Z * 0.42), RGB(30, 30, 30), MAT.Metal, CYL) end
    blotches(tur, 0, s.Y + 0.01, 0, s.X * 0.6, s.Z * 0.6, "y", 3)
  elseif st == "ifv" then
    tur(V(s.X, s.Y, s.Z * 0.8), CF(0, s.Y / 2, s.Z * 0.1), C.base)
    tur(V(s.X * 0.9, s.Y * 0.9, s.Z * 0.3), CF(0, s.Y * 0.45, -s.Z * 0.45), C.base, MAT.Metal, "wedge")
    tur(V(0.8, 0.7, 0.9), CF(d.sight.X, s.Y + 0.35, d.sight.Z), C.dark)
    tur(V(0.25, 1.1, 1.1), CF(0.9, s.Y + 0.12, 0.6) * UPRIGHT, C.dark, MAT.Metal, CYL)
    if T.tow then tur(V(1.2, 1.4, 3.0), CF(s.X / 2 + 0.6, s.Y * 0.6, 0.4), C.dark) end   -- 布雷德利的陶式发射箱
    if T.pods then
      for sx = -1, 1, 2 do tur(V(1.0, 1.4, 2.4), CF(sx * (s.X / 2 + 0.55), s.Y * 0.6, 0.2), C.dark) end
    end
    tur(V(0.1, 6, 0.1), CF(-s.X * 0.35, s.Y + 3, s.Z * 0.4), RGB(30, 30, 30), MAT.Metal, CYL)
  elseif st == "rws" or st == "ring" then
    if st == "ring" then
      tur(V(0.4, s.X, s.X), CF(0, 0.2, 0) * UPRIGHT, C.dark, MAT.Metal, CYL)
      tur(V(1.8, 1.2, 0.15), CF(0, 1.0, -0.9), C.base)   -- 枪盾
      for sx = -1, 1, 2 do tur(V(0.15, 1.0, 1.0), CF(sx * 0.95, 0.9, -0.5) * CFrame.Angles(0, sx * 0.5, 0), C.base) end
    else
      tur(V(1.3, 0.7, 1.3), CF(0, 0.35, 0), C.dark)
      tur(V(0.7, 0.6, 0.7), CF(0.75, 1.0, -0.2), C.dark)   -- 光电
    end
  elseif st == "spaag" then
    tur(V(s.X * 0.7, s.Y, s.Z), CF(0, s.Y / 2, 0), C.base)
    tur(V(s.X * 0.66, s.Y * 0.7, s.Z * 0.3), CF(0, s.Y * 0.35, -s.Z * 0.55), C.base, MAT.Metal, "wedge")
    -- 后上方的搜索雷达（一直转：标记 Radar）、前面的跟踪雷达
    local rd = tur(V(0.25, 3.4, 1.4), CF(0, s.Y + 1.6, s.Z * 0.3), STEEL, MAT.Metal)
    rd:SetAttribute("Radar", true)
    tur(V(0.3, 0.3, 1.4), CF(0, s.Y + 0.7, s.Z * 0.3), STEEL, MAT.Metal, CYL)
    tur(V(0.6, 1.1, 1.1), CF(0, s.Y + 0.5, -s.Z * 0.3) * ALONG_Z, C.dark, MAT.Metal, CYL)
  elseif st == "vulcan" then
    tur(V(s.X, s.Y * 0.7, s.Z), CF(0, s.Y * 0.35, 0), C.base)
    if T.dome then   -- C-RAM：白色雷达罩
      tur(V(1.8, 1.8, 1.8), CF(0, s.Y + 0.6, 0.8), RGB(230, 230, 225), MAT.SmoothPlastic, BALL)
      tur(V(1.0, 1.8, 1.8), CF(0, s.Y - 0.1, 0.8) * UPRIGHT, RGB(230, 230, 225), MAT.SmoothPlastic, CYL)
    elseif T.radar then
      local rd = tur(V(0.2, 2.4, 1.2), CF(0, s.Y + 1.2, s.Z * 0.35), STEEL)
      rd:SetAttribute("Radar", true)
    else
      tur(V(1.2, 1.0, 0.8), CF(s.X * 0.35, s.Y * 0.85, s.Z * 0.2), C.dark)   -- 测距雷达
    end
  elseif st == "sph" then
    tur(V(s.X, s.Y, s.Z), CF(0, s.Y / 2, 0), C.base)
    tur(V(s.X * 0.96, s.Y * 0.5, 1.6), CF(0, s.Y * 0.75, -s.Z / 2 - 0.4), C.base, MAT.Metal, "wedge")
    for sx = -1, 1, 2 do tur(V(0.1, s.Y * 0.6, 2.2), CF(sx * (s.X / 2 + 0.03), s.Y * 0.45, 0.6), C.dark) end   -- 侧门
    tur(V(0.25, 1.4, 1.4), CF(s.X * 0.28, s.Y + 0.12, s.Z * 0.15) * UPRIGHT, C.dark, MAT.Metal, CYL)
    tur(V(0.6, 0.6, 1.4), CF(s.X * 0.28, s.Y + 0.6, s.Z * 0.15 - 0.6), RGB(40, 42, 44))
    blotches(tur, 0, s.Y + 0.01, 0, s.X * 0.6, s.Z * 0.6, "y", 3)
  elseif st == "launcher" then
    tur(V(s.X * 0.8, 0.8, s.Z * 0.5), CF(0, 0.4, 0), C.dark)
  end

  ---------------------------------------------------------------- 炮（坐标系：耳轴在原点，−Z 朝前，跟着俯仰）

  local Gd = setmetatable({ len = d.gun.len0 or d.gun.len, pivot = d.gun.pivot0 or d.gun.pivot }, { __index = d.gun })   -- 炮管长、耳轴也照型号表原来的
  if st == "launcher" then   -- 发射箱整个跟着起竖：前端一格格的管口
    gun(V(s.X, s.Y, s.Z), CF(0, s.Y / 2 + 0.4, 0), C.base)
    local nx, ny = 3, 2
    for i = 0, nx - 1 do
      for j = 0, ny - 1 do
        gun(V(s.X / nx * 0.8, s.Y / ny * 0.8, 0.1), CF((i - (nx - 1) / 2) * s.X / nx, 0.4 + (j + 0.5) * s.Y / ny, -s.Z / 2 - 0.02), RGB(26, 26, 28))
      end
    end
  elseif Gd.len > 0 then
    if st ~= "rws" and st ~= "ring" then gun(V(math.min(s.X * 0.4, 3.0), Gd.cal * 3.6 + 0.6, 1.6), CF(0, 0, -0.4), C.base) end   -- 防盾
    if Gd.gatling then
      for k = 0, 5 do
        local a = k * math.pi / 3
        tube(gun, math.cos(a) * Gd.cal * 0.55, math.sin(a) * Gd.cal * 0.55, -0.6, -Gd.len, Gd.cal * 0.32, RGB(40, 40, 42))
      end
      tube(gun, 0, 0, -0.6, -1.6, Gd.cal * 1.7, RGB(50, 50, 52))
    elseif T.twin then   -- 双管高炮：炮塔两侧各一门（零件标上第几门：开火时左右各自后坐，同 VehDefs gun.barrels 的左右交替）
      for sx = -1, 1, 2 do
        local bi = (sx < 0) and 1 or 2
        local function gunB(size, off, color, mat, shape) return add("gun", size, off, color or C.base, mat or MAT.Metal, shape, bi) end
        gunB(V(1.1, 1.3, 3.0), CF(sx * T.twin / 2, 0, -0.6), C.dark)
        tube(gunB, sx * T.twin / 2, 0, -2.0, -Gd.len, Gd.cal, RGB(46, 48, 50))
        tube(gunB, sx * T.twin / 2, 0, -Gd.len + 0.6, -Gd.len, Gd.cal * 1.6, RGB(46, 48, 50))
      end
      extra.nBarrels = 2
    else
      tube(gun, 0, 0, -0.6, -Gd.len, Gd.cal, (Gd.cal >= 0.3) and C.base:Lerp(RGB(52, 54, 52), 0.25) or RGB(52, 54, 52))   -- 坦克炮管和车身同一道漆，机关炮管是裸钢
      tube(gun, 0, 0, -0.9, -Gd.len * 0.5, Gd.cal * 1.18, C.base)   -- 热护套
      if Gd.fume then tube(gun, 0, 0, -Gd.len * 0.42, -Gd.len * 0.55, Gd.cal * 1.7, C.base) end
      if Gd.brake then gun(V(Gd.cal * 2.4, Gd.cal * 1.5, Gd.cal * 2.8), CF(0, 0, -Gd.len), RGB(48, 50, 50)) end
    end
    if d.coax then   -- 并列机枪口
      local c = d.coax - Gd.pivot
      tube(gun, c.X, c.Y, -0.2, -1.4, 0.2, RGB(30, 30, 30))
    end
  end

  ---------------------------------------------------------------- 烟幕弹发射筒（和 VehDefs.smokeTubes 一样的位置、朝向）

  local S = d.smoke
  if S then
    for _, b in ipairs(S.banks) do
      local fn = b.hull and hull or tur
      local frame = b.hull and (CF(0, hh, 0) * CF(b.at)) or CF(b.at)
      fn(V(1.1, 0.5, 0.9), frame * CF(0, -0.3, 0.1), C.dark)   -- 发射架
      for i = 1, S.n do
        local fan = (S.n > 1) and ((i - 1) / (S.n - 1) - 0.5) or 0
        local yaw2 = math.rad(b.yaw + fan * 40 * (b.yaw >= 0 and 1 or -1))
        local cf = frame * CF(fan * 0.9, (i % 2) * 0.35, 0) * CFrame.Angles(0, -yaw2, 0) * CFrame.Angles(math.rad(35), 0, 0)
        fn(V(0.85, 0.34, 0.34), cf * CF(0, 0, -0.3) * ALONG_Z, RGB(54, 58, 50), MAT.Metal, CYL)
        fn(V(0.05, 0.26, 0.26), cf * CF(0, 0, -0.74) * ALONG_Z, RGB(20, 20, 20), MAT.SmoothPlastic, CYL)   -- 管口
      end
    end
  end

  -- 零件拼的坦克（M10；还有没导入原模型时的退路）：车长位上拼一个会转的遥控武器站（VehDefs 给的 d.rws）
  if d.rws and d.rws.gun then
    rwsMg(d.rws.gun, d.rws.len or 2.45)
    extra.rpiv, extra.rgpiv = d.rws.pivot, d.rws.gun
  end
  end   -- 零件拼的（没有原模型时）

  -- 扬尘：后轮那里两个隐形发射点
  local dust = {}
  for _, s2 in ipairs({ -1, 1 }) do
    local p = hull(V(0.2, 0.2, 0.2), CF(s2 * W * 0.4, 0.4, L * 0.45), C.base)
    p.Transparency = 1
    local pe = Instance.new("ParticleEmitter")
    pe.Texture = "rbxasset://textures/particles/smoke_main.dds"
    pe.Rate = 0
    -- 尘柱：一团团往后、往上慢慢胀开、飘好几秒（Arma 里车后那一长条黄土），颜色和浓淡按脚下的地面在 View.lua 里换
    pe.Lifetime = NumberRange.new(2.6, 5.2)
    pe.Speed = NumberRange.new(3, 8)
    pe.SpreadAngle = Vector2.new(40, 25)
    pe.Acceleration = V(0, 1.6, 0)
    pe.Drag = 0.9
    pe.Rotation = NumberRange.new(0, 360)
    pe.RotSpeed = NumberRange.new(-12, 12)
    pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 3), NumberSequenceKeypoint.new(0.35, 10), NumberSequenceKeypoint.new(1, 19) })
    pe.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(0.4, 0.62), NumberSequenceKeypoint.new(1, 1) })
    pe.Color = ColorSequence.new(RGB(170, 146, 110))
    pe.EmissionDirection = Enum.NormalId.Back
    pe.LightInfluence = 1
    pe.Parent = p
    table.insert(dust, pe)
  end

  -- 排气（用户 11-20：载具照 UE5 的水平升级）：车尾两侧两个排气口——柴油机加油门、换挡那一下喷一股浓黑烟，怠速淡淡一缕；
  --   燃气轮机（M1 系列、T-80 系列：VehDefs 的 turbine）是淡灰的热气。浓淡在 View.lua 按油门 / 加速度调
  --   （原来写死 m1a1 / m1a2：拆出来的 M1、IPM1、M1A1 HC、M1A2 / SEP / SEPv3 照样是燃气轮机，同 Drive.lua 的发动机声）
  --   12-27 第一百零四包：排气口按真车的位置（VehFx.lua 的 EX 表：T-72 左翼子板、T-80 / M1 车尾正中、BMP / 布雷德利车头右侧……），
  --     原来每辆车都是车尾左右各一个
  local exhaust = {}
  local turbine = d.turbine == true
  for _, ex in ipairs(VehFx.exhaustOf(d)) do
    local p = hull(V(0.2, 0.2, 0.2), ex.cf, C.base)
    p.Transparency = 1
    local pe = Instance.new("ParticleEmitter")
    pe.Texture = "rbxasset://textures/particles/smoke_main.dds"
    pe.Rate = 0
    pe.Lifetime = NumberRange.new(1.1, 2.4)
    pe.Speed = NumberRange.new(2.5, 5)
    pe.SpreadAngle = Vector2.new(18, 18)
    pe.Acceleration = V(0, 3.2, 0)
    pe.Drag = 1.2
    pe.Rotation = NumberRange.new(0, 360)
    pe.RotSpeed = NumberRange.new(-25, 25)
    pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.8), NumberSequenceKeypoint.new(0.3, 2.6), NumberSequenceKeypoint.new(1, 6.5) })
    pe.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, turbine and 0.82 or 0.45), NumberSequenceKeypoint.new(0.5, turbine and 0.9 or 0.7),
      NumberSequenceKeypoint.new(1, 1) })
    pe.Color = ColorSequence.new(turbine and RGB(150, 150, 146) or RGB(34, 33, 31))
    pe.EmissionDirection = ex.dir
    pcall(function() pe.WindAffectsDrag = true end)
    pe.LightInfluence = 1
    pe.Parent = p
    table.insert(exhaust, pe)
  end

  -- 被毁后的火、黑烟（平时关着）
  local fireP = hull(V(0.2, 0.2, 0.2), CF(0, hh + 0.5, 0), C.base)
  fireP.Transparency = 1
  local fire = Instance.new("ParticleEmitter")
  fire.Texture = "rbxasset://textures/particles/fire_main.dds"
  fire.Rate = 0
  fire.Lifetime = NumberRange.new(0.6, 1.2)
  fire.Speed = NumberRange.new(4, 8)
  fire.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 4), NumberSequenceKeypoint.new(1, 1) })
  fire.Color = ColorSequence.new(RGB(255, 170, 60), RGB(255, 80, 30))
  fire.LightEmission = 1
  fire.Parent = fireP
  local black = Instance.new("ParticleEmitter")
  black.Texture = "rbxasset://textures/particles/smoke_main.dds"
  black.Rate = 0
  black.Lifetime = NumberRange.new(4, 7)
  black.Speed = NumberRange.new(6, 10)
  black.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 4), NumberSequenceKeypoint.new(1, 18) })
  black.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(1, 1) })
  black.Color = ColorSequence.new(RGB(30, 30, 30))
  black.Parent = fireP

  -- 夜里的车灯：前面两盏（轮式车是大灯，射灯照前面的路；履带车是暗的灯火管制灯）、后面两盏红尾灯；有人开才亮（View.lua）
  local lamps = {}
  local function lampPart(off, color, size)
    local p = add("hull", V(size, size * 0.7, 0.15), off, color, MAT.Neon)
    p.CastShadow = false
    table.insert(lamps, p)
    return p
  end
  local wheeled = d.arch == "wheeled"
  -- 12-12 用户「坦克灯光位置不对」：原来按方盒子（车宽 0.36、车体高 0.62、车头最前面）摆，斜的车头前面灯是悬空的、
  --   有的又陷进车身里。用了原模型的车：照 ArmorMeta 里拟合的车体外形，前灯贴在履带正上方的车头表面上（履带车：履带顶往上一点；
  --   轮式车：车体半高），尾灯贴在车尾表面上；找不到表面的（没有外形数据、零件拼的车）照旧按盒子摆
  local am = extra.imported and armorMeta() and armorMeta()[extra.imported] or nil
  local lampAt = {}
  if am and am.h then
    local kx = nil
    if am.k and am.k[1] then kx = (am.k[1][1] + am.k[1][2]) / 2 end   -- 履带（连侧裙）宽度的中间
    local ys = am.ys or d.hullH * 0.45
    local function probe(front, xs, yv)
      for _, xk in ipairs({ 1, 0.85, 0.7, 0.55 }) do
        for _, dy in ipairs({ 0, 0.25, -0.2, 0.5 }) do
          local x, y = xs * xk, yv + dy
          local zf, zb = hullFaceZ(am, x, y)
          if front and zf then return x, y, zf - 0.06 end
          if not front and zb then return x, y, zb + 0.06 end
        end
      end
      return nil
    end
    local fx = wheeled and d.W * 0.34 or (kx or d.W * 0.36)
    local fy = wheeled and d.hullH * 0.55 or (ys + 0.3)
    local tx = wheeled and d.W * 0.38 or (kx and kx * 0.95 or d.W * 0.38)
    local ty = wheeled and d.hullH * 0.5 or (ys + 0.55)
    -- 左右分开量：拟合的外形不是严格对称的（M1A2 左前角比右前角短一截，照右边镜像过去左灯悬空）
    for sd = -1, 1, 2 do
      local ax, ay, az = probe(true, sd * fx, fy)
      local bx, by, bz = probe(false, sd * tx, ty)
      if ax then lampAt["front" .. sd] = { ax, ay, az } end
      if bx then lampAt["back" .. sd] = { bx, by, bz } end
    end
  end
  for sd = -1, 1, 2 do
    local fa, ba = lampAt["front" .. sd], lampAt["back" .. sd]
    local fpos = fa and CF(fa[1], fa[2], fa[3]) or CF(sd * d.W * 0.36, d.hullH * 0.62, -d.L / 2 - 0.05)
    local fl = lampPart(fpos, wheeled and RGB(255, 244, 214) or RGB(255, 186, 120), wheeled and 0.55 or 0.3)
    if wheeled then
      local sl = Instance.new("SpotLight")
      sl.Face, sl.Angle, sl.Range, sl.Brightness, sl.Color, sl.Shadows = Enum.NormalId.Front, 55, 70, 3.2, RGB(255, 240, 210), false   -- 自己开的才投影子（View.lua）
      sl.Parent = fl
    end
    local tpos = ba and CF(ba[1], ba[2], ba[3]) or CF(sd * d.W * 0.4, d.hullH * 0.55, d.L / 2 + 0.05)
    local tl = lampPart(tpos, RGB(255, 40, 30), 0.32)
    -- 尾灯的光（12-02 测试员：原来是 6 格的点光，穿过车体把车底、车后照成一大片 7 米 × 4 米的红椭圆，夜里特别显眼）：
    --   换成朝后的聚光——光锥在车后，车底在锥外；照到灯后半米一米的地上两小团（同真车）。灯本身的 Neon 照旧发红晕
    local h = ba and ba[2] or d.hullH * 0.55
    local reach = (wheeled and 1.6 or 1.0) * 2.8
    local sl2 = Instance.new("SpotLight")
    sl2.Name = "Tail"
    sl2.Face, sl2.Angle = Enum.NormalId.Back, 120
    sl2.Range = math.sqrt(h * h + reach * reach)
    sl2.Brightness = wheeled and 0.5 or 0.25
    sl2.Color, sl2.Shadows = RGB(255, 48, 32), false
    sl2.Parent = tl
  end

  ---------------------------------------------------------------- 改装（TankMods / EraMeta）
  --   用户 11-22 晚：「坦克要能自己选位置贴爆反」「要能有一整套的坦克改装体系」「坦克上面就别贴了」「别挡住一些部位」
  --   爆反：一格一格按改装（TankMods.cellsOn）贴；原模型上本来就有的格（own）平时不画，只记位置（被炸掉时 View 补焦黑的空位）；
  --     型号：FY-2 / FY-4 是砖（导入的 Kontakt-1 砖网格，重型的盒子厚 1.35 倍）、ARAT-1（M19）是方盒子瓦、ARAT-2（M32）叠在 M19 外面的弯瓦（原车自带的 M19 外面也叠）
  --   主动防护：GL5 炮塔四角各一个发射单元（带毫米波雷达）；Trophy 两侧各一个能转的发射器 + 四角四块雷达平板
  --   激光告警：炮塔前角、后角的告警探头（JD-3 多一个激光干扰头）
  --   栅栏装甲：车尾、侧面后段（发动机舱外）、炮塔尾部后面，离车身约半米的一排扁钢条
  --   扫雷犁：车头前面一整排犁齿 + 犁板 + 两侧滑橇，两根臂挂在车头下沿；组 plow，按模型属性 Plow 放下 / 升起（View 摆）
  --   多光谱伪装网：炮塔两侧、后面，车体侧面、后面一片片的网（不盖车顶、不挡观瞄）
  --   车底防雷板：车底一整块（从侧面低处才看得到）
  --   车顶加特林（kit 组）：坦克不带机枪以后不用了，代码留着
  local era, kpiv, plowPiv = {}, nil, nil
  local slatParts = {}   -- 栅栏每一段的零件（TankMods.slatSecs 的段号；View 按属性 SlatX 把打掉的那段藏起来）
  local mm = TM.applyDef(d, mods)
  mm = mm and mm.mods
  local L = TM.eraOf(d.id)
  local tp = extra.tpiv or (d.turret and d.turret.pivot) or V()
  -- 没有爆反布局（EraMeta）、但能装改装件的（11-28 夜：豹 2A7V 的 Trophy）：按炮塔、车体的尺寸摆一份——
  --   两侧发射器在炮塔侧面中段偏上、四角雷达板，车体 / 炮塔盒子给栅栏、伪装网那些用
  if not L and mm and d.turret then
    local ts = d.turret.size or V(d.W * 0.6, 2, d.L * 0.4)
    local hb = { -d.W / 2, d.clear or 1.2, -d.L / 2, d.W / 2, d.hullH or d.H * 0.55, d.L / 2 }
    local tb = { tp.X - ts.X / 2, tp.Y, tp.Z - ts.Z / 2, tp.X + ts.X / 2, tp.Y + ts.Y, tp.Z + ts.Z / 2 }
    local yT = tp.Y + ts.Y * 0.72
    local zm = tp.Z + ts.Z * 0.08
    L = { b = {}, hb = hb, tb = tb, roof = tp.Y + ts.Y, synth = true,
      aps = { l = { { tb[1] - 0.05, yT, zm, -1, 0, 0 }, { tb[4] + 0.05, yT, zm, 1, 0, 0 } },
        r = { { tb[1] + 0.3, yT - 0.4, tb[3] + 1.2, -0.7, 0, -0.7 }, { tb[4] - 0.3, yT - 0.4, tb[3] + 1.2, 0.7, 0, -0.7 },
          { tb[1] + 0.2, yT - 0.4, tb[6] - 1.0, -0.7, 0, 0.7 }, { tb[4] - 0.2, yT - 0.4, tb[6] - 1.0, 0.7, 0, 0.7 } } } }
  end
  local apsPiv, apsMuz = {}, {}   -- Trophy 发射器的转轴（炮塔系，拦截时转过去打：组 aps）；各发射单元的口（炮塔系，拦截特效从这里出）
  if L then
    local kit = RS:FindFirstChild("Imported") and RS.Imported:FindFirstChild("Veh") and RS.Imported.Veh:FindFirstChild("kitera")
    local brickMesh = kit and kit:FindFirstChild("V_kitera__Body_1")
    local function rel(g, cf) if g == "t" then return CF(-tp) * cf end return cf end
    local on = TM.cellsOn(d.id, mm)
    local ET = mm and TM.ERA[mm.era] or nil
    local th = (ET and ET.th) or 1
    local arat = mm and (mm.era == "arat" or mm.era == "arat2")
    for i, b in ipairs(L.b) do
      local own = TM.own(L, b)
      local fitted = on[i] == true
      local cf, w, h, t = TM.blockCF(L, b, CF(), 0, own and 1 or th)
      local g = (b[1] == "t") and "turret" or "hull"
      local e = { g = g, off = rel(b[1], cf), w = w, h = h, t = t, own = own, parts = {}, off2 = not fitted }   -- off2：这一格没贴（不画、炸不着）
      -- 从模型里切出来的那一块（EraMeta 这一行的第 19～22 项：块号、组、后面是不是空的、离后面的车体表面多远）：导入了切过的模型（这一组的合成块在）才算
      if own and b[19] and eraG[b[20]] and eraT[b[19]] then e.ek, e.eg, e.open, e.bk = b[19], b[20], b[21] == 1, b[22] end
      if fitted and extra.imported then
        local col = RGB(b[14], b[15], b[16])
        local base = rel(b[1], cf)
        local function put(size, o, color, mat, shape, tr)
          local p = add(g, size, base * o, color, mat, shape)
          if tr then p.Transparency = tr end
          p.CastShadow = size.Z > 0.1
          table.insert(e.parts, p)
          return p
        end
        if not own and arat then
          -- ARAT-1（M19）：扁方盒，外面一圈压边、四颗固定螺栓，漆成车身色
          local c0 = col:Lerp(RGB(176, 158, 116), 0.35)
          put(V(w, h, t), CF(), c0, MAT.Metal)
          put(V(w * 0.86, h * 0.8, 0.04), CF(0, 0, t / 2 + 0.02), c0:Lerp(RGB(0, 0, 0), 0.08), MAT.SmoothPlastic)
          for sx = -1, 1, 2 do
            for sy = -1, 1, 2 do
              put(V(0.06, 0.13, 0.13), CF(sx * (w / 2 - 0.16), sy * (h / 2 - 0.14), t / 2 + 0.04) * CFrame.Angles(0, math.pi / 2, 0), RGB(70, 66, 56), MAT.Metal, CYL)
            end
          end
        elseif not own and brickMesh and brickMesh:IsA("MeshPart") then   -- 导入了砖的模型（models/veh/kitera.glb：Kontakt-1，evt22，CC-BY；贴图做旧过）
          local mp = Tint.fix(brickMesh:Clone(), brickMesh)
          mp.Anchored, mp.CanCollide, mp.CanQuery, mp.CanTouch = true, false, false, false
          mp.Size = V(w, h, t)
          local off = base * TURN
          mp.CFrame = off
          mp.Parent = m
          table.insert(parts, { mp, g, off })
          table.insert(e.parts, mp)
        elseif not own then
          -- 零件拼的做旧砖：漆面（比车身暗一点、金属纹理）、底下三成积灰、上沿一道掉漆露出的钢、一两道锈迹、两颗螺栓
          put(V(w, h, t), CF(), col:Lerp(RGB(40, 44, 34), 0.18), MAT.Metal)
          put(V(w * 1.004, h * 0.36, t * 1.02), CF(0, -h * 0.32, 0), RGB(92, 80, 60), MAT.Sand, nil, 0.5)
          put(V(w * 0.94, 0.05, 0.05), CF(0, h / 2 - 0.03, t / 2), RGB(150, 148, 136), MAT.Metal)
          for k = 1, (i % 3 == 0) and 2 or 1 do
            local x = ((i * 37 + k * 53) % 100 / 100 - 0.5) * w * 0.7
            put(V(0.07, h * (0.35 + (k * 0.1)), 0.02), CF(x, h * 0.05, t / 2 + 0.006), RGB(112, 60, 30), MAT.SmoothPlastic, nil, 0.3)
          end
          for sx = -1, 1, 2 do
            put(V(0.07, 0.17, 0.17), CF(sx * (w / 2 - 0.2), h / 2 - 0.17, t / 2 + 0.03) * CFrame.Angles(0, math.pi / 2, 0), RGB(48, 46, 40), MAT.Metal, CYL)
          end
        end
        if mm and mm.era == "arat2" and not (own and b[19]) then   -- 12-04：从模型里切出来的那 64 块本身就带着外面的弯瓦（SEPv2 的模型是 TUSK II 的样子），不再叠
          -- ARAT-2（M32）：叠在 M19 外面的弯瓦（中间往里凹，像屋顶的筒瓦）——两片斜板拼出弯度，上下两道边筋
          local c2 = col:Lerp(RGB(150, 134, 98), 0.4)
          local z0 = t / 2 + 0.16
          for sx = -1, 1, 2 do
            put(V(w * 0.52, h * 0.94, 0.12), CF(sx * w * 0.24, 0, z0 + 0.04) * CFrame.Angles(0, math.rad(-sx * 12), 0), c2, MAT.Metal)
          end
          for sy = -1, 1, 2 do put(V(w * 0.98, 0.07, 0.24), CF(0, sy * h * 0.47, z0), c2:Lerp(RGB(0, 0, 0), 0.12), MAT.Metal) end
        end
      end
      era[i] = e
    end
    local dark, olive = RGB(34, 36, 34), C.base:Lerp(RGB(50, 54, 44), 0.35)
    local function frameAt(c, n)
      local up = V(0, 1, 0)
      local rt = up:Cross(n)
      if rt.Magnitude < 0.1 then rt = V(1, 0, 0) end
      rt = rt.Unit
      return CFrame.fromMatrix(c, rt, n:Cross(rt).Unit, n)   -- Z 朝外
    end
    local tb, hb = L.tb, L.hb
    local roofY = L.roof or (tb and tb[5] - 0.8) or (tp.Y + 2)
    -- 主动防护
    if mm and mm.aps == "trophy" and L.aps then
      for j, a in ipairs(L.aps.l or {}) do   -- 两侧能转的发射器（带圆顶的弹仓、两根朝外上斜的发射管、探测窗）
        local f = CF(-tp) * frameAt(V(a[1], a[2], a[3]), V(a[4], a[5], a[6]).Unit)
        tur(V(0.5, 0.42, 1.0), f * CF(0, 0, 0.2), dark)   -- 支架（不转）
        -- 转的那部分（组 aps：View 按 v.apsYaw[j] 绕支架顶上的竖轴转，拦截时转向来袭弹那边打，ArmorFx）
        local piv = f * CF(0, 0.2, 0.55)
        apsPiv[j] = piv
        apsMuz[j] = piv * CF(0, 0.05, 1.35)
        local function ap(size, off, color, mat2, shape) return add("aps", size, off, color, mat2 or MAT.Metal, shape, j) end
        ap(V(1.2, 0.95, 1.55), CF(0, -0.15, 0.4), olive)   -- 发射器
        ap(V(1.1, 0.48, 1.45), CF(0, 0.32, 0.4), olive:Lerp(RGB(0, 0, 0), 0.15), MAT.Metal, BALL)   -- 圆顶盖
        for k = -1, 1, 2 do
          ap(V(0.62, 0.34, 0.34), CF(k * 0.3, 0, 1.2) * CFrame.Angles(math.rad(-30), math.pi / 2, 0), dark, MAT.Metal, CYL)
        end
        ap(V(0.5, 0.22, 0.04), CF(0, -0.38, 1.19), RGB(10, 12, 14), MAT.Glass)
      end
      for _, a in ipairs(L.aps.r or {}) do   -- EL/M-2133 四块平板天线（四角各一块，斜着朝外）
        local f = CF(-tp) * frameAt(V(a[1], a[2], a[3]), V(a[4], a[5], a[6]).Unit)
        tur(V(1.4, 1.0, 0.2), f * CF(0, 0, 0.12), olive)
        tur(V(1.18, 0.8, 0.05), f * CF(0, 0, 0.24), RGB(20, 22, 24), MAT.SmoothPlastic)
        tur(V(0.3, 0.3, 0.5), f * CF(0, -0.6, -0.05), dark)
      end
    elseif mm and mm.aps == "arenam" and tb then
      -- 竞技场-M（T-90M）：炮塔座圈一圈往外上斜的对抗弹发射盒（前左、前右、左、右四组，各两格盖板），炮塔顶后部一根桅杆、顶上雷达头
      local y0 = tb[2] + 0.55
      local sets = {
        { V(tb[1] + 0.9, y0, tb[3] + 0.5), V(-0.55, 0, -0.85) }, { V(tb[4] - 0.9, y0, tb[3] + 0.5), V(0.55, 0, -0.85) },
        { V(tb[1] - 0.1, y0, (tb[3] + tb[6]) * 0.5 - 0.6), V(-1, 0, -0.2) }, { V(tb[4] + 0.1, y0, (tb[3] + tb[6]) * 0.5 - 0.6), V(1, 0, -0.2) },
      }
      -- 扇区顺序同 TM.APS.arenam.launchers（左后侧、左前、右前、右后侧）
      local order = { 3, 1, 2, 4 }
      for j, si in ipairs(order) do
        local c, nrm = sets[si][1], sets[si][2].Unit
        local f = CF(-tp) * frameAt(c, nrm)
        tur(V(1.9, 0.55, 0.7), f * CF(0, 0, 0.2) * CFrame.Angles(math.rad(-35), 0, 0), olive)   -- 发射盒（往外上斜）
        for k = -1, 1, 2 do
          tur(V(0.78, 0.06, 0.5), f * CF(k * 0.45, 0.2, 0.33) * CFrame.Angles(math.rad(-35), 0, 0), olive:Lerp(RGB(0, 0, 0), 0.18), MAT.Metal)   -- 两格盖板
        end
        tur(V(0.3, 0.4, 0.3), f * CF(0, -0.35, 0), dark)   -- 托架
        apsMuz[j] = f * CF(0, 0.45, 0.4)
      end
      local mx, mz = tb[1] + (tb[4] - tb[1]) * 0.72, tb[6] - 1.3
      tur(V(0.22, 2.6, 0.22), CF(-tp) * CF(mx, roofY + 1.3, mz), dark, MAT.Metal)   -- 桅杆
      tur(V(0.9, 0.7, 0.9), CF(-tp) * CF(mx, roofY + 2.85, mz), olive)                          -- 雷达头
      for k = 0, 3 do   -- 四面雷达窗
        local a2 = k * math.pi / 2
        tur(V(0.62, 0.5, 0.04), CF(-tp) * CF(mx, roofY + 2.85, mz) * CFrame.Angles(0, a2, 0) * CF(0, 0, 0.47), RGB(20, 22, 24), MAT.SmoothPlastic)
      end
    elseif mm and mm.aps == "gl5" and L.aps then
      for j, a in ipairs(L.aps.r or {}) do   -- GL5：四角各一个方盒（前面一块毫米波雷达面、上面斜着一个发射筒）
        local f = CF(-tp) * frameAt(V(a[1], a[2] - 0.15, a[3]), V(a[4], a[5], a[6]).Unit)
        apsMuz[j] = f * CF(0, 0.82, 0.72)
        tur(V(1.3, 1.0, 1.1), f * CF(0, 0, 0.35), olive)
        tur(V(1.08, 0.72, 0.05), f * CF(0, 0.02, 0.92), RGB(24, 26, 28), MAT.SmoothPlastic)   -- 雷达面
        tur(V(0.9, 0.46, 0.46), f * CF(0, 0.62, 0.3) * CFrame.Angles(math.rad(-25), math.pi / 2, 0), dark, MAT.Metal, CYL)   -- 发射筒（朝外上）
        tur(V(0.06, 0.5, 0.5), f * CF(0, 0.82, 0.72) * CFrame.Angles(math.rad(-25), math.pi / 2, 0), RGB(60, 62, 58), MAT.Metal, CYL)   -- 筒口盖
        tur(V(0.4, 0.3, 0.6), f * CF(0, -0.55, -0.05), dark)   -- 托架
      end
    end
    -- 激光告警探头（四个角的侧墙上，不在车顶）；JD-3 多一个激光干扰头（炮塔左前侧墙）；「窗帘-1」也带激光告警
    if mm and (mm.ew == "lws" or mm.ew == "jd3" or mm.ew == "shtora") and L.aps then
      for _, a in ipairs(L.aps.r or {}) do
        local f = CF(-tp) * frameAt(V(a[1], a[2] - 0.85, a[3]), V(a[4], a[5], a[6]).Unit)
        tur(V(0.42, 0.34, 0.3), f * CF(0, 0, 0.15), dark)
        tur(V(0.3, 0.2, 0.04), f * CF(0, 0.02, 0.31), RGB(30, 40, 60), MAT.Glass)
      end
      if mm.ew == "jd3" and L.aps.r[1] then
        local a = L.aps.r[1]
        local f = CF(-tp) * frameAt(V(a[1], a[2] - 0.2, a[3] + 0.9), V(a[4], 0, a[6]).Unit)
        tur(V(0.6, 0.6, 0.55), f * CF(0, 0, 0.3), dark, MAT.Metal, CYL)
        tur(V(0.04, 0.42, 0.42), f * CF(0, 0, 0.6) * CFrame.Angles(0, math.pi / 2, 0), RGB(90, 20, 18), MAT.Glass, CYL)
      end
    end
    -- 「窗帘-1」（T-90A）：炮两边各一个 OTShU-1-7 红外干扰灯——车身色的方盒、上沿一道遮光檐、正面黑圈里一个大圆灯。
    --   开着的样子（用户 11-28 给的图「它开起来是这个效果」）：中心白热、往外金黄 → 橙 → 红的一圈，外面一团光晕把灯框都映红了，
    --   往前照出一片橙红的光；车活着就开着（残骸上灭掉：View.lua），被打的时候干扰（服务器 dazzle）闪一下更亮
    local SH = mm and mm.ew == "shtora" and SHTORA[extra.imported or ""] or nil
    if SH then
      local R90 = CFrame.Angles(0, math.pi / 2, 0)   -- 圆柱的轴（X）转到朝前
      for sx = -1, 1, 2 do
        local box = CF(-tp) * CF(SH.gx + sx * SH.sx, SH.y, SH.zf + SH.d / 2)
        local hb = tur(V(SH.w, SH.h, SH.d), box, olive)
        hb.Name = "ShtoraBox"
        tur(V(SH.w * 0.98, 0.06, 0.26), box * CF(0, SH.h / 2 - 0.03, -SH.d / 2 - 0.12), olive)   -- 遮光檐
        tur(V(0.06, 0.64, 0.64), box * CF(0, -0.02, -SH.d / 2 - 0.03) * R90, RGB(14, 14, 14), MAT.Metal, CYL)   -- 黑圈
        local rim = tur(V(0.05, 0.56, 0.56), box * CF(0, -0.02, -SH.d / 2 - 0.07) * R90, RGB(255, 78, 28), MAT.Neon, CYL)   -- 橙红的一圈
        rim.Name = "ShtoraLens"
        local mid = tur(V(0.05, 0.42, 0.42), box * CF(0, -0.02, -SH.d / 2 - 0.09) * R90, RGB(255, 168, 70), MAT.Neon, CYL)   -- 金黄
        mid.Name = "ShtoraMid"
        local core = tur(V(0.05, 0.24, 0.24), box * CF(0, -0.02, -SH.d / 2 - 0.11) * R90, RGB(255, 244, 222), MAT.Neon, CYL)   -- 白热的芯
        core.Name = "ShtoraCore"
        -- 光晕：贴在灯上的一团柔光（粒子锁在零件上、几颗叠着淡进淡出，看上去一直亮着）
        local at = Instance.new("Attachment")
        at.Name = "ShtoraGlow"
        at.Parent = core
        local pe = Instance.new("ParticleEmitter")
        pe.Name = "ShtoraHalo"
        pe.Texture = "rbxasset://textures/particles/explosion01_implosion_main.dds"
        pe.LightEmission, pe.LightInfluence = 1, 0
        pcall(function() pe.Brightness = 2.2 end)
        pe.Color = ColorSequence.new({ ColorSequenceKeypoint.new(0, RGB(255, 196, 120)), ColorSequenceKeypoint.new(1, RGB(255, 110, 50)) })
        pe.Size = NumberSequence.new(1.9)
        pe.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.25, 0.55), NumberSequenceKeypoint.new(0.75, 0.55), NumberSequenceKeypoint.new(1, 1) })
        pe.Lifetime = NumberRange.new(1.1, 1.3)
        pe.Rate = 4
        pe.Speed = NumberRange.new(0)
        pe.LockedToPart = true
        pe.ZOffset = 0.6
        pe.Parent = at
        -- 往前照的光（照亮车前一片地；不投影子）
        local sl = Instance.new("SpotLight")
        sl.Name = "ShtoraLight"
        sl.Face, sl.Angle, sl.Range, sl.Brightness, sl.Color, sl.Shadows = Enum.NormalId.Front, 70, 18, 1.6, RGB(255, 120, 56), false
        sl.Parent = hb
      end
    end
    -- 栅栏装甲：扁钢条竖着排（间距约 0.9 格 ≈ 32 厘米），上下两道横框、几根撑杆；离车身 1.4 格（半米）
    if mm and mm.slat == "slat" and hb then
      local SC = C.base:Lerp(RGB(60, 62, 56), 0.25)
      -- 一段一段画（TankMods.slatSecs：车尾、两侧后段、炮塔尾；服务器按同一份判打中 / 打掉哪一段——用户 11-29「很多坦克带的栏栅可以被打掉的」），
      --   每段的零件记进 slatParts[段号]，打掉了（属性 SlatX）View 把那一段藏起来、画掉下来的钢条
      local function grille(group, o, along, wid, hei, depth, list)
        local fn = (group == "turret") and tur or hull
        local function put(...) local p = fn(...) if p then list[#list + 1] = p end end
        local n = math.max(2, math.floor(wid / 0.9))
        for k = 0, n do
          local x = -wid / 2 + wid * k / n
          put(V(0.07, hei, 0.32), o * CF(along * x, 0, 0), SC, MAT.Metal)
        end
        for sy = -1, 1, 2 do put(V(wid + 0.1, 0.12, 0.12), o * CF(0, sy * hei / 2, 0), SC, MAT.Metal) end
        for k = -1, 1, 2 do put(V(0.12, 0.12, depth), o * CF(k * wid * 0.42, hei * 0.3, -depth / 2), SC, MAT.Metal) end   -- 撑杆（往车身那边）
      end
      for i, sec in ipairs(TM.slatSecs(d, L)) do
        local list = {}
        local o = CF(sec.c) * CFrame.Angles(0, math.rad(sec.yaw or 0), 0)
        if sec.g == "turret" then o = CF(-tp) * o end
        grille(sec.g, o, 1, sec.w, sec.h, sec.dep, list)
        slatParts[i] = list
      end
    end
    -- 车底防雷板：车底一整块，四角加强筋
    if mm and mm.belly == "belly" and hb then
      local y = (d.clear or 1.3) * 0.62
      hull(V((hb[4] - hb[1]) * 0.62, 0.18, (hb[6] - hb[3]) * 0.72), CF(0, y, (hb[3] + hb[6]) / 2), RGB(52, 54, 50), MAT.DiamondPlate)
      for sx = -1, 1, 2 do hull(V(0.2, 0.3, (hb[6] - hb[3]) * 0.7), CF(sx * (hb[4] - hb[1]) * 0.3, y + 0.15, (hb[3] + hb[6]) / 2), RGB(46, 48, 44), MAT.Metal) end
    end
    -- 扫雷犁（全宽扫雷犁）：组 plow，转轴在车头下沿；放下时犁齿入土、升起时绕转轴往上抬 14°
    if mm and mm.eng == "plow" and hb then
      plowPiv = V(0, 1.7, hb[3] + 0.6)
      local PC, PD = C.base:Lerp(RGB(70, 72, 64), 0.3), RGB(46, 46, 44)
      local function pl(size, o, color, mat, shape) return add("plow", size, o, color or PC, mat or MAT.Metal, shape) end
      local bw = (hb[4] - hb[1]) * 1.0
      local zb = -3.4   -- 犁板在转轴前面多远
      for sx = -1, 1, 2 do   -- 两根臂
        pl(V(0.45, 0.55, 3.6), CF(sx * bw * 0.32, -0.4, -1.7) * CFrame.Angles(math.rad(10), 0, 0), PD)
      end
      pl(V(bw, 1.6, 0.25), CF(0, 0.2, zb) * CFrame.Angles(math.rad(-18), 0, 0))   -- 犁板（往后仰）
      pl(V(bw, 0.5, 0.25), CF(0, -0.75, zb - 0.45) * CFrame.Angles(math.rad(-48), 0, 0))   -- 犁板下沿往前卷
      pl(V(bw + 0.1, 0.18, 0.8), CF(0, 1.02, zb + 0.15), PD)   -- 顶梁
      local nT = math.max(6, math.floor(bw / 0.75))
      for k = 0, nT - 1 do   -- 犁齿（往前下插）
        local x = -bw / 2 + bw * (k + 0.5) / nT
        pl(V(0.16, 0.16, 1.15), CF(x, -1.05, zb - 0.85) * CFrame.Angles(math.rad(28), 0, 0), RGB(58, 56, 52), MAT.Metal)
      end
      for sx = -1, 1, 2 do   -- 两侧滑橇（控制犁地深度）
        pl(V(0.3, 0.35, 1.6), CF(sx * (bw / 2 + 0.2), -1.15, zb + 0.2), PD)
      end
    end
    -- 多光谱伪装网（梭鱼 MCS 那一类）：炮塔两侧、后面，车体侧面、后面一片片的网——三种颜色的斑块交错，不盖车顶、不挡观瞄、不盖车灯
    if mm and mm.cam == "mcs" and hb and tb then
      local NC = (team == "def") and { RGB(170, 150, 108), RGB(128, 112, 80), RGB(196, 180, 140) } or { RGB(76, 92, 60), RGB(58, 66, 46), RGB(104, 112, 78) }
      local function patch(fn, size, o, k)
        local p = fn(size, o, NC[(k % 3) + 1], MAT.Fabric)
        p.CastShadow = false
        return p
      end
      local k = 0
      for sx = -1, 1, 2 do
        -- 炮塔侧面后半（错开几片）
        local x = (sx > 0) and (tb[4] + 0.18) or (tb[1] - 0.18)
        local z0, z1 = tb[3] + (tb[6] - tb[3]) * 0.45, tb[6] - 0.3
        for j = 0, 3 do
          k += 1
          local zc = z0 + (z1 - z0) * (j + 0.5) / 4
          patch(tur, V(0.08, (roofY - tb[2]) * (0.55 + (j % 2) * 0.2), (z1 - z0) / 3.4), CF(-tp) * CF(x + sx * 0.02 * (j % 2), tb[2] + (roofY - tb[2]) * 0.45, zc), k + (sx > 0 and 1 or 0))
        end
        -- 车体侧面后段（裙板外）
        local hx = (sx > 0) and (hb[4] + 0.22) or (hb[1] - 0.22)
        for j = 0, 4 do
          k += 1
          local zc = hb[3] + (hb[6] - hb[3]) * (0.45 + 0.11 * j)
          patch(hull, V(0.08, 1.6 + (j % 2) * 0.5, (hb[6] - hb[3]) * 0.12), CF(hx + sx * 0.02 * (j % 2), hb[5] * 0.55, zc), k)
        end
      end
      for j = 0, 3 do   -- 车尾
        k += 1
        patch(hull, V((hb[4] - hb[1]) / 4.2, 1.8, 0.08), CF(hb[1] + (hb[4] - hb[1]) * (j + 0.5) / 4, hb[5] * 0.6 + (j % 2) * 0.3, hb[6] + 0.25), k)
      end
    end
    -- 车顶 GAU-8 加特林炮塔附件：转轴在炮塔顶左侧（装填手那边），跟着炮俯仰（坦克不带机枪以后不用了）
    if mm and mm.roof == "gau8" then
      kpiv = TM.kitPivot(L)
      local kp = kpiv - tp
      local GM, BL, OD = RGB(52, 54, 50), RGB(28, 29, 28), C.base
      tur(V(0.3, 2.7, 2.7), CF(kp.X, kp.Y - 0.85, kp.Z) * UPRIGHT, BL, MAT.Metal, CYL)
      tur(V(1.6, 0.7, 1.9), CF(kp.X, kp.Y - 0.45, kp.Z + 0.2), OD)
      local function kg(size, off, color, mat, shape) return add("kit", size, off, color or GM, mat or MAT.Metal, shape) end
      kg(V(1.1, 1.0, 2.5), CF(0, 0, 0.3), OD)
      for k = 0, 6 do
        local a = k / 7 * math.pi * 2
        tube(kg, math.cos(a) * 0.27, math.sin(a) * 0.27, -0.95, -TM.KIT_MUZ, 0.16, BL)
      end
    end
  end

  return { model = m, parts = parts, wheels = wheels, dust = dust, exhaust = exhaust, fire = fire, black = black, def = d, lamps = lamps,
    imported = extra.imported, tpiv = extra.tpiv, gpiv = extra.gpiv, travel = extra.travel, rpiv = extra.rpiv, rgpiv = extra.rgpiv, laspiv = extra.laspiv, lahpiv = extra.lahpiv, carve = extra.carve,
    nBarrels = extra.nBarrels,   -- 双联炮的炮管是单独的零件组（BMPT 的 Gun1 / Gun2、零件拼的双管高炮）：View 让打的那一门单独后坐
    agl = extra.agl,   -- 车头的自动榴弹发射器是单独的零件组（BMPT 的 Agl1 / Agl2）：View 让它们绕转轴转
    legs = extra.legs,   -- 切出来的支腿（爱国者）：View 按展开程度绕铰链摆（leg 组）
    tubeCaps = extra.tubeCaps,   -- 火箭炮打过的管口盖的黑圆柱（M270）：View 照 Tf 显
    ammoVis = extra.ammoVis,   -- 发射架上看得见的弹（M-SHORAD 的毒刺前盖、地狱火）：View 照 Sf / Af 藏打掉的
    era = era, eraL = L, eraG = eraG, eraSpawn = eraSpawn, kpiv = kpiv and (kpiv - tp) or nil, plowPiv = plowPiv, mods = mm, apsPiv = apsPiv, apsMuz = apsMuz,
    slat = (next(slatParts) ~= nil) and slatParts or nil }
end

-- 爆反块被炸掉的样子（View 调）：砖藏起来，原地一块焦黑的底板、几片翻卷的钢皮、一圈熏黑——返回新加的零件 { 零件, 组, 相对位置 }
function VehModels.eraBlown(M, i)
  local e = M.era and M.era[i]
  if not e or e.blown then return {} end
  e.blown = true
  for _, p in ipairs(e.parts) do p.Transparency = 1 end
  local out = {}
  local function put(size, o, color, mat, tr)
    local p = Instance.new("Part")
    p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch = true, false, false, false
    p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
    p.Size, p.Color, p.Material = size, color, mat
    p.Transparency = tr or 0
    p.CastShadow = false
    local off = e.off * o
    p.CFrame = off
    p.Parent = M.model
    table.insert(out, { p, e.g, off })
    return p
  end
  local w, h, t = e.w, e.h, e.t
  -- 从模型里切出来的块（12-04）：这一组头一回有块被炸——合成的那块藏起来，换成一块块的（被炸的这块不放；先前已经炸掉的也不放）；
  --   以后这一组再有块被炸，把那一块自己的零件藏起来。块没了露出底下原模型的车体表面，留一片熏黑、两三片翻卷的残片；
  --   侧裙板（open：后面是空的）整节没了，只在上沿留两截扯断的挂架
  if e.ek and M.eraG and M.eraSpawn then
    local G = M.eraG[e.eg]
    if G and not G.split then
      G.split = true
      for _, mp in ipairs(G.parts) do
        mp.Transparency = 1
        mp.Size = Vector3.new(0.05, 0.05, 0.05)   -- 缩成一点：别处就算把透明度改回来也看不见
      end
      for j, ej in pairs(M.era) do
        if ej.eg == e.eg and j ~= i and not ej.blown and not ej.off2 then
          for _, it in ipairs(M.eraSpawn(ej.ek)) do
            table.insert(ej.parts, it[1])
            table.insert(out, it)
          end
        end
      end
    end
    for _, p in ipairs(e.parts) do
      p.Transparency = 1
      p.Size = Vector3.new(0.05, 0.05, 0.05)
    end
    if e.open then
      for sx = -1, 1, 2 do
        put(V(0.1, 0.22, 0.1), CF(sx * w * 0.36, h / 2 - 0.1, 0) * CFrame.Angles(0, 0, math.rad(sx * 24)), RGB(40, 38, 35), Enum.Material.CorrodedMetal)
      end
    elseif e.bk and e.bk >= 0 then
      -- 后面贴着一片和它平行的车体表面（tools/models/erasplit.py 量的，离块里面那一面 e.bk 格）：熏黑的一片正好贴在那个面上，上面两三片翻卷的残片
      local z0 = -t / 2 - e.bk
      local m2 = math.min(w, h)
      put(V(w * 1.1, h * 1.1, 0.03), CF(0, 0, z0 + 0.02), RGB(22, 20, 18), Enum.Material.Slate, 0.35)
      for k = 1, 3 do
        local a = (i * 13 + k * 29) % 17 / 17
        put(V(m2 * 0.3, m2 * 0.2, 0.04), CF((a - 0.5) * w * 0.7, ((k % 2) - 0.5) * h * 0.6, z0 + 0.09) * CFrame.Angles(math.rad(30 + 35 * a), math.rad(25 * k - 50), 0),
          RGB(62, 58, 50), Enum.Material.CorrodedMetal)
      end
    end   -- 后面是弯的 / 斜的（炮塔上的楔形块、裙片）：不贴底板——块没了，露出来的就是原模型的炮塔和支座
    return out
  end
  -- 原模型自带、凸出来的爆反盒（BMPT 侧裙那一排，用户 11-29「侧面贴的那几个 你看建模能看出来」）：那块藏不掉（跟车身是一整块网格）——
  --   整块罩一层焦黑炸裂的残壳（比盒子大一圈、熏黑、表面翻起几片），一眼看得出少了哪块
  if e.own and t > 0.2 then
    put(V(w * 1.06, h * 1.05, t * 1.08), CF(0, 0, 0.02), RGB(30, 28, 25), Enum.Material.Slate)
    put(V(w * 1.3, h * 1.25, 0.05), CF(0, 0, -t / 2 + 0.03), RGB(22, 20, 18), Enum.Material.Slate, 0.2)
    for k = 1, 3 do
      local a = (i * 13 + k * 29) % 17 / 17
      put(V(w * 0.3, h * 0.2, 0.05), CF((a - 0.5) * w * 0.7, ((k % 2) - 0.5) * h * 0.55, t / 2 + 0.06) * CFrame.Angles(math.rad(30 + 35 * a), math.rad(25 * k - 50), 0),
        RGB(64, 60, 52), Enum.Material.CorrodedMetal)
    end
    return out
  end
  -- 砖底下（贴着车身那一面）：焦黑的底板、熏黑的一圈
  put(V(w * 1.25, h * 1.25, 0.05), CF(0, 0, -t / 2 + 0.03), RGB(24, 22, 20), Enum.Material.Slate, 0.15)
  put(V(w * 0.92, h * 0.88, 0.09), CF(0, 0, -t / 2 + 0.07), RGB(40, 37, 33), Enum.Material.CorrodedMetal)
  -- 翻卷的钢皮（几片歪着的薄板）、两颗剩下的螺栓
  for k = 1, 3 do
    local a = (i * 13 + k * 29) % 17 / 17
    put(V(w * 0.22, h * 0.18, 0.04), CF((a - 0.5) * w * 0.8, ((k % 2) - 0.5) * h * 0.6, -t / 2 + 0.16) * CFrame.Angles(math.rad(35 + 30 * a), math.rad(20 * k), 0),
      RGB(70, 66, 58), Enum.Material.CorrodedMetal)
  end
  for sx = -1, 1, 2 do
    put(V(0.12, 0.15, 0.15), CF(sx * (w / 2 - 0.2), h / 2 - 0.17, -t / 2 + 0.12), RGB(44, 42, 38), Enum.Material.Metal)
  end
  return out
end

-- 静止的样子（炮塔朝前、炮平着）：把 build 出来的零件摆到车的底座系（科技树资料卡的装甲查看器用；车库 Garage.lua 里有一份一样的）
function VehModels.pose(M, d)
  local tp = M.tpiv or (d.turret and d.turret.pivot) or V()
  local tF = CF(tp)
  local gF = tF * CF(M.gpiv or (d.gun and d.gun.pivot) or V())
  local rF = M.rpiv and (tF * CF(M.rpiv)) or tF
  local rgF = (M.rpiv and M.rgpiv) and (rF * CF(M.rgpiv)) or rF
  local kF = M.kpiv and (tF * CF(M.kpiv)) or tF
  for _, it in ipairs(M.parts) do
    local p, grp, off, idx = it[1], it[2], it[3], it[4]
    local cf
    if grp == "turret" then cf = tF * off
    elseif grp == "gun" then cf = gF * off
    elseif grp == "rws" then cf = rF * off
    elseif grp == "rwg" then cf = rgF * off
    elseif grp == "las" then cf = tF * CF(M.laspiv) * off
    elseif grp == "lah" then cf = tF * CF(M.laspiv) * CF(M.lahpiv) * off
    elseif grp == "aps" then cf = tF * ((M.apsPiv and M.apsPiv[idx]) or CF()) * off   -- Trophy 发射器（不转）
    elseif grp == "kit" then cf = kF * off
    elseif grp == "wheel" then
      local w = M.wheels[idx]
      cf = w and (CF(w.x, w.r, w.z) * off) or off
    else cf = off end
    p.CFrame = cf
  end
  return tp
end

return VehModels