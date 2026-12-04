--!optimize 2
-- 动作栏里「功能」格子的图标（12-03 用户「载具工具列表显示不全 飞机要能显示所有按键的功能 包括坦克aa车」，
--   接着「我要让它像选择武器挂载的那样有图标」「而且要在武器的那一排」）。
--   12-03 再改（用户「把另一个ai做的图标给3d化 其次 目前下面那一堆图标太多 只把这个ai用得上留住 参考战雷」）：
--   ① 照战雷的动作栏只留这辆车真有、真用得上的装备格（战雷的动作栏只放弹 / 武器、热诱弹、烟幕、维修、灭火、望远镜、火炮这些「东西」，
--     起落架、减速板、地图、自由看、下车这些只是按键，不占格子）：飞机 / 直升机留雷达（有雷达才有）、光电吊舱（挂着对地弹才有）、
--     副油箱（挂着才有）、跟踪导弹（有弹在飞才有）、悬停（直升机）；坦克留扫雷犁（装了才有）；防空车留雷达开关（有雷达才有）
--   ② 图标换成 Blender 渲的立体图（同立体弹：灰白金属、斜 45°，ReplicatedStorage.ActionPics 的 fRadar / fPod / fDrop / fFollow / fHover / fPlow / fLaser，
--     HudArt.lua G.actionPicOn：导入了 models/ui/actpics.glb 就截图集，没导入现解）；都用不了才退回下面线段画的白色剪影
--   G.funcIcon(父, 名字, 边长像素) → 图标（ImageLabel 立体图，或剪影的框）；G.funcIconColor(图标, 颜色, 透明度) 换色
--   G.FUNC_KEYS.air(st) / .tank(st)：这辆车有哪些功能格 { fn, key, label, on }（AirHud、WtTank 接在武器格后面）
local FuncIcons = {}

function FuncIcons.init(G)
  local WHITE = Color3.new(1, 1, 1)
  local function L(zh, en) return (G.L and G.L(zh, en)) or zh end

  -- 32 × 32 网格上的画法：{ 类型, 参数… }
  --   l 线（x1, y1, x2, y2, 粗）、o 圆环（cx, cy, r, 粗）、d 实心圆（cx, cy, r）、b 方框（x, y, w, h, 粗, 圆角）、r 实心块（x, y, w, h）、t 字（文字, 大小）
  local DEF = {
    radar = { { "o", 16, 16, 12, 2 }, { "o", 16, 16, 6, 1.5 }, { "l", 16, 16, 25, 7, 2 }, { "d", 16, 16, 2 } },
    pod = { { "b", 5, 10, 22, 14, 2, 3 }, { "o", 16, 17, 4.5, 2 }, { "r", 9, 6, 7, 4 } },
    droptank = { { "b", 5, 7, 22, 9, 2, 5 }, { "l", 16, 18, 16, 29, 2 }, { "l", 11, 24, 16, 29, 2 }, { "l", 21, 24, 16, 29, 2 } },
    follow = { { "l", 6, 26, 22, 10, 3 }, { "l", 22, 10, 26, 6, 2 }, { "l", 8, 20, 12, 24, 2 }, { "l", 11, 28, 6, 26, 2 }, { "o", 24, 24, 4, 1.5 } },
    hover = { { "o", 16, 16, 12, 2 }, { "t", "H", 17 } },
    plow = { { "l", 5, 10, 27, 10, 3 }, { "l", 8, 10, 8, 22, 2 }, { "l", 13, 10, 13, 22, 2 }, { "l", 19, 10, 19, 22, 2 }, { "l", 24, 10, 24, 22, 2 }, { "l", 16, 3, 16, 10, 3 } },
    -- 激光照射器（12-04）：左上一个发射头，一道光打到右下，落点一个亮斑带四道短芒
    laser = { { "b", 3, 5, 11, 8, 2, 2 }, { "l", 14, 11, 24, 21, 2 }, { "d", 25, 22, 2.6 }, { "l", 25, 14, 25, 17, 1.5 }, { "l", 17, 22, 20, 22, 1.5 },
      { "l", 30, 22, 31, 22, 1.5 }, { "l", 25, 27, 25, 30, 1.5 } },
  }
  -- 功能 → 立体图（ActionPics）
  local PIC = { radar = "fRadar", pod = "fPod", droptank = "fDrop", follow = "fFollow", hover = "fHover", plow = "fPlow", laser = "fLaser" }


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

  -- 一个图标：立体图（ImageLabel）；装不上画剪影（Frame）。Name = "FuncIcon"，属性 Fn = 名字
  function G.funcIcon(parent, name, px)
    if PIC[name] and G.actionPicOn then
      local im = Instance.new("ImageLabel")
      im.Name = "FuncIcon"
      im.BackgroundTransparency = 1
      im.AnchorPoint = Vector2.new(0.5, 0.5)
      im.Size = UDim2.fromOffset(px + 4, px + 4)   -- 立体图四周留了边：比剪影大一点看着一样大
      im.ScaleType = Enum.ScaleType.Fit
      im:SetAttribute("Fn", name)
      if G.actionPicOn(im, PIC[name], false) then
        im:SetAttribute("Pic3D", PIC[name])
        im.Parent = parent
        return im
      end
      im:Destroy()
    end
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
    if box:IsA("ImageLabel") then   -- 立体图：不染成单色，只按亮暗压一点（关着的暗一点）
      box.ImageColor3 = col:Lerp(WHITE, 0.55)
      box.ImageTransparency = tr
      return
    end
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
    local out = {}
    local function add(fn, key, zh, en, on) out[#out + 1] = { fn = fn, key = key, label = L(zh, en), on = on == true } end
    local AD = G._fiAD
    if not AD then
      AD = require(game:GetService("ReplicatedStorage"):WaitForChild("AirDefs"))
      G._fiAD = AD
    end
    local hasAG = false   -- 挂着对地弹（导弹 / 炸弹 / 火箭）：吊舱才用得上
    for _, wid in ipairs(st.wl or {}) do
      local w = AD.W[wid]
      if w and (w.kind == "agm" or w.kind == "bomb" or w.kind == "rkt") then hasAG = true end
    end
    if d.kind ~= "jet" then add("hover", "H", "悬停", "Hover", st.hover == true) end
    if st.rd then add("radar", "0", "雷达", "Radar", G.radarOn and G.radarOn() == true) end
    if hasAG then add("pod", "P", "光电吊舱", "Pod", st.eo == true) end
    local li = G.flyLaserInfo and G.flyLaserInfo()   -- 激光照射器（挂着激光弹才有；开着亮框）
    if li and li.has then add("laser", li.key or "U", "激光照射", "Laser", li.on == true) end
    if (st.tanks or 0) > 0 then add("droptank", "J", "抛油箱", "Drop tanks") end
    if G.mslFollowAvail and G.mslFollowAvail() then add("follow", "L", "跟踪导弹", "Follow msl", G.mslFollowing and G.mslFollowing() == true) end
    return out
  end
  function G.FUNC_KEYS.tank(st)
    local out = {}
    local function add(fn, key, zh, en, on) out[#out + 1] = { fn = fn, key = key, label = L(zh, en), on = on == true } end
    if G.aaFcsActive ~= nil and G.aaFcsActive() == true then
      local pw = G.aaRadarPower and G.aaRadarPower()
      if pw ~= nil then add("radar", "0", "雷达", "Radar", pw == "on") end
    end
    local plow = st and st.em and st.em:GetAttribute("Plow")
    if plow ~= nil then add("plow", "J", "扫雷犁", "Plow", plow == true) end
    return out
  end
end

return FuncIcons
