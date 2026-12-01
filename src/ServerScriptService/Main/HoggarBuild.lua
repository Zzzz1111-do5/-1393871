-- 全面大战场：阿哈加尔（MapHoggar.lua）开服时盖的东西——都是零件拼的（不导入模型：雪山图太卡，用户 12-01「删掉」）
--   · 房子（Map.BLD）：平顶土坯房（泥砖墙、女儿墙、几个小窗、木门、屋顶的排水木槽）、两层的带屋顶小间、塌了的半截墙废墟、
--     土堡村的清真寺和宣礼塔、阿塞克雷姆的石砌隐修所、坝下泵房、法式老堡（四面土墙、四角堡楼）、图阿雷格人的皮帐篷；炸多了照样塌（World 的 BldBase）
--   · 阿塞克雷姆（B）的气象雷达塔（天线会转）、大坝（D：干涸水库西头的混凝土坝、两座取水塔、压力水管）、老堡（E）门外的检查站
--   · 据点外围的反坦克墩、钢刺猬，土堡村广场的路灯
--   · 打过仗的痕迹（Map.PROPS）：沙袋墙、铁丝网、菜园的土墙、电线杆、柴堆、椰枣叶垛、军车残骸的碰撞盒；废弃的民用车（Map.CIV）
--   · 交战区四周看不见的墙（只挡人和车；飞机、子弹、炮弹照样过去）
local RS = game:GetService("ReplicatedStorage")
local Map = require(RS:WaitForChild("Map"))

local HoggarBuild = {}

local V, CF, RGB, MAT = Vector3.new, CFrame.new, Color3.fromRGB, Enum.Material
local CYL = Enum.PartType.Cylinder
local UP = CFrame.Angles(0, 0, math.pi / 2)   -- 圆柱的轴在 X：立起来

-- 土坯的几种颜色（阿哈加尔一带的泥砖：赭红、土黄、灰褐），木头、石头、混凝土
local ADOBE = { RGB(176, 128, 88), RGB(186, 142, 100), RGB(160, 116, 82), RGB(170, 136, 104), RGB(150, 110, 80) }
local ADOBE_D = RGB(128, 92, 64)
local LOG = RGB(98, 72, 50)
local LOG2 = RGB(78, 58, 42)
local STONE = RGB(112, 98, 86)
local CONC = RGB(166, 158, 146)
local BURNT = RGB(42, 36, 32)
local DOOR = RGB(70, 52, 40)
local DARK = RGB(30, 24, 20)

