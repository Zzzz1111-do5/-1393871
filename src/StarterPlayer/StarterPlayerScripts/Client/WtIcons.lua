--!optimize 2
-- 全面大战场（客户端）——战雷式的兵种图标（用户 12-01「然后你把图标也和战雷对其」：吊舱 / 平显瞄准标记、地图上的载具图标、头顶标记和击杀提示、
--   武器栏 / 弹药 / 科技树都要）。战雷全游戏用同一套小图标表示兵种——科技树卡片、小地图、头顶标记、击杀栏、出击页都是它
--   （战雷的类名：轻型坦克、中型坦克、重型坦克、坦克歼击车、自行防空炮，战斗机、攻击机、轰炸机，直升机，舰船）。
--   这里自己画（线段、方块拼的，不上传图片）：地面车侧面剪影朝右（中坦 = 现代主战坦克；轻坦 = 步战车、侦察车、轻坦；歼击车没有炮塔、炮从车体伸出去；
--   防空车两根炮管斜着朝天；自行火炮一根长炮管抬起来），飞机俯视剪影机头朝上（战斗机后掠翼、攻击机平直翼带外挂、轰炸机大翼展四台发动机），
--   直升机侧面（旋翼、尾梁），船侧面，步兵一个小圆点，工事一个方框。
--   颜色按敌我（统一外观：自己白、自己人绿、敌人红——用户 11-21 不要蓝色，所以不照战雷的蓝）。
--   G.unitClass(型号或实体模型) → 兵种键；G.unitGlyph(父, 兵种键, 边长像素, 颜色) → 画好的框；G.unitGlyphColor(框, 颜色) 换色
local RS = game:GetService("ReplicatedStorage")

local WtIcons = {}

