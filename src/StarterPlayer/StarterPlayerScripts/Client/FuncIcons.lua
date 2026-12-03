--!optimize 2
-- 动作栏里「功能」格子的图标（12-03 用户「载具工具列表显示不全 飞机要能显示所有按键的功能 包括坦克aa车」，
--   接着「我要让它像选择武器挂载的那样有图标」「而且要在武器的那一排」）：
--   起落架、减速板、雷达、吊舱、悬停、夜视、瞄准镜、测距……这些没有写实渲染图，这里用线段、圆环、方块画（白色单色剪影，同弹药栏退回剪影
--   那种样子），不上传图片、不用 EditableImage——什么时候都画得出来。
--   G.funcIcon(父, 名字, 边长像素) → 画好的框（32 × 32 的设计网格按边长缩放）；G.funcIconColor(框, 颜色, 透明度) 换色
--   G.FUNC_KEYS.air(st) / .tank(st)：这辆车有哪些功能格 { fn, key, label, on }（AirHud、WtTank 接在武器格后面）
local FuncIcons = {}

function FuncIcons.init(G)
  local WHITE = Color3.new(1, 1, 1)
  local function L(zh, en) return (G.L and G.L(zh, en)) or zh end

  -- 32 × 32 网格上的画法：{ 类型, 参数… }
  --   l 线（x1, y1, x2, y2, 粗）、o 圆环（cx, cy, r, 粗）、d 实心圆（cx, cy, r）、b 方框（x, y, w, h, 粗, 圆角）、r 实心块（x, y, w, h）、t 字（文字, 大小）
  local DEF = {
    fire = { { "l", 16, 27, 16, 7, 3 }, { "l", 10, 13, 16, 6, 3 }, { "l", 22, 13, 16, 6, 3 }, { "l", 12, 28, 14, 24, 2 }, { "l", 20, 28, 18, 24, 2 } },
    gear = { { "l", 16, 3, 16, 17, 3 }, { "l", 16, 8, 23, 4, 2 }, { "o", 16, 23, 6, 3 }, { "d", 16, 23, 1.6 } },
    airbrake = { { "l", 3, 20, 29, 20, 3 }, { "l", 14, 20, 21, 9, 3 }, { "l", 14, 20, 21, 28, 2 } },
    aoa = { { "t", "α", 26 }, { "l", 4, 27, 28, 27, 2 } },
    mouse = { { "b", 9, 4, 14, 24, 2, 7 }, { "l", 16, 4, 16, 13, 2 }, { "l", 9, 13, 23, 13, 2 } },
    hover = { { "o", 16, 16, 12, 2 }, { "t", "H", 17 } },
    lock = { { "l", 5, 5, 11, 5, 2 }, { "l", 5, 5, 5, 11, 2 }, { "l", 27, 5, 21, 5, 2 }, { "l", 27, 5, 27, 11, 2 },
      { "l", 5, 27, 11, 27, 2 }, { "l", 5, 27, 5, 21, 2 }, { "l", 27, 27, 21, 27, 2 }, { "l", 27, 27, 27, 21, 2 }, { "d", 16, 16, 2.5 } },
    next = { { "l", 7, 8, 15, 16, 3 }, { "l", 15, 16, 7, 24, 3 }, { "l", 16, 8, 24, 16, 3 }, { "l", 24, 16, 16, 24, 3 } },
    power = { { "o", 16, 17, 10, 3 }, { "r", 13, 2, 6, 10 }, { "l", 16, 3, 16, 15, 3 } },
    radar = { { "o", 16, 16, 12, 2 }, { "o", 16, 16, 6, 1.5 }, { "l", 16, 16, 25, 7, 2 }, { "d", 16, 16, 2 } },
    range = { { "o", 16, 16, 12, 2 }, { "o", 16, 16, 7, 2 }, { "d", 16, 16, 2.5 } },
    scan = { { "l", 16, 28, 5, 9, 2 }, { "l", 16, 28, 27, 9, 2 }, { "l", 5, 9, 27, 9, 2 }, { "l", 16, 28, 20, 9, 2 } },
    pod = { { "b", 5, 10, 22, 14, 2, 3 }, { "o", 16, 17, 4.5, 2 }, { "r", 9, 6, 7, 4 } },
    nv = { { "o", 10, 16, 6, 2.5 }, { "o", 22, 16, 6, 2.5 }, { "l", 15, 14, 17, 14, 2 }, { "d", 10, 16, 2 }, { "d", 22, 16, 2 } },
    bombsight = { { "o", 16, 14, 9, 2 }, { "l", 16, 3, 16, 25, 2 }, { "l", 5, 14, 27, 14, 2 }, { "l", 11, 23, 16, 29, 2 }, { "l", 21, 23, 16, 29, 2 } },
    release = { { "b", 5, 11, 6, 11, 2, 3 }, { "b", 13, 11, 6, 11, 2, 3 }, { "b", 21, 11, 6, 11, 2, 3 } },
    droptank = { { "b", 5, 7, 22, 9, 2, 5 }, { "l", 16, 18, 16, 29, 2 }, { "l", 11, 24, 16, 29, 2 }, { "l", 21, 24, 16, 29, 2 } },
    follow = { { "l", 6, 26, 22, 10, 3 }, { "l", 22, 10, 26, 6, 2 }, { "l", 8, 20, 12, 24, 2 }, { "l", 11, 28, 6, 26, 2 }, { "o", 24, 24, 4, 1.5 } },
    look = { { "b", 3, 10, 26, 12, 2, 6 }, { "d", 16, 16, 3.5 } },
    map = { { "b", 4, 7, 24, 18, 2, 1 }, { "l", 12, 7, 12, 25, 2 }, { "l", 20, 7, 20, 25, 2 } },
    exit = { { "b", 4, 5, 13, 22, 2, 1 }, { "l", 11, 16, 28, 16, 3 }, { "l", 23, 11, 28, 16, 3 }, { "l", 23, 21, 28, 16, 3 } },
    bail = { { "b", 5, 4, 22, 11, 2, 6 }, { "l", 6, 13, 16, 25, 1.5 }, { "l", 26, 13, 16, 25, 1.5 }, { "l", 16, 13, 16, 25, 1.5 }, { "d", 16, 27, 2.5 } },
    sight = { { "o", 16, 16, 11, 2 }, { "l", 16, 5, 16, 12, 2 }, { "l", 16, 20, 16, 27, 2 }, { "l", 5, 16, 12, 16, 2 }, { "l", 20, 16, 27, 16, 2 }, { "d", 16, 16, 1.6 } },
    optics = { { "b", 4, 6, 24, 16, 2, 2 }, { "l", 12, 27, 20, 27, 2 }, { "l", 16, 22, 16, 27, 2 }, { "d", 16, 14, 3 } },
    zoom = { { "o", 13, 13, 8, 3 }, { "l", 19, 19, 27, 27, 4 }, { "l", 10, 13, 16, 13, 2 }, { "l", 13, 10, 13, 16, 2 } },
    laser = { { "l", 4, 16, 28, 16, 2 }, { "l", 4, 11, 4, 21, 2 }, { "l", 28, 11, 28, 21, 2 }, { "d", 10, 16, 2.5 }, { "d", 22, 16, 2.5 } },
    ammo = { { "o", 16, 16, 10, 2.5 }, { "r", 20, 3, 9, 9 }, { "l", 22, 5, 27, 10, 3 }, { "l", 27, 10, 20, 11, 3 } },
    ladder = { { "l", 16, 3, 16, 29, 2 }, { "l", 10, 7, 22, 7, 2 }, { "l", 12, 13, 20, 13, 2 }, { "l", 10, 19, 22, 19, 2 }, { "l", 12, 25, 20, 25, 2 } },
    xray = { { "b", 4, 10, 24, 12, 2, 2 }, { "b", 10, 5, 12, 8, 1.5, 1 }, { "l", 4, 28, 28, 4, 1.5 } },
    plow = { { "l", 5, 10, 27, 10, 3 }, { "l", 8, 10, 8, 22, 2 }, { "l", 13, 10, 13, 22, 2 }, { "l", 19, 10, 19, 22, 2 }, { "l", 24, 10, 24, 22, 2 }, { "l", 16, 3, 16, 10, 3 } },
    hangar = { { "l", 3, 15, 16, 5, 3 }, { "l", 16, 5, 29, 15, 3 }, { "b", 8, 15, 16, 13, 2, 0 }, { "r", 13, 20, 6, 8 } },
  }

  local function seg(box, k, x1, y1, x2, y2, w)
    local dx, dy = (x2 - x1) * k, (y2 - y1) * k
    local len = math.sqrt(dx * dx + dy * dy)
    local f = Instance.new("Frame")
    f.Name = "Seg"
    f.BorderSizePixel = 0
    f.BackgroundColor3 = WHITE
    f.AnchorPoint = Vector2.new(0.5, 0.5)
    f.Position = UDim2.fromOffset((x1 + x2) / 2 * k, (y1 + y2) / 2 * k)
    f.Size = UDim2.fromOffset(len + w * k * 0.5, math.max(1, w * k))
    f.Rotation = math.deg(math.atan2(dy, dx))
    f.Parent = box
  end
  local function ring(box, k, cx, cy, r, w, filled)
    local f = Instance.new("Frame")
    f.Name = filled and "Dot" or "Ring"
    f.BorderSizePixel = 0
    f.BackgroundColor3 = WHITE
    f.BackgroundTransparency = filled and 0 or 1
    f.AnchorPoint = Vector2.new(0.5, 0.5)
    f.Position = UDim2.fromOffset(cx * k, cy * k)
    local d = (filled and r * 2 or (r * 2 - w)) * k
    f.Size = UDim2.fromOffset(d, d)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0.5, 0)
    c.Parent = f
    if not filled then
      local s = Instance.new("UIStroke")
      s.Color, s.Thickness = WHITE, math.max(1, w * k)
      s.Parent = f
    end
    f.Parent = box
  end

  -- 画一个图标：返回框（Name = "FuncIcon"，属性 Fn = 名字）
  function G.funcIcon(parent, name, px)
    local box = Instance.new("Frame")
    box.Name = "FuncIcon"
    box.BackgroundTransparency = 1
    box.AnchorPoint = Vector2.new(0.5, 0.5)
    box.Size = UDim2.fromOffset(px, px)
    box:SetAttribute("Fn", name)
    local k = px / 32
    for _, p in ipairs(DEF[name] or DEF.next) do
      local tp = p[1]
      if tp == "l" then seg(box, k, p[2], p[3], p[4], p[5], p[6])
      elseif tp == "o" then ring(box, k, p[2], p[3], p[4], p[5], false)
      elseif tp == "d" then ring(box, k, p[2], p[3], p[4], 0, true)
      elseif tp == "b" or tp == "r" then
        local f = Instance.new("Frame")
        f.Name = (tp == "b") and "Box" or "Block"
        f.BorderSizePixel = 0
        f.BackgroundColor3 = WHITE
        f.BackgroundTransparency = (tp == "b") and 1 or 0
        f.Position = UDim2.fromOffset(p[2] * k, p[3] * k)
        f.Size = UDim2.fromOffset(p[4] * k, p[5] * k)
        if tp == "b" then
          local s = Instance.new("UIStroke")
          s.Color, s.Thickness = WHITE, math.max(1, p[6] * k)
          s.Parent = f
          if (p[7] or 0) > 0 then
            local c = Instance.new("UICorner")
            c.CornerRadius = UDim.new(0, p[7] * k)
            c.Parent = f
          end
        end
        f.Parent = box
      elseif tp == "t" then
        local t = Instance.new("TextLabel")
        t.Name = "Glyph"
        t.BackgroundTransparency = 1
        t.Size = UDim2.fromScale(1, 1)
        t.Text = p[2]
        t.Font = Enum.Font.BuilderSansBold
        t.TextSize = p[3] * k
        t.TextColor3 = WHITE
        t.Parent = box
      end
    end
    box.Parent = parent
    return box
  end
  -- 换色、透明度（选中 / 开着亮、平时暗一点）：变了才挨个改
  function G.funcIconColor(box, col, tr)
    local sig = string.format("%.3f,%.3f,%.3f,%.3f", col.R, col.G, col.B, tr)
    if box:GetAttribute("C") == sig then return end
    box:SetAttribute("C", sig)
    for _, q in ipairs(box:GetDescendants()) do
      if q:IsA("UIStroke") then q.Color, q.Transparency = col, tr
      elseif q:IsA("TextLabel") then q.TextColor3, q.TextTransparency = col, tr
      elseif q:IsA("Frame") and q.BackgroundTransparency < 1 then q.BackgroundColor3, q.BackgroundTransparency = col, tr end
    end
  end

  -- 这辆车有哪些功能格（接在武器格后面）：{ fn 图标, key 按键, label 名字, on 开着 }
  G.FUNC_KEYS = {}
  function G.FUNC_KEYS.air(st)
    local d = st and st.d
    if not d then return {} end
    local jet = d.kind == "jet"
    local out = {}
    local function add(fn, key, zh, en, on) out[#out + 1] = { fn = fn, key = key, label = L(zh, en), on = on == true } end
    local AD = G._fiAD
    if not AD then
      AD = require(game:GetService("ReplicatedStorage"):WaitForChild("AirDefs"))
      G._fiAD = AD
    end
    local hasBomb, hasMsl = false, false
    for _, wid in ipairs(st.wl or {}) do
      local w = AD.W[wid]
      if w and w.kind == "bomb" then hasBomb = true end
      if w and (w.kind == "aam" or w.kind == "agm" or w.kind == "rkt") then hasMsl = true end
    end
    if hasMsl or hasBomb then add("fire", "F", "发射", "Fire") end
    if jet then
      add("gear", "G", "起落架", "Gear", (st.gearWant or 0) > 0.5)
      add("airbrake", "B", "减速板", "Airbrake", st.c ~= nil and st.c.brk == 1)
      add("aoa", "T", "迎角限制", "AoA limit")
      add("mouse", "K", "键鼠飞行", "Kb/mouse")
    else
      add("hover", "H", "悬停", "Hover", st.hover == true)
    end
    add("lock", "Y", "锁定", "Lock")
    add("next", "R", "换目标", "Next tgt")
    if st.rd then
      add("power", "0", "雷达", "Radar", G.radarOn and G.radarOn() == true)
      add("radar", "8", "雷达模式", "Mode")
      add("range", "7", "量程", "Range")
      add("scan", "9", "扫描", "Scan")
    end
    add("pod", "P", "光电吊舱", "Pod", st.eo == true)
    add("nv", "N", "夜视", "Night vis.", G.nvgOn and G.nvgOn() == true)
    if jet and hasBomb then
      add("bombsight", "F7", "轰炸镜", "Bombsight", st.bsight == true)
      add("release", "⇧B", "投弹数", "Release")
    end
    add("droptank", "J", "抛油箱", "Drop tanks")
    if G.mslFollowAvail and G.mslFollowAvail() then add("follow", "L", "跟踪导弹", "Follow msl", G.mslFollowing and G.mslFollowing() == true) end
    add("look", "C", "自由看", "Free look")
    add("map", "M", "地图", "Map")
    add(jet and "bail" or "exit", L("空格", "Space"), jet and L("跳伞", "Bail out") or L("下飞机", "Exit"), nil)
    return out
  end
  function G.FUNC_KEYS.tank(st)
    local out = {}
    local function add(fn, key, zh, en, on) out[#out + 1] = { fn = fn, key = key, label = L(zh, en), on = on == true } end
    local aa = G.aaFcsActive ~= nil and G.aaFcsActive() == true
    add("sight", "Shift", "瞄准镜", "Sight", st.sight == true)
    add("optics", "V", "光电", "Optics")
    add("zoom", "Z", "倍率", "Zoom")
    if aa then
      local pw = G.aaRadarPower and G.aaRadarPower()
      add("radar", "R", "选目标", "Target")
      add("lock", "Q", "锁定", "Lock")
      if pw ~= nil then
        add("power", "0", "雷达", "Radar", pw == "on")
        add("range", "P", "量程", "Range")
      end
    else
      add("laser", "R", "测距", "Range")
      add("ammo", "Q", "换弹", "Next shell")
      add("ladder", "PgUp/Dn", "表尺", "Sight rng")
    end
    add("xray", "X", "透视", "X-ray")
    add("map", "B", "地图", "Map")
    local plow = st.em and st.em:GetAttribute("Plow")
    if plow ~= nil then add("plow", "J", "扫雷犁", "Plow", plow == true) end
    add("exit", "F", "下车", "Exit")
    add("hangar", "H", "回机库", "Hangar")
    return out
  end
end

return FuncIcons