function HoggarBuild.build(World, root, G)
  local part, cyl = World.part, World.cyl
  local PL = Map.PLAIN
  local function folder(name, parent)
    local f = Instance.new("Folder")
    f.Name = name
    f.Parent = parent
    return f
  end
  local function slab(m, size, cf, col, mat, shape) return part(m, size, cf, col, mat, shape, true) end
  local function deco(m, size, cf, col, mat, shape) return part(m, size, cf, col, mat, shape) end
  local function wedge(m, size, cf, col, mat, solid)
    local w = Instance.new("WedgePart")
    w.Anchored, w.Size, w.CFrame, w.Color, w.Material = true, size, cf, col, mat or MAT.SmoothPlastic
    if not solid then w.CanCollide, w.CanQuery, w.CanTouch = false, false, false end
    w.Parent = m
    return w
  end
  local function atomic(m) pcall(function() m.ModelStreamingMode = Enum.ModelStreamingMode.Atomic end) end
  local function gy(x, z) return Map.ground(x, z) end
  local sf = folder("Hoggar", root)
  local nParts0 = 0

  ---------------------------------------------------------------- 房子

  local bf = folder("Buildings", sf)
  local function rnd(b, k) return ((b.sd * 9301 + k * 49297) % 233280) / 233280 end
  local function tag(m, b, base, w, h, d, kind)
    m:SetAttribute("Bld", kind)
    m:SetAttribute("BldBase", base)
    m:SetAttribute("BldSize", V(w, h, d))
    m:SetAttribute("CityIdx", b.id)   -- 塌了以后电脑车的视线不再算它（Map.lineClear）
    pcall(function() game:GetService("CollectionService"):AddTag(m, "Bld") end)   -- 客户端按距离开关影子（Perf.lua）
    atomic(m)
    m.Parent = bf
  end
  local function adobeCol(b) return ADOBE[1 + math.floor(rnd(b, 1) * #ADOBE) % #ADOBE] end
  local function footBase(b)
    local y = math.min(gy(b.x, b.z), gy(b.x - b.w / 2, b.z - b.d / 2), gy(b.x + b.w / 2, b.z + b.d / 2),
      gy(b.x - b.w / 2, b.z + b.d / 2), gy(b.x + b.w / 2, b.z - b.d / 2)) - 0.3
    return CF(b.x, y, b.z)
  end
  -- 墙上的小窗（深色的凹口）、门：贴在某一面
  local function holes(m, b, base, w, h, d, col)
    local nW = math.max(1, math.floor(w / 9))
    for i = 1, nW do
      if rnd(b, 30 + i) < 0.7 then
        local x = -w / 2 + (i - 0.5) * w / nW
        local y = (b.two and rnd(b, 40 + i) < 0.5) and h * 0.72 or h * 0.42
        deco(m, V(2.2, 2.6, 0.3), base * CF(x, y, -d / 2 - 0.1), DARK, MAT.SmoothPlastic).CastShadow = false
        if rnd(b, 50 + i) < 0.5 then deco(m, V(2.2, 2.6, 0.3), base * CF(-x, y, d / 2 + 0.1), DARK, MAT.SmoothPlastic).CastShadow = false end
      end
    end
    deco(m, V(4.2, 7, 0.4), base * CF((rnd(b, 60) - 0.5) * (w - 8), 3.5, -d / 2 - 0.2), DOOR, MAT.WoodPlanks).CastShadow = false
    -- 屋顶伸出来的排水木槽、墙头露出来的几根椽子
    for q = 1, 2 do
      deco(m, V(0.7, 0.7, 3.2), base * CF((rnd(b, 70 + q) - 0.5) * w * 0.8, h - 1.4, -d / 2 - 1.4), LOG, MAT.Wood).CastShadow = false
    end
  end
  -- 平顶土坯房：墙体（一整块）、女儿墙（四面一圈矮墙）、窗、门；两层的屋顶上再起一间小房（楼梯间）
  local function adobe(b)
    local m = Instance.new("Model")
    m.Name = "Bld_hog_" .. b.id
    local base = footBase(b)
    local w, d, h = b.w, b.d, b.h
    local col = adobeCol(b)
    slab(m, V(w, h, d), base * CF(0, h / 2, 0), col, MAT.Concrete)
    deco(m, V(w + 0.4, 1.4, d + 0.4), base * CF(0, 0.7, 0), ADOBE_D, MAT.Concrete).CastShadow = false   -- 墙根一圈颜色深（泛潮、溅的泥）
    local pw = 1.2
    for _, e in ipairs({ { 0, -d / 2 + pw / 2, w, pw }, { 0, d / 2 - pw / 2, w, pw }, { -w / 2 + pw / 2, 0, pw, d }, { w / 2 - pw / 2, 0, pw, d } }) do
      slab(m, V(e[3], 2.2, e[4]), base * CF(e[1], h + 1.1, e[2]), col, MAT.Concrete)
    end
    if b.two then
      local sw, sd2 = math.min(10, w * 0.4), math.min(9, d * 0.4)
      slab(m, V(sw, 8, sd2), base * CF(w * 0.22, h + 4, d * 0.18), col, MAT.Concrete)
      deco(m, V(3, 5.5, 0.3), base * CF(w * 0.22, h + 2.8, d * 0.18 - sd2 / 2 - 0.1), DOOR, MAT.WoodPlanks).CastShadow = false
    end
    holes(m, b, base, w, h, d, col)
    tag(m, b, base, w, h, d, "hog_adobe")
  end
  -- 废墟：勒脚、几截高高低低的残墙、焦黑的梁、一堆堆塌下来的泥砖（没有屋顶）
  local function ruin(b)
    local m = Instance.new("Model")
    m.Name = "Bld_hog_" .. b.id
    local base = footBase(b)
    local w, d, h = b.w, b.d, b.h
    local col = adobeCol(b)
    slab(m, V(w * 0.95, 1.6, d * 0.95), base * CF(0, 0.8, 0), ADOBE_D, MAT.Concrete)
    local walls = { { 0, -d * 0.45, w * 0.95, 1.8 }, { 0, d * 0.45, w * 0.95, 1.8 }, { -w * 0.45, 0, 1.8, d * 0.95 }, { w * 0.45, 0, 1.8, d * 0.95 } }
    for i, wl in ipairs(walls) do
      if rnd(b, i + 20) > 0.18 then
        -- 一面墙断成两三截，高矮不一
        local n = 2 + math.floor(rnd(b, i + 90) * 2)
        local along = (wl[3] > wl[4]) and wl[3] or wl[4]
        for q = 1, n do
          if rnd(b, i * 7 + q) > 0.2 then
            local hh = h * (0.3 + 0.75 * rnd(b, i * 11 + q))
            local seg = along / n * (0.6 + 0.35 * rnd(b, i * 13 + q))
            local off = -along / 2 + (q - 0.5) * along / n
            local sx, sz = (wl[3] > wl[4]) and seg or wl[3], (wl[3] > wl[4]) and wl[4] or seg
            local ox, oz = (wl[3] > wl[4]) and off or 0, (wl[3] > wl[4]) and 0 or off
            slab(m, V(sx, hh, sz), base * CF(wl[1] + ox, hh / 2, wl[2] + oz), col, MAT.Concrete)
          end
        end
      end
    end
    for q = 1, 2 do   -- 焦黑的梁斜插着
      deco(m, V(1.2, 1.2, d * 0.7), base * CF((rnd(b, q + 30) - 0.5) * w * 0.6, h * 0.25, 0) * CFrame.Angles(0.5 - rnd(b, q + 40), 0, 0), BURNT, MAT.Wood)
    end
    for q = 1, 3 do   -- 塌下来的泥砖堆
      wedge(m, V(w * 0.32, 2.5 + rnd(b, q + 50) * 3, d * 0.3), base * CF((rnd(b, q + 60) - 0.5) * w * 0.5, 2, (rnd(b, q + 70) - 0.5) * d * 0.5) * CFrame.Angles(0, rnd(b, q + 80) * 6.28, 0),
        col, MAT.Sandstone, true)
    end
    tag(m, b, base, w, h, d, "hog_ruin")
  end
  -- 清真寺：方的礼拜大殿、女儿墙上一排三角形的雉堞、正面一道拱门（深色的凹口）、屋顶一个矮穹顶
  local function mosque(b)
    local m = Instance.new("Model")
    m.Name = "Bld_hog_" .. b.id
    local base = footBase(b)
    local w, d, h = b.w, b.d, b.h
    local col = RGB(196, 160, 120)
    slab(m, V(w, h, d), base * CF(0, h / 2, 0), col, MAT.Concrete)
    for i = 0, math.floor(w / 4) - 1 do   -- 雉堞（南北两面）
      for _, sz in ipairs({ -1, 1 }) do
        wedge(m, V(2.4, 2.2, 1.2), base * CF(-w / 2 + 2 + i * 4, h + 1.1, sz * (d / 2 - 0.6)), col, MAT.Concrete, false)
      end
    end
    local dome = slab(m, V(16, 16, 16), base * CF(0, h + 1, 0), RGB(206, 176, 136), MAT.Concrete, Enum.PartType.Ball)
    dome.CastShadow = true
    slab(m, V(17, 2, 17), base * CF(0, h + 1, 0), col, MAT.Concrete)
    deco(m, V(8, 12, 0.4), base * CF(0, 6, d / 2 + 0.2), DARK, MAT.SmoothPlastic).CastShadow = false     -- 拱门（朝广场）
    for q = -2, 2 do
      if q ~= 0 then deco(m, V(2.4, 4, 0.4), base * CF(q * 8, h * 0.6, d / 2 + 0.2), DARK, MAT.SmoothPlastic).CastShadow = false end
    end
    tag(m, b, base, w, h, d, "hog_mosque")
  end
  -- 宣礼塔：方塔，往上一点点收，顶上一圈雉堞和小亭；夜里一盏灯
  local function minaret(b)
    local m = Instance.new("Model")
    m.Name = "Bld_hog_" .. b.id
    local base = footBase(b)
    local w, h = b.w, b.h
    local col = RGB(196, 160, 120)
    slab(m, V(w, h * 0.8, w), base * CF(0, h * 0.4, 0), col, MAT.Concrete)
    slab(m, V(w * 0.82, h * 0.2, w * 0.82), base * CF(0, h * 0.9, 0), col, MAT.Concrete)
    for _, o in ipairs({ { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } }) do
      wedge(m, V(2.2, 3, 2.2), base * CF(o[1] * (w * 0.41 - 1.1), h + 1.5, o[2] * (w * 0.41 - 1.1)), col, MAT.Concrete, false)
    end
    for q = 0, 3 do   -- 每一面一溜竖着的小窗
      deco(m, V(1.6, 3.4, 0.3), base * CF(0, h * (0.3 + q * 0.15), -w / 2 - 0.1), DARK, MAT.SmoothPlastic).CastShadow = false
    end
    World.light(m, base.Position + V(0, h + 2, 0), RGB(255, 210, 150), 0.9, 40, 1.3)
    tag(m, b, base, w, h, b.d, "hog_minaret")
  end
  -- 隐修所（阿塞克雷姆）：石砌的小礼拜堂、门上一个木十字
  local function chapel(b)
    local m = Instance.new("Model")
    m.Name = "Bld_hog_" .. b.id
    local base = footBase(b)
    local w, d, h = b.w, b.d, b.h
    slab(m, V(w, h, d), base * CF(0, h / 2, 0), STONE, MAT.Slate)
    slab(m, V(w + 1, 1.2, d + 1), base * CF(0, h + 0.6, 0), RGB(92, 80, 70), MAT.Slate)
    deco(m, V(4, 7, 0.4), base * CF(0, 3.5, -d / 2 - 0.2), DOOR, MAT.WoodPlanks).CastShadow = false
    deco(m, V(0.6, 5, 0.6), base * CF(0, h + 3.7, -d / 2 + 1.5), LOG, MAT.Wood)
    deco(m, V(3, 0.6, 0.6), base * CF(0, h + 5, -d / 2 + 1.5), LOG, MAT.Wood)
    tag(m, b, base, w, h, d, "hog_chapel")
  end
  -- 小屋（避难屋、检查站的岗房、营房）：石头墙、平顶、铁皮门
  local function hut(b)
    local m = Instance.new("Model")
    m.Name = "Bld_hog_" .. b.id
    local base = footBase(b)
    local w, d, h = b.w, b.d, b.h
    slab(m, V(w, h, d), base * CF(0, h / 2, 0), RGB(150, 128, 104), MAT.Concrete)
    slab(m, V(w + 1.2, 0.8, d + 1.2), base * CF(0, h + 0.4, 0), RGB(108, 104, 98), MAT.CorrodedMetal)
    deco(m, V(w + 0.3, 2.2, d * 0.5), base * CF(0, h * 0.58, 0), DARK, MAT.SmoothPlastic).CastShadow = false
    deco(m, V(4, 7, 0.3), base * CF(-w * 0.25, 3.5, -d / 2 - 0.15), RGB(84, 90, 86), MAT.CorrodedMetal).CastShadow = false
    tag(m, b, base, w, h, d, "hog_hut")
  end
  -- 泵房（坝下）：混凝土厂房、一排高窗、侧面两台变压器
  local function pump(b)
    local m = Instance.new("Model")
    m.Name = "Bld_hog_" .. b.id
    local base = footBase(b)
    local w, d, h = b.w, b.d, b.h
    slab(m, V(w, h, d), base * CF(0, h / 2, 0), CONC, MAT.Concrete)
    deco(m, V(w + 0.3, h * 0.3, d * 0.6), base * CF(0, h * 0.6, 0), RGB(40, 46, 50), MAT.Glass).Reflectance = 0.1
    for i = -1, 1, 2 do
      slab(m, V(8, 9, 6), base * CF(i * 14, 4.5, d / 2 + 10), RGB(92, 96, 88), MAT.Metal)
      deco(m, V(1, 6, 1), base * CF(i * 14, 12, d / 2 + 10), RGB(210, 200, 180), MAT.SmoothPlastic)
    end
    tag(m, b, base, w, h, d, "hog_pump")
  end
  -- 老堡的墙、堡楼：土坯墙（墙头一溜雉堞）、堡楼高出墙一截，带射击孔
  local function wall(b)
    local m = Instance.new("Model")
    m.Name = "Bld_hog_" .. b.id
    local base = footBase(b)
    local w, d, h = b.w, b.d, b.h
    local col = RGB(184, 138, 96)
    slab(m, V(w, h, d), base * CF(0, h / 2, 0), col, MAT.Concrete)
    local along = math.max(w, d)
    local n = math.floor(along / 5)
    for i = 0, n - 1 do
      local o = -along / 2 + 2.5 + i * 5
      local x, z = (w >= d) and o or 0, (w >= d) and 0 or o
      slab(m, V((w >= d) and 2.6 or d, 2.2, (w >= d) and d or 2.6), base * CF(x, h + 1.1, z), col, MAT.Concrete)
    end
    tag(m, b, base, w, h, d, "hog_wall")
  end
  local function tower(b)
    local m = Instance.new("Model")
    m.Name = "Bld_hog_" .. b.id
    local base = footBase(b)
    local w, d, h = b.w, b.d, b.h
    local col = RGB(176, 130, 90)
    slab(m, V(w, h, d), base * CF(0, h / 2, 0), col, MAT.Concrete)
    slab(m, V(w + 1.6, 2.4, d + 1.6), base * CF(0, h + 1.2, 0), col, MAT.Concrete)
    for _, f in ipairs({ { 0, -d / 2 - 0.1 }, { 0, d / 2 + 0.1 }, { -w / 2 - 0.1, 0 }, { w / 2 + 0.1, 0 } }) do
      deco(m, V((f[1] == 0) and 1.2 or 0.3, 2.6, (f[1] == 0) and 0.3 or 1.2), base * CF(f[1], h * 0.7, f[2]), DARK, MAT.SmoothPlastic).CastShadow = false
    end
    tag(m, b, base, w, h, d, "hog_tower")
  end
  -- 图阿雷格人的帐篷：几根木杆撑着一张赭红的皮顶（低低的一块），四周一圈草席
  local function tent(b)
    local m = Instance.new("Model")
    m.Name = "Bld_hog_" .. b.id
    local base = footBase(b)
    local w, d, h = b.w, b.d, b.h
    for _, o in ipairs({ { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 }, { 0, -1 }, { 0, 1 } }) do
      deco(m, V(0.6, h, 0.6), base * CF(o[1] * (w / 2 - 1), h / 2, o[2] * (d / 2 - 1)), LOG2, MAT.Wood)
    end
    slab(m, V(w, 0.6, d), base * CF(0, h, 0) * CFrame.Angles(0.04, 0, 0.03), RGB(128, 70, 48), MAT.Fabric)
    slab(m, V(w - 1, h * 0.55, 0.4), base * CF(0, h * 0.28, d / 2 - 1), RGB(176, 150, 104), MAT.Fabric)
    tag(m, b, base, w, h, d, "hog_tent")
  end
  local BUILDERS = { adobe = adobe, ruin = ruin, mosque = mosque, minaret = minaret, chapel = chapel, hut = hut, pump = pump, wall = wall, tower = tower, tent = tent }

  ---------------------------------------------------------------- 导入了 models/bld/desert.glb：摆 Sketchfab 上的写实模型（12-01 用户「交战区的各种你从sketchfeb找模型换上吧」）
  --   土坯房（一层 / 两层）、小屋、废墟、帐篷、清真寺：按这座的占地挑一个比例最合适的（缩放不出 0.7～1.5 倍，门窗不会大得离谱），长边对齐、
  --   随机掉个头；World.building 照 DesertMeta 拼原模型、加看不见的碰撞盒（挡人、挡车、挡子弹），炸多了照样塌（BldBase / BldSize）。
  --   没导入（Studio 里还没「导入 3D」这个文件）照旧零件拼。清真寺的模型自带一座方形宣礼塔：用了它就不再另立宣礼塔
  local DPOOL = {
    one = { "ds_h3", "ds_h4", "ds_h5", "ds_c4", "ds_c5", "ds_arab1", "ds_arab2", "ds_deco", "ds_mud" },
    two = { "ds_h1", "ds_h2", "ds_h6", "ds_c1", "ds_c2", "ds_stone", "ds_balc" },
    ruin = { "ds_ruin" }, tent = { "ds_tent" }, mosque = { "ds_mosque" },
  }
  local BM = World.BM or {}
  local mosqueModel = false
  local nImp = 0
  local function poolOf(b)
    if b.k == "adobe" then return b.two and DPOOL.two or DPOOL.one end
    if b.k == "hut" then return DPOOL.one end
    return DPOOL[b.k]
  end
  local function imported(b)
    local pool = poolOf(b)
    if not pool or not World.importedBld then return false end
    local L, S = math.max(b.w, b.d), math.min(b.w, b.d)
    local cands = {}
    for _, key in ipairs(pool) do
      local info = BM[key]
      if info and World.importedBld(key) then
        local sc = math.min(L / info.w, S / info.d)
        if b.k == "mosque" or b.k == "tent" or b.k == "ruin" then sc = math.clamp(sc, 0.4, 1.6) end
        if sc >= 0.7 and sc <= 1.5 or b.k == "mosque" or b.k == "tent" or b.k == "ruin" then
          -- 比例越接近 1、高越接近这座定的高越好
          local cost = math.abs(math.log(sc)) + 0.5 * math.abs(math.log(info.h * sc / math.max(b.h, 1)))
          table.insert(cands, { key = key, sc = sc, cost = cost })
        end
      end
    end
    if #cands == 0 then return false end
    table.sort(cands, function(a, c) return a.cost < c.cost end)
    local pick = cands[1 + math.floor(rnd(b, 61) * math.min(3, #cands)) % math.min(3, #cands)]
    -- 长边对齐（模型的长边在 X 上），一半掉个头
    local rot = (b.w >= b.d) and 0 or math.pi / 2
    if rnd(b, 62) < 0.5 then rot += math.pi end
    local lit = (b.k ~= "ruin" and b.k ~= "tent") and rnd(b, 63) < 0.18   -- 夜里五六户里一户门口亮着灯
    local ok, base, m = pcall(World.building, bf, pick.key, b.x, b.z, rot, { scale = pick.sc, noLight = not lit })
    if not ok or not m then return false end
    if not m:GetAttribute("Imported") then
      m:Destroy()
      return false
    end
    m.Name = "Bld_hog_" .. b.id
    m:SetAttribute("CityIdx", b.id)   -- 塌了以后电脑车的视线不再算它（Map.lineClear）
    m:SetAttribute("DesertModel", pick.key)
    if b.k == "mosque" then mosqueModel = true end
    nImp += 1
    return true
  end
  local nB = 0
  for _, b in ipairs(Map.BLD) do
    local ok, err = pcall(function()
      if b.k == "minaret" and mosqueModel then return end   -- 清真寺的模型自带宣礼塔
      if imported(b) then return end
      (BUILDERS[b.k] or adobe)(b)
    end)
    if not ok then warn("[阿哈加尔] 第 " .. b.id .. " 座（" .. tostring(b.k) .. "）出错：" .. tostring(err)) end
    nB += 1
    if nB % 12 == 0 then task.wait() end
  end
  local nModel = 0
  G.hoggarBuilt = function() return nB end   -- 测试用
  G.hoggarImported = function() return nImp, mosqueModel end   -- 测试用：几座摆的是导入的写实模型
  if nImp > 0 then print(string.format("[阿哈加尔] 房子里 %d 座摆的是导入的写实模型（models/bld/desert.glb）", nImp)) end

  ---------------------------------------------------------------- 绿洲（A）：一口井（石砌井台、木架辘轳）、几处灌溉渠的土埂

  local af = folder("Oasis", sf)
  do
    local P = Map.POINTS[1]
    local x, z = P.x + 40, P.z + 30
    if not Map.bldAt(x, z, 6) then
      local y = gy(x, z)
      cyl(af, 3, 9, CF(x, y + 1.5, z), STONE, MAT.Slate, true)
      deco(af, V(0.2, 7.2, 7.2), CF(x, y + 3.05, z) * UP, DARK, MAT.SmoothPlastic, CYL).CastShadow = false
      for _, sx in ipairs({ -1, 1 }) do deco(af, V(0.6, 7, 0.6), CF(x + sx * 4, y + 6, z), LOG, MAT.Wood) end
      deco(af, V(9, 0.7, 0.7), CF(x, y + 9.2, z), LOG, MAT.Wood)
    end
  end

  ---------------------------------------------------------------- 阿塞克雷姆（B）的气象雷达站：格构塔、塔顶的雷达天线（会转）、天线杆、沙袋

  local rf = folder("Radar", sf)
  do
    local P = Map.POINTS[2]
    local x, z = P.x + 30, P.z - 40
    local y = gy(x, z)
    local H = 46
    local m = Instance.new("Model")
    m.Name = "RadarTower"
    for _, o in ipairs({ { -5, -5 }, { 5, -5 }, { -5, 5 }, { 5, 5 } }) do
      slab(m, V(1.2, H, 1.2), CF(x + o[1], y + H / 2, z + o[2]), RGB(96, 100, 104), MAT.Metal)
    end
    for k = 1, 5 do   -- 横撑
      local yy = y + k * H / 6
      for _, o in ipairs({ { 0, -5, 10, 0.6 }, { 0, 5, 10, 0.6 }, { -5, 0, 0.6, 10 }, { 5, 0, 0.6, 10 } }) do
        deco(m, V(o[3], 0.6, o[4]), CF(x + o[1], yy, z + o[2]), RGB(96, 100, 104), MAT.Metal)
      end
    end
    slab(m, V(14, 1.2, 14), CF(x, y + H + 0.6, z), RGB(80, 84, 88), MAT.DiamondPlate)
    -- 天线：抛物面用一块弯不了的板凑——竖着的大板 + 背后的支架，绕塔中心转（Night.lua 的 spin）
    local dish = deco(m, V(22, 9, 1), CF(x, y + H + 7, z + 3) * CFrame.Angles(-0.25, 0, 0), RGB(214, 216, 220), MAT.SmoothPlastic)
    dish.CastShadow = true
    dish:SetAttribute("Anim", "spin")
    dish:SetAttribute("Spd", 0.12)
    dish:SetAttribute("Pivot", V(x, y + H + 7, z))
    local arm = deco(m, V(1, 1, 5), CF(x, y + H + 5, z + 1), RGB(70, 72, 76), MAT.Metal)
    arm:SetAttribute("Anim", "spin")
    arm:SetAttribute("Spd", 0.12)
    arm:SetAttribute("Pivot", V(x, y + H + 7, z))
    World.light(m, V(x, y + H + 13, z), RGB(255, 40, 40), 1.2, 16, 1.6):SetAttribute("Anim", "blink")
    atomic(m)
    m.Parent = rf
    -- 天线杆、发电机
    for _, o in ipairs({ { -90, 60, 30 }, { 120, -60, 24 } }) do
      local xx, zz = P.x + o[1], P.z + o[2]
      cyl(rf, o[3], 0.8, CF(xx, gy(xx, zz) + o[3] / 2, zz), RGB(120, 122, 124), MAT.Metal, true)
    end
    World.sandbags(rf, V(P.x, 0, P.z), 70, -0.6, 1.4, 3)
  end

  ---------------------------------------------------------------- 大坝（D）：干涸水库西头一道混凝土坝（坝顶走得了人）、两座取水塔（立在干了的库底）、压力水管

  local hf = folder("Hydro", sf)
  do
    local Lk = Map.LAKE   -- 水库在高台上（库底比谷底高 40 格，干了），坝挡在西头的豁口上，坝下是泵房（D）
    local x = Lk.damX
    local z0, z1 = Lk.z - Lk.damHalf, Lk.z + Lk.damHalf
    local top = Lk.y + 6
    local bot = Lk.foot - 6
    local m = Instance.new("Model")
    m.Name = "Dam"
    local L = z1 - z0
    slab(m, V(14, top - bot, L), CF(x, (top + bot) / 2, (z0 + z1) / 2), CONC, MAT.Concrete)
    for _, sx in ipairs({ -1, 1 }) do
      slab(m, V(0.8, 3, L), CF(x + sx * 6.6, top + 1.5, (z0 + z1) / 2), RGB(170, 168, 162), MAT.Concrete)
    end
    for _, zz in ipairs({ Lk.z - 120, Lk.z + 110 }) do   -- 取水塔（湖里）
      local tx = x + 40
      cyl(m, top + 8 - bot, 16, CF(tx, (top + 8 + bot) / 2, zz), RGB(150, 148, 142), MAT.Concrete, true)
      slab(m, V(30, 2, 4), CF(x + 22, top, zz), RGB(150, 148, 142), MAT.Concrete)   -- 栈桥
      World.light(m, V(tx, top + 9, zz), RGB(255, 210, 150), 0.8, 26, 1.2)
    end
    -- 压力水管：坝 → 厂房（两根粗管趴在坡上）
    local P = Map.POINTS[4]
    for _, dz in ipairs({ -12, 12 }) do
      local a = V(x - 8, top - 8, Lk.z + dz)
      local b2 = V(P.x - 160, Lk.foot + 6, P.z + 40 + dz)
      local mid = (a + b2) / 2
      local len = (b2 - a).Magnitude
      slab(m, V(len, 7, 7), CFrame.lookAt(mid, b2) * CFrame.Angles(0, math.pi / 2, 0), RGB(70, 76, 80), MAT.Metal, CYL)
    end
    atomic(m)
    m.Parent = hf
  end

  ---------------------------------------------------------------- 老堡（E）门外的检查站：栏杆、岗亭、水泥墩、沙袋

  local ef = folder("Checkpoint", sf)
  do
    local P = Map.POINTS[5]
    local x, z = P.x, P.z
    local y = gy(x, z)
    -- 栏杆横在主路上（红白的杆）
    slab(ef, V(2, 5, 2), CF(x - 22, y + 2.5, z), RGB(80, 84, 88), MAT.Metal)
    for i = 0, 5 do
      deco(ef, V(7, 0.8, 0.8), CF(x - 18.5 + i * 7, y + 4.5, z), (i % 2 == 0) and RGB(200, 40, 36) or RGB(236, 236, 236), MAT.SmoothPlastic)
    end
    -- 岗亭
    slab(ef, V(8, 9, 8), CF(x - 32, y + 4.5, z + 10), RGB(90, 98, 88), MAT.Concrete)
    deco(ef, V(8.3, 2.4, 8.3), CF(x - 32, y + 6, z + 10), RGB(40, 48, 54), MAT.Glass)
    World.light(ef, V(x - 32, y + 11, z + 10), RGB(255, 200, 140), 0.8, 30, 1.3)
    -- 路两边的水泥墩（之字形，车要减速绕）
    for i = 0, 5 do
      local zz = z - 60 + i * 24
      local xx = x + ((i % 2 == 0) and -9 or 9)
      slab(ef, V(12, 3.6, 2.6), CF(xx, gy(xx, zz) + 1.8, zz), RGB(176, 174, 166), MAT.Concrete)
    end
    World.sandbags(ef, V(x + 46, 0, z - 20), 14, -1.2, 1.2, 3)
    World.sandbags(ef, V(x - 52, 0, z - 30), 14, 1.9, 4.4, 3)
  end

  ---------------------------------------------------------------- 反坦克墩（据点外围几道，坦克的掩体）、钢刺猬

  local tf = folder("Obstacles", sf)
  do
    local R = Random.new(9127)
    local lines = {
      { Map.POINTS[3].x - 420, Map.POINTS[3].z + 380, 0.5 },    -- 土堡村西南
      { Map.POINTS[3].x + 460, Map.POINTS[3].z - 320, -0.6 },   -- 土堡村东北
      { Map.POINTS[5].x - 300, Map.POINTS[5].z + 420, 0.1 },    -- 老堡南边
      { Map.POINTS[1].x + 380, Map.POINTS[1].z - 300, 1.2 },    -- 绿洲北边
    }
    for _, ln in ipairs(lines) do
      local cx, cz, a = ln[1], ln[2], ln[3]
      for i = -6, 6 do
        local x, z = cx + math.cos(a) * i * 9, cz + math.sin(a) * i * 9
        if not Map.onRoad(x, z, 4) and Map.riverDist(x, z) > 100 and not Map.bldAt(x, z, 6) then
          local y = gy(x, z)
          local p = slab(tf, V(4.6, 4.4, 4.6), CF(x, y + 1.9, z) * CFrame.Angles(0, a + R:NextNumber(-0.2, 0.2), R:NextNumber(-0.08, 0.08)), RGB(170, 168, 160), MAT.Concrete)
          p.CastShadow = true
        end
      end
      task.wait()
    end
    -- 钢刺猬：三根角钢交叉（散在锯木厂、水电站外围）
    for _, c in ipairs({ { Map.POINTS[1].x - 300, Map.POINTS[1].z - 260 }, { Map.POINTS[4].x - 360, Map.POINTS[4].z + 260 }, { Map.POINTS[2].x + 380, Map.POINTS[2].z + 120 } }) do
      for k = 1, 8 do
        local x, z = c[1] + R:NextNumber(-90, 90), c[2] + R:NextNumber(-60, 60)
        if not Map.onRoad(x, z, 4) and not Map.bldAt(x, z, 6) then
          local y = gy(x, z) + 2.2
          local yaw = R:NextNumber(0, math.pi)
          for q = 0, 2 do
            local r = CFrame.Angles(0, yaw, 0) * ((q == 0) and CFrame.Angles(math.rad(54.7), math.rad(45), 0)
              or (q == 1) and CFrame.Angles(math.rad(54.7), math.rad(-45), 0) or CFrame.Angles(0, 0, math.rad(90)))
            slab(tf, V(0.7, 0.7, 7.5), CF(x, y, z) * r, RGB(58, 52, 48), MAT.CorrodedMetal)
          end
        end
      end
    end
  end

  ---------------------------------------------------------------- 土堡村集市广场的路灯（夜里一圈亮着）

  local lf = folder("Lamps", sf)
  do
    for k = 0, 9 do
      local a = k / 10 * math.pi * 2
      local x, z = math.cos(a) * 120, math.sin(a) * 100
      if not Map.bldAt(x, z, 3) then
        local y = gy(x, z)
        slab(lf, V(0.8, 14, 0.8), CF(x, y + 7, z), RGB(40, 42, 44), MAT.Metal)
        World.light(lf, V(x, y + 14.4, z), RGB(255, 196, 132), 1, 36, 1.4)
      end
    end
  end

  ---------------------------------------------------------------- 打过仗的痕迹（Map.PROPS，用户 11-27「弹坑、战壕、沙袋、篱笆、电线杆、车辆残骸、木料堆都很少」）：
  --   沙袋墙（战壕胸墙上的射击位）、铁丝网（壕前）、木篱笆（农庄一圈，有的倒了）、电线杆和电线（主路边，据点附近的打歪了）、
  --   木料堆、干草垛、车辆残骸的碰撞盒（残骸的样子：Client/SnowLook.lua 用真车模型烧黑）。弹坑、战壕本身挖在地形里（MapSnow）
  local PR = Map.PROPS
  if PR then
    local wfold = folder("War", sf)
    local SAND, SAND2 = RGB(146, 130, 100), RGB(118, 104, 80)
    local WOOD, WOOD2 = RGB(92, 70, 52), RGB(70, 54, 42)
    local n0 = 0
    -- 沙袋墙：两层，两头按地面高低斜着放；顶上一层雪
    for i, sb in ipairs(PR.sandbag) do
      local x, z, yaw, len = sb[1], sb[2], sb[3], sb[4]
      local ux, uz = -math.sin(yaw) , -math.cos(yaw)
      local ya, yb = gy(x - ux * len / 2, z - uz * len / 2), gy(x + ux * len / 2, z + uz * len / 2)
      local base = CFrame.lookAt(V(x, (ya + yb) / 2, z), V(x + ux, (ya + yb) / 2 + (yb - ya) / len, z + uz))
      slab(wfold, V(3.4, 1.7, len), base * CF(0, 0.6, 0), SAND, MAT.Fabric)
      slab(wfold, V(2.9, 1.5, len - 1.6), base * CF(0, 2.1, 0.4), SAND2, MAT.Fabric)
      n0 += 3
      if i % 10 == 0 then task.wait() end
    end
    -- 铁丝网：每 16 格一根木桩，两道铁丝（照地面一段段接）
    local WIRE = RGB(58, 56, 54)
    for i, w in ipairs(PR.wire) do
      local ax, az, bx, bz = w[1], w[2], w[3], w[4]
      local L = math.sqrt((bx - ax) ^ 2 + (bz - az) ^ 2)
      local nb = math.max(1, math.floor(L / 16))
      local prev = nil
      for q = 0, nb do
        local t = q / nb
        local x, z = ax + (bx - ax) * t, az + (bz - az) * t
        local y = gy(x, z)
        local top = V(x, y + 4, z)
        deco(wfold, V(0.45, 4.4, 0.45), CF(x, y + 2, z) * CFrame.Angles((q % 2) * 0.12 - 0.06, 0, 0.08), WOOD2, MAT.Wood)
        if prev then
          for _, hh in ipairs({ 1.3, 3.3 }) do
            local a, b2 = prev + V(0, hh - 4, 0), top + V(0, hh - 4, 0)
            local d = (b2 - a).Magnitude
            deco(wfold, V(0.12, 0.12, d), CFrame.lookAt((a + b2) / 2, b2), WIRE, MAT.Metal).CastShadow = false
          end
        end
        prev = top
        n0 += 3
      end
      if i % 8 == 0 then task.wait() end
    end
    -- 菜园、田边的土墙：每段 20 格一截矮泥墙（一米多高，顺着地面斜），塌了的那段只剩半截
    for i, f in ipairs(PR.fence) do
      local ax, az, bx, bz, broken = f[1], f[2], f[3], f[4], f[5]
      local ya, yb = gy(ax, az), gy(bx, bz)
      local a, b2 = V(ax, ya, az), V(bx, yb, bz)
      local d = (b2 - a).Magnitude
      local hh = (broken == 1) and 1.6 or 4.2
      local p = slab(wfold, V(1.8, hh, d + 0.6), CFrame.lookAt((a + b2) / 2, b2) * CF(0, hh / 2 - 0.4, 0), ADOBE[1 + (i % #ADOBE)], MAT.Concrete)
      p.CastShadow = i % 3 == 0
      n0 += 1
      if i % 30 == 0 then task.wait() end
    end
    -- 电线杆：木杆、横担；歪了的不挂线
    local tops = {}
    for i, pl in ipairs(PR.pole) do
      local x, z, yaw, tilt = pl[1], pl[2], pl[3], pl[4]
      local y = gy(x, z)
      local base = CF(x, y - 1.5, z) * CFrame.Angles(0, yaw, 0) * CFrame.Angles(tilt, 0, tilt * 0.5)
      cyl(wfold, 36, 1.1, base * CF(0, 18, 0), RGB(84, 66, 50), MAT.Wood, false)
      deco(wfold, V(9, 0.7, 0.7), base * CF(0, 33.5, 0), RGB(84, 66, 50), MAT.Wood)
      tops[i] = { base * CF(-3.8, 34.2, 0), base * CF(0, 34.2, 0), base * CF(3.8, 34.2, 0) }
      n0 += 2
      if i % 20 == 0 then task.wait() end
    end
    for i, ww in ipairs(PR.wires) do
      local A, B = tops[ww[1]], tops[ww[2]]
      if A and B then
        for k = 1, 3 do
          local a, b2 = A[k].Position, B[k].Position
          local mid = (a + b2) / 2 - V(0, 1.6, 0)   -- 往下垂一点：两段折线
          for _, sgm in ipairs({ { a, mid }, { mid, b2 } }) do
            local d = (sgm[2] - sgm[1]).Magnitude
            deco(wfold, V(0.14, 0.14, d), CFrame.lookAt((sgm[1] + sgm[2]) / 2, sgm[2]), RGB(36, 36, 38), MAT.Metal).CastShadow = false
          end
        end
        n0 += 6
      end
      if i % 20 == 0 then task.wait() end
    end
    -- 木料堆、干草垛
    for i, lg in ipairs(PR.logs) do
      local x, z, yaw, nl = lg[1], lg[2], lg[3], lg[4]
      local y = gy(x, z)
      local base = CF(x, y, z) * CFrame.Angles(0, yaw, 0)
      local L = 22 + (i % 5) * 3
      for row = 0, nl - 1 do
        for q = 0, nl - 1 - row do
          local p = slab(wfold, V(L, 2.8, 2.8), base * CF(0, 1.3 + row * 2.4, (q - (nl - 1 - row) / 2) * 2.9), (q % 2 == 0) and RGB(110, 80, 56) or RGB(96, 70, 50), MAT.Wood, CYL)
          p.CastShadow = row == nl - 1
          n0 += 1
        end
      end
      if i % 6 == 0 then task.wait() end
    end
    for _, hy in ipairs(PR.hay) do
      local x, z = hy[1], hy[2]
      local y = gy(x, z)
      for k = 0, 1 do
        local p = slab(wfold, V(5, 6.5, 6.5), CF(x + k * 7, y + 3, z) * UP * CFrame.Angles(0, 0, 0), RGB(150, 118, 70), MAT.Fabric, CYL)
        p.CastShadow = true
        n0 += 2
      end
    end
    -- 车辆残骸的碰撞盒（看不见：挡车、挡子弹，样子是客户端画的真车模型）
    local okM, IM = pcall(function() return require(RS:WaitForChild("ImportedMeta", 5)) end)
    for _, w in ipairs(PR.wreck) do
      local x, z, yaw, key = w[1], w[2], w[3], w[4]
      local info = okM and IM and IM.m and IM.m[key]
      local W, H, L = 13, 9, 26
      if info then W, H, L = info.w * 0.92, info.h * 0.8, info.len * 0.85 end
      local y = gy(x, z)
      local p = slab(wfold, V(W, H, L), CF(x, y + H / 2 - 0.6, z) * CFrame.Angles(0, yaw, 0), RGB(40, 36, 34), MAT.CorrodedMetal)
      p.Transparency = 1
      p.Name = "Wreck_" .. key
      n0 += 1
    end
    print(string.format("[阿哈加尔] 打过仗的痕迹：沙袋墙 %d 段、铁丝网 %d 道、土墙 %d 段、电线杆 %d 根、柴堆 %d、椰枣叶垛 %d、残骸 %d 辆（%d 个零件）；弹坑 %d 个、战壕 %d 条",
      #PR.sandbag, #PR.wire, #PR.fence, #PR.pole, #PR.logs, #PR.hay, #PR.wreck, n0, #(Map.CRATERS or {}), #(Map.TRENCH or {})))
    G.hoggarWar = function() return { parts = n0, wrecks = #PR.wreck, craters = #(Map.CRATERS or {}), trenches = #(Map.TRENCH or {}) } end   -- 测试用
  end

  ---------------------------------------------------------------- 废弃的车（Map.CIV：民用车、卡车、客车、拖拉机、铁路车皮、机车、飞机残骸）：
  --   导入了 models/bld/wrecks.glb 就摆原模型（World.building 照元数据拼，再整个转到贴着坡、按摆法侧翻 / 前倾），一个看不见的碰撞盒挡车挡子弹；
  --   没导入按同样的长宽高用零件拼一辆（车身、驾驶室、车轮）。都不会被炸塌（不带 BldBase）
  local cvf = folder("Wrecks", sf)
  local nCiv, nCivModel = 0, 0
  do
    local COLS = { wk_bmw = RGB(96, 82, 60), wk_fiat = RGB(110, 70, 48), wk_hatch = RGB(186, 180, 170), wk_suv = RGB(40, 44, 58), wk_uaz = RGB(84, 90, 66),
      wk_gaz66 = RGB(76, 84, 62), wk_ural = RGB(78, 84, 64), wk_kamaz = RGB(80, 88, 66), wk_bus = RGB(56, 92, 86), wk_tractor = RGB(48, 84, 150),
      wk_boxcar = RGB(118, 62, 42), wk_hopper = RGB(36, 36, 38), wk_loco = RGB(40, 92, 56), wk_plane = RGB(170, 172, 168) }
    for i, c in ipairs(Map.CIV or {}) do
      local D = Map.CIV_DIMS[c.k]
      local L, W, H = D[1] * c.s, D[2] * c.s, D[3] * c.s
      -- 贴着坡：前后、左右各取一点地面高，车身跟着倾；再按摆法侧翻（r，绕车身长轴）、前倾（p）
      local ax = V(math.cos(c.a), 0, -math.sin(c.a))          -- 车身长边（模型 X 轴）
      local az = V(math.sin(c.a), 0, math.cos(c.a))           -- 模型 Z 轴
      local function g(v) return V(v.X, gy(v.X, v.Z), v.Z) end
      local ctr = V(c.x, 0, c.z)
      local pF, pB = g(ctr + ax * L * 0.4), g(ctr - ax * L * 0.4)
      local pR, pL = g(ctr + az * W * 0.4), g(ctr - az * W * 0.4)
      local xA = (pF - pB).Unit
      local zA = (pR - pL).Unit
      local up = zA:Cross(xA).Unit
      if up.Y < 0 then up = -up end
      local yMid = (pF.Y + pB.Y + pR.Y + pL.Y) / 4
      local cf = CFrame.fromMatrix(V(c.x, yMid, c.z), xA, up) * CFrame.Angles(c.r, 0, c.p)
      -- 侧翻、前倾以后最低的那个角贴地（再按 y 往下埋一点）
      local lowY = math.huge
      for _, sx in ipairs({ -0.5, 0.5 }) do
        for _, sy in ipairs({ 0, 1 }) do
          for _, sz in ipairs({ -0.5, 0.5 }) do
            local pw = cf * V(sx * L, sy * H, sz * W)
            lowY = math.min(lowY, pw.Y - gy(pw.X, pw.Z))
          end
        end
      end
      cf = CF(0, -lowY - 0.3 + (c.y or 0), 0) * cf
      local done = false
      if World.importedBld and World.importedBld(c.k) then
        local base0, m = World.building(cvf, c.k, c.x, c.z, c.a, { scale = c.s, noLight = true, coll = { { 0, 0.45, 0, 0.92, 0.88, 0.92 } } })
        if m and m:GetAttribute("Imported") then
          local T = cf * base0:Inverse()
          for _, p in ipairs(m:GetDescendants()) do
            if p:IsA("BasePart") then p.CFrame = T * p.CFrame end
          end
          m:SetAttribute("BldBase", nil)   -- 车不被炸塌
          m:SetAttribute("BldSize", nil)
          m.Name = "Civ_" .. c.k .. "_" .. i
          nCivModel += 1
          done = true
        elseif m then
          m:Destroy()
        end
      end
      if not done then   -- 没导入：零件拼
        local m = Instance.new("Model")
        m.Name = "Civ_" .. c.k .. "_" .. i
        local col = COLS[c.k] or RGB(90, 84, 76)
        local rail = c.k == "wk_boxcar" or c.k == "wk_hopper" or c.k == "wk_loco"
        if c.k == "wk_plane" then
          slab(m, V(L * 0.92, H * 0.5, W * 0.45), cf * CF(0, H * 0.35, 0), col, MAT.CorrodedMetal)
          slab(m, V(L * 0.2, H * 0.6, 1), cf * CF(-L * 0.4, H * 0.7, 0), col, MAT.CorrodedMetal)
        else
          local bodyH = rail and H * 0.7 or H * 0.45
          slab(m, V(L * 0.96, bodyH, W * 0.92), cf * CF(0, (rail and H * 0.25 or H * 0.2) + bodyH / 2, 0), col, MAT.CorrodedMetal)
          if not rail then   -- 驾驶室 / 车厢上半截
            local cabL = (c.k == "wk_bus") and L * 0.94 or L * 0.42
            local cabX = (c.k == "wk_bus") and 0 or L * 0.2
            slab(m, V(cabL, H * 0.4, W * 0.86), cf * CF(cabX, H * 0.2 + bodyH + H * 0.2, 0), RGB(28, 30, 32), MAT.CorrodedMetal)
          end
          for _, wx in ipairs({ -0.33, 0.33 }) do
            for _, wz in ipairs({ -0.42, 0.42 }) do
              local p = slab(m, V(rail and 1 or W * 0.16, H * 0.24, H * 0.24), cf * CF(wx * L, H * 0.12, wz * W), RGB(22, 22, 24), MAT.SmoothPlastic, Enum.PartType.Cylinder)
              p.CFrame = cf * CF(wx * L, H * 0.12, wz * W) * CFrame.Angles(0, math.pi / 2, 0)
            end
          end
        end
        atomic(m)
        m.Parent = cvf
      end
      nCiv += 1
      if i % 6 == 0 then task.wait() end
    end
    print(string.format("[阿哈加尔] 废弃的车 %d 辆（导入的模型 %d 辆）", nCiv, nCivModel))
    G.hoggarCiv = function() return { n = nCiv, model = nCivModel } end   -- 测试用
  end

  ---------------------------------------------------------------- 交战区四周看不见的墙：只挡人、车（飞机是锚住的、子弹炮弹是射线，都过得去）
  --   用户 11-27「河谷可能成狙击走廊」：墙沿着谷边（valleyD = 0.97）围一圈——谷两侧抬起来的山麓在墙外面，车开不上去居高临下打整个谷
  --   12-01：交战区 6 × 6 公里（±8400 格上下）；墙只立到离地一千来格（−60～1140：里面最高的台地、山包两百格出头）——
  --   天上什么都没有（「天上有空气墙会撞死飞机」：飞机本来就穿得过，跳伞的人也不会挂在半空的墙上）
  local wf = folder("Bounds", sf)
  do
    local VB = Map.BOUND or 0.97
    local top = 0
    local function wallSeg(a, b2)
      local mid = (a + b2) / 2
      local L = (b2 - a).Magnitude
      if L < 1 then return end
      for y0 = -60, top, 1200 do
        local p = part(wf, V(4, 1200, L + 4), CFrame.lookAt(V(mid.X, y0 + 600, mid.Z), V(b2.X, y0 + 600, b2.Z)), RGB(255, 255, 255), MAT.SmoothPlastic, nil, true)
        p.Transparency = 1
        p.CanQuery, p.CanTouch, p.CastShadow = false, false, false
        p.Name = "Bound"
      end
    end
    -- 边界线：按 z 一段段找谷边（左右两边各二分查 valleyD = VB）
    local function edgeX(z, sgn)
      local lo, hi = 0, 12000
      local cx = Map.valleyX(z)
      for _ = 1, 22 do
        local mid = (lo + hi) / 2
        if Map.valleyD(cx + sgn * mid, z) < VB then lo = mid else hi = mid end
      end
      return cx + sgn * lo
    end
    local zEnd = 0
    do   -- 谷两头（z 方向）的边：中线上二分
      local lo, hi = 0, 14000
      for _ = 1, 22 do
        local mid = (lo + hi) / 2
        if Map.valleyD(Map.valleyX(mid), mid) < VB then lo = mid else hi = mid end
      end
      zEnd = lo
    end
    local L, Rr = {}, {}
    local n = math.floor(zEnd * 2 / 320)
    for i = 0, n do
      local z = -zEnd + i * (zEnd * 2 / n)
      table.insert(L, V(edgeX(z, -1), 0, z))
      table.insert(Rr, V(edgeX(z, 1), 0, z))
    end
    for i = 1, #L - 1 do
      wallSeg(L[i], L[i + 1])
      wallSeg(Rr[i], Rr[i + 1])
    end
    wallSeg(L[1], Rr[1])
    wallSeg(L[#L], Rr[#Rr])
  end

  local n = 0
  for _, d in ipairs(sf:GetDescendants()) do if d:IsA("BasePart") then n += 1 end end
  print(string.format("[阿哈加尔] 房子 %d 座；零件 %d 块", #Map.BLD, n - nParts0))
end

return HoggarBuild