function WtIcons.init(G)
  local VD = require(RS:WaitForChild("VehDefs"))
  local AD = require(RS:WaitForChild("AirDefs"))
  local TT = require(RS:WaitForChild("TechTree"))

  -- 兵种（战雷的类名对应的键）
  local TD = { su100 = true }                 -- 没有炮塔、炮从车体伸出去的
  local LIGHT = { m551 = true, bmpt = true }  -- 战雷算轻型坦克的坦克
  local cache = {}
  local function clsOfId(id)
    if type(id) ~= "string" or id == "" then return nil end
    if cache[id] ~= nil then return cache[id] or nil end
    local c = nil
    local vd = VD.get and VD.get(id)
    if vd then
      local cat = vd.cat
      if cat == "aa" then c = "spaa"
      elseif cat == "arty" then c = "arty"
      elseif cat == "apc" then c = "lt"
      elseif TD[id] then c = "td"
      elseif LIGHT[id] then c = "lt"
      else
        local it = TT.byVeh and TT.byVeh[id]
        c = (it and it.col == 3 and not (vd.L and vd.L > 21)) and "lt" or "mt"   -- 科技树「轻型 / 歼击车」那一列的小车算轻坦
      end
    else
      local ad = AD.get and AD.get(id)
      if ad then
        if ad.kind == "heli" then c = "heli"
        elseif ad.bomber then c = "bomber"
        else
          local it = TT.byVeh and TT.byVeh[id]
          c = (it and it.col == 3) and "attacker" or "fighter"   -- 科技树「攻击机 / 轰炸机」那一列
        end
      end
    end
    cache[id] = c or false
    return c
  end
  -- 型号 id、科技树键（tree.xxx 的 xxx）、或者 workspace.Ents 里的实体模型
  function G.unitClass(x)
    if typeof(x) == "Instance" then
      local id = x:GetAttribute("Model")
      local c = clsOfId(id)
      if c then return c end
      local cat = x:GetAttribute("Cat")
      if cat == "inf" then return "inf" end
      if cat == "ship" then return "ship" end
      if cat == "air" then return "fighter" end
      if cat == "fort" then return "fort" end
      return "mt"
    end
    if type(x) == "string" then
      local c = clsOfId(x)
      if c then return c end
      local it = TT.byKey and TT.byKey[x]
      if it then return clsOfId(it.play or it.veh or it.base or it.model) end
    end
    return nil
  end

  -- 图形：每种一组方块 { x, y, w, h, 转角, 圆角 }（框里的比例，0～1；转角度数绕方块中心）
  local SH = {
    mt = {   -- 中型坦克（主战坦克）：履带、车体、炮塔、炮管
      { 0.06, 0.62, 0.88, 0.15, 0, 0.5 }, { 0.10, 0.49, 0.80, 0.14 }, { 0.30, 0.36, 0.34, 0.14 }, { 0.62, 0.405, 0.36, 0.05 },
    },
    ht = {   -- 重型坦克：高车体、大炮塔、粗炮管
      { 0.04, 0.63, 0.92, 0.16, 0, 0.5 }, { 0.06, 0.45, 0.88, 0.19 }, { 0.24, 0.29, 0.42, 0.17 }, { 0.64, 0.35, 0.34, 0.065 },
    },
    lt = {   -- 轻型坦克（步战车、侦察车也算）：小车体、小炮塔、短炮
      { 0.14, 0.64, 0.72, 0.13, 0, 0.5 }, { 0.18, 0.52, 0.64, 0.13 }, { 0.36, 0.42, 0.24, 0.11 }, { 0.58, 0.455, 0.24, 0.04 },
    },
    td = {   -- 坦克歼击车：没炮塔，车体前面斜着收、长炮从车体伸出去
      { 0.06, 0.62, 0.88, 0.15, 0, 0.5 }, { 0.10, 0.43, 0.62, 0.20 }, { 0.62, 0.47, 0.18, 0.16, -38 }, { 0.66, 0.465, 0.34, 0.05 },
    },
    spaa = {   -- 自行防空炮：两根炮管斜着朝天
      { 0.10, 0.64, 0.80, 0.14, 0, 0.5 }, { 0.14, 0.51, 0.72, 0.14 }, { 0.34, 0.38, 0.30, 0.14 },
      { 0.50, 0.25, 0.34, 0.045, -42 }, { 0.54, 0.31, 0.34, 0.045, -42 },
    },
    arty = {   -- 自行火炮：大方炮塔、长炮管抬起来
      { 0.06, 0.64, 0.88, 0.14, 0, 0.5 }, { 0.10, 0.51, 0.80, 0.14 }, { 0.22, 0.34, 0.40, 0.18 }, { 0.52, 0.27, 0.44, 0.05, -26 },
    },
    fighter = {   -- 战斗机（俯视，机头朝上）：机身、后掠的主翼、平尾
      { 0.46, 0.06, 0.08, 0.86, 0, 0.5 }, { 0.17, 0.44, 0.36, 0.09, 26 }, { 0.47, 0.44, 0.36, 0.09, -26 },
      { 0.31, 0.80, 0.18, 0.06, 18 }, { 0.51, 0.80, 0.18, 0.06, -18 },
    },
    attacker = {   -- 攻击机：平直的主翼，翼下挂弹
      { 0.455, 0.08, 0.09, 0.84, 0, 0.5 }, { 0.06, 0.38, 0.88, 0.10 }, { 0.30, 0.80, 0.40, 0.07 },
      { 0.20, 0.50, 0.06, 0.10, 0, 0.5 }, { 0.74, 0.50, 0.06, 0.10, 0, 0.5 },
    },
    bomber = {   -- 轰炸机：粗机身、大翼展、四台发动机
      { 0.44, 0.05, 0.12, 0.90, 0, 0.5 }, { 0.02, 0.36, 0.96, 0.11 }, { 0.28, 0.82, 0.44, 0.07 },
      { 0.15, 0.30, 0.06, 0.13 }, { 0.30, 0.30, 0.06, 0.13 }, { 0.64, 0.30, 0.06, 0.13 }, { 0.79, 0.30, 0.06, 0.13 },
    },
    heli = {   -- 直升机（侧面，机头朝右）：旋翼、机身、尾梁、尾桨
      { 0.04, 0.26, 0.86, 0.04 }, { 0.45, 0.28, 0.04, 0.12 }, { 0.30, 0.38, 0.40, 0.24, 0, 0.45 },
      { 0.06, 0.45, 0.30, 0.06 }, { 0.04, 0.34, 0.05, 0.18 }, { 0.32, 0.68, 0.36, 0.03 },
    },
    ship = {   -- 舰船（侧面）：船体、舰桥、桅杆
      { 0.06, 0.56, 0.84, 0.14 }, { 0.84, 0.52, 0.14, 0.12, 30 }, { 0.36, 0.40, 0.26, 0.16 }, { 0.47, 0.22, 0.04, 0.20 },
    },
    inf = { { 0.32, 0.32, 0.36, 0.36, 0, 1 } },
    fort = { { 0.22, 0.30, 0.56, 0.40 } },
  }
  G.unitShapes = SH   -- 测试用
  local function block(parent, b, px, col)
    local f = Instance.new("Frame")
    f.Name = "G"
    f.BorderSizePixel = 0
    f.BackgroundColor3 = col
    f.AnchorPoint = Vector2.new(0.5, 0.5)
    f.Position = UDim2.fromScale(b[1] + b[3] / 2, b[2] + b[4] / 2)
    f.Size = UDim2.fromOffset(math.max(1, b[3] * px), math.max(1, b[4] * px))
    f.Rotation = b[5] or 0
    if b[6] then
      local c = Instance.new("UICorner")
      c.CornerRadius = UDim.new(b[6] >= 1 and 0.5 or b[6] * 0.5, 0)
      c.Parent = f
    end
    f.Parent = parent
    return f
  end
  -- 12-06（用户「飞机小图标太假」）：飞机的四种（战斗机、攻击机、轰炸机、直升机）上面那几根转过角度的细条拼出来一看就假——
  --   换成原模型的俯视剪影（ReplicatedStorage.AirTop 的 cls/<兵种><16 | 32>：战斗机苏-35、攻击机 A-10、轰炸机轰-6K、直升机 UH-60 + 四片桨叶），
  --   一张白图（ImageLabel，名字同方块叫 G），ImageColor3 染色；都是机头朝上的俯视——小地图上按航向转（Hud.lua）。图用不了退回方块拼的
  local AIRCLS = { fighter = true, attacker = true, bomber = true, heli = true }
  G.unitTopView = AIRCLS   -- 小地图：这几种按航向转
  local function airImg(box, cls, px, col)
    if not (AIRCLS[cls] and G.airTopOn) then return false end
    local im = Instance.new("ImageLabel")
    im.Name = "G"
    im.BackgroundTransparency = 1
    im.BorderSizePixel = 0
    im.Size = UDim2.fromScale(1, 1)
    im.ImageColor3 = col or Color3.new(1, 1, 1)
    if not G.airTopOn(im, "cls/" .. cls .. ((px <= 16) and "16" or "32")) then   -- 小地图 13、科技树 12 / 14、击杀栏 16 用 16 像素那套；头顶标记 20 用 32 的缩小
      im:Destroy()
      return false
    end
    im.Parent = box
    return true
  end
  local function fill(box, cls, px, col)
    if airImg(box, cls, px, col) then return end
    for _, b in ipairs(SH[cls] or SH.mt) do block(box, b, px, col or Color3.new(1, 1, 1)) end
  end
  function G.unitGlyph(parent, cls, px, col, name)
    local box = Instance.new("Frame")
    box.Name = name or "UnitGlyph"
    box.BackgroundTransparency = 1
    box.BorderSizePixel = 0
    box.Size = UDim2.fromOffset(px, px)
    box:SetAttribute("Cls", cls)
    fill(box, cls, px, col)
    box.Parent = parent
    return box
  end
  -- 上次给这个框上的颜色、透明度：一样就不再翻一遍子元素（小地图上每个点每帧都调；12-02 卡顿排查）
  local lastCol, lastTr = setmetatable({}, { __mode = "k" }), setmetatable({}, { __mode = "k" })
  function G.unitGlyphColor(box, col, tr)
    if lastCol[box] == col and (tr == nil or lastTr[box] == tr) then return end
    for _, f in ipairs(box:GetChildren()) do
      if f:IsA("ImageLabel") then
        f.ImageColor3 = col
        if tr then f.ImageTransparency = tr end
      elseif f:IsA("Frame") then
        f.BackgroundColor3 = col
        if tr then f.BackgroundTransparency = tr end
      end
    end
    lastCol[box] = col
    if tr then lastTr[box] = tr end
  end
  -- 换兵种（小地图的点一直留着，车换了兵种就重画）
  function G.unitGlyphSet(box, cls, px, col)
    if box:GetAttribute("Cls") == cls then return box end
    lastCol[box], lastTr[box] = nil, nil   -- 子元素重画了：颜色缓存作废
    for _, f in ipairs(box:GetChildren()) do f:Destroy() end
    box:SetAttribute("Cls", cls)
    box.Rotation = 0
    fill(box, cls, px, col)
    return box
  end
end

return WtIcons
