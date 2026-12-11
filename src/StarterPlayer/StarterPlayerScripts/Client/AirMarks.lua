--!native
--!optimize 2
-- 全面大战场（客户端）——开飞机时远处目标的标记
--   用户 12-01 深夜：「而且我要能清晰看见几公里外的目标 并且锁定 目前飞机我不知道怎么 那个雷达跟摆设一样」
--   原来天上的敌机只有三处看得到：右边雷达屏上的小亮点、航向带上的小三角、锁上以后的方框——没锁上以前，画面里那架飞机本身什么标记都没有，
--   几公里外只有一两个像素；地面的车更是看不见。雷达其实在扫、导弹其实锁得上（红外弹 4～8 公里、雷达锁定 5～14 公里），只是不知道往哪看、怎么锁。
--   这里给开飞机 / 直升机的人在画面上标出来（照战雷空战的目标标记）：
--   ① 敌机：10 公里以内、中间没有地形挡着的——红菱形 + 距离（公里）；自己的雷达扫到的（Radar.lua 的 G.airRadarContacts）不管多远都标，
--      还没到目视距离的是平显绿的菱形；雷达屏上选中的那架（R）粗一号
--   ② 地面目标（车、工事、艇）：5 公里以内、看得见的——红方框 + 距离
--   ③ 准星 5° 以内的那个：框大一号，旁边写型号；能用雷达锁的（这架飞机有雷达、雷达看得见它、还没锁别的）下面一行「Y 锁定」——
--      按 Y 就锁它（Fly.lua G.flyRadarLock → Radar.lua G.radarAcquire：不用等波束扫到、不用先在雷达屏上选）
--   ④ 雷达已经锁着的那架不画（锁定框归 Fly.lua / AirHud.lua）；开着吊舱、轰炸瞄准镜时不画（那两个画面各有各的标记）；残骸、友军不画
--   看不看得见：从飞机到目标沿线每隔一段比一下地形高度（Map.rayGround，一个目标一秒查一次）；每 0.2 秒重新数一遍有哪些目标，位置每帧跟
--   G.airMarks()：这一帧画出来的 { em, kind = "air" / "gnd", radar, sel, aim, dist }（测试、别的界面看）
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")

local AirMarks = {}

local AIR_R, GND_R = 28000, 14000   -- 目视标记：敌机 10 公里、地面目标 5 公里（格）
local MAX = 28                      -- 最多画几个（离准星近的先）
local SCAN_DT, LOS_DT = 0.2, 1.0
local AIM_DEG = 5                   -- 准星附近几度算「对着它」
local GND_KINDS = { veh = true, fort = true, lcm = true, lcac = true, ship = true }

function AirMarks.init(G)
  local me = Players.LocalPlayer
  local Map = G.Map or require(RS:WaitForChild("Map"))
  local AD = require(RS:WaitForChild("AirDefs"))
  local TH = G.Theme
  local M = AD.M or 2.8
  local function T(k, ...) return G.T and G.T(k, ...) or k end
  local RED, GRN, WHITE = TH.C.BAD, TH.C.HUD, Color3.new(1, 1, 1)
  local cosAim = math.cos(math.rad(AIM_DEG))

  local gui = Instance.new("ScreenGui")
  gui.Name = "AirMarks"
  gui.ResetOnSpawn = false
  gui.IgnoreGuiInset = true
  gui.DisplayOrder = 4   -- 雷达屏（5）、平显下面一层
  gui.Enabled = false
  gui.Parent = me:WaitForChild("PlayerGui")

  local pool = {}
  local function mk(i)
    local box = Instance.new("Frame")
    box.Name = "Mark" .. i
    box.AnchorPoint = Vector2.new(0.5, 0.5)
    box.BackgroundTransparency = 1
    box.BorderSizePixel = 0
    box.Visible = false
    box.Parent = gui
    local st = Instance.new("UIStroke")
    st.Thickness = 1.6
    st.Color = RED
    st.Parent = box
    local cr = Instance.new("UICorner")   -- 小红点模式时变圆（平时 0：方框、菱形）
    cr.CornerRadius = UDim.new(0, 0)
    cr.Parent = box
    local txt = Instance.new("TextLabel")
    txt.Name = "MarkText" .. i
    txt.AnchorPoint = Vector2.new(0.5, 0)
    txt.BackgroundTransparency = 1
    txt.Size = UDim2.fromOffset(160, 14)
    txt.Font = Enum.Font.RobotoMono
    txt.TextSize = 12
    txt.TextColor3 = RED
    txt.TextStrokeTransparency = 0.4
    txt.TextStrokeColor3 = Color3.fromRGB(0, 0, 0)
    txt.Text = ""
    txt.Visible = false
    txt.Parent = gui
    return { box = box, stroke = st, txt = txt, cr = cr }
  end
  for i = 1, MAX do pool[i] = mk(i) end
  -- 准星旁边的提示：「Y 锁定」
  local hint = Instance.new("TextLabel")
  hint.Name = "LockHint"
  hint.AnchorPoint = Vector2.new(0.5, 0)
  hint.BackgroundTransparency = 1
  hint.Size = UDim2.fromOffset(200, 16)
  hint.Font = Enum.Font.RobotoMono
  hint.TextSize = 14
  hint.TextColor3 = GRN
  hint.TextStrokeTransparency = 0.35
  hint.TextStrokeColor3 = Color3.fromRGB(0, 0, 0)
  hint.Text = ""
  hint.Visible = false
  hint.Parent = gui

  local function nameOf(em)
    local tk = em:GetAttribute("TreeKey")
    if type(tk) == "string" then
      local k = "tree." .. tk
      local s = T(k)
      if s ~= k then return s end
    end
    local id = em:GetAttribute("Model")
    if type(id) == "string" then
      local k = "veh." .. id
      local s = T(k)
      if s ~= k then return s end
      return id
    end
    return ""
  end

  -- 目标表：[em] = { em, root, kind, losT 上次查视线的时刻, los 看得见, radar 雷达扫到的 }
  local list = {}
  local losOf = setmetatable({}, { __mode = "k" })
  local function losClear(from, to, now, em)
    local c = losOf[em]
    if c and now - c.t < LOS_DT then return c.ok end
    local v = to - from
    local L = v.Magnitude
    local ok = true
    if L > 600 then
      -- 目标自己离地很近：射线打到它脚下那一点前面一点就停（不然贴地的车总是「被地形挡着」）
      local okR, _, dist = pcall(Map.rayGround, from, v, math.clamp(L / 70, 24, 260))
      ok = (not okR) or dist == nil or dist > L - math.max(60, L * 0.02)
    end
    losOf[em] = { t = now, ok = ok }
    return ok
  end

  local shown = {}
  G.airMarks = function() return shown end

  local function hideAll()
    for _, m in ipairs(pool) do
      if m.box.Visible then m.box.Visible = false end
      if m.txt.Visible then m.txt.Visible = false end
    end
    if hint.Visible then hint.Visible = false end
    table.clear(shown)
  end

  local scanT = 0
  local function scan(st, now)
    table.clear(list)
    local f = workspace:FindFirstChild("Ents")
    if not f then return end
    local myTeam = me:GetAttribute("Side")
    local p0 = st.cf.Position
    -- 自己雷达扫到的（敌我识别认出的友机不要）
    local radar = {}
    for _, c in ipairs(G.airRadarContacts and G.airRadarContacts() or {}) do
      if c.em and not c.friend then radar[c.em] = true end
    end
    for _, em in ipairs(f:GetChildren()) do
      local root = em:FindFirstChild("Root")
      if root and em ~= st.em and em:GetAttribute("Team") ~= myTeam and not em:GetAttribute("Wreck") and (em:GetAttribute("Hp") or 1) > 0 then
        local kind = em:GetAttribute("Kind")
        local air = kind == "air"
        if air or GND_KINDS[kind] then
          local p = root.CFrame.Position
          local dist = (p - p0).Magnitude
          local inVis = dist <= (air and AIR_R or GND_R) and dist > 40
          local vis = inVis and losClear(p0, p, now, em)
          if vis or (air and radar[em]) then
            list[#list + 1] = { em = em, root = root, kind = air and "air" or "gnd", radar = radar[em] == true, vis = vis }
          end
        end
      end
    end
  end

  local function step()
    local st = G.fly
    if not st or not st.pilot or st.crashed or st.eo or st.bsight or not st.em or not st.cf or G.uiHidden then   -- G.uiHidden：座舱里按 U 藏界面
      if gui.Enabled then
        hideAll()
        gui.Enabled = false
      end
      return
    end
    local cam = workspace.CurrentCamera
    if not cam then return end
    if not gui.Enabled then gui.Enabled = true end
    local now = os.clock()
    if now - scanT >= SCAN_DT then
      scanT = now
      local ok = pcall(scan, st, now)
      if not ok then table.clear(list) end
    end
    local aimD = (G.flyAimDir and G.flyAimDir()) or cam.CFrame.LookVector
    local camP = cam.CFrame.Position
    local vp = cam.ViewportSize
    local lockEm = st.rdLock and st.rdLock.em or nil
    local selEm = st.rdSel
    -- 选着什么弹就只标那一类（12-02 晚用户「用对空武器的时候雷达别显示对地的 对地的时候别拿对空的干扰我」）：
    --   空空弹只标飞机，空地弹 / 制导炸弹只标地面目标；机炮、火箭弹、普通炸弹这些不是导弹的——飞机、地面都标，
    --   只是一个红色小点（「或者空或地不是导弹类型时 用红色小点代替」），不写距离、型号
    local wsel = st.wl and AD.W[st.wl[st.wi] or ""] or nil
    local mode = (wsel and wsel.kind == "aam") and "air"
      or ((wsel and (wsel.kind == "agm" or (wsel.kind == "bomb" and wsel.guided))) and "gnd") or "dot"
    -- 这一帧在画面里的：算屏幕位置、离准星的角度
    local vis = {}
    for _, c in ipairs(list) do
      local root = c.root
      if root.Parent and c.em.Parent and c.em ~= lockEm and not (mode == "air" and c.kind ~= "air") and not (mode == "gnd" and c.kind ~= "gnd") then
        local p = root.CFrame.Position
        local sp, on = cam:WorldToViewportPoint(p)
        if on and sp.Z > 0 and sp.X > 8 and sp.X < vp.X - 8 and sp.Y > 8 and sp.Y < vp.Y - 8 then
          local to = p - st.cf.Position
          local dist = to.Magnitude
          c.sx, c.sy, c.dist = sp.X, sp.Y, dist
          c.dd = (dist > 1) and aimD:Dot(to / dist) or 1
          vis[#vis + 1] = c
        end
      end
    end
    table.sort(vis, function(a, b) return a.dd > b.dd end)
    table.clear(shown)
    local aimC = (vis[1] and vis[1].dd >= cosAim) and vis[1] or nil
    for i = 1, MAX do
      local m = pool[i]
      local c = vis[i]
      if c then
        local air = c.kind == "air"
        local aim = c == aimC
        local sel = c.em == selEm
        local col = (c.vis and RED) or GRN
        if mode == "dot" then   -- 小红点
          local dsz = aim and 7 or 5
          m.box.Size = UDim2.fromOffset(dsz, dsz)
          m.box.Position = UDim2.fromOffset(c.sx, c.sy)
          m.box.Rotation = 0
          m.box.BackgroundColor3, m.box.BackgroundTransparency = RED, 0.05
          m.cr.CornerRadius = UDim.new(0.5, 0)
          m.stroke.Transparency = 1
          m.box.Visible = true
          if m.txt.Visible then m.txt.Visible = false end
        else
        local size = (aim and 22) or (sel and 18) or 13
        m.box.Size = UDim2.fromOffset(size, size)
        m.box.Position = UDim2.fromOffset(c.sx, c.sy)
        m.box.Rotation = air and 45 or 0
        m.box.BackgroundTransparency = 1
        m.cr.CornerRadius = UDim.new(0, 0)
        m.stroke.Color = col
        m.stroke.Thickness = (aim or sel) and 2.2 or 1.6
        m.stroke.Transparency = aim and 0 or 0.12
        m.box.Visible = true
        local km = c.dist / M / 1000
        local dtx = (km >= 1) and string.format("%.1f", km) or string.format("%d m", math.floor(c.dist / M / 10 + 0.5) * 10)
        m.txt.Text = aim and (nameOf(c.em) .. "  " .. dtx .. ((km >= 1) and " km" or "")) or dtx
        m.txt.TextColor3 = col
        m.txt.Position = UDim2.fromOffset(c.sx, c.sy + size * (air and 0.72 or 0.5) + 3)
        m.txt.Visible = true
        end
        shown[#shown + 1] = { em = c.em, kind = c.kind, radar = c.radar, sel = sel, aim = aim, dist = c.dist, vis = c.vis }
      else
        if m.box.Visible then m.box.Visible = false end
        if m.txt.Visible then m.txt.Visible = false end
      end
    end
    -- 「Y 锁定」：这架飞机有雷达、还没锁着、准星对着的是敌机、雷达这一刻看得见它
    local showHint = false
    if mode ~= "dot" and aimC and aimC.kind == "air" and st.rd and not lockEm and G.radarSees then
      local okS, sees = pcall(G.radarSees, st, aimC.em)
      if okS and sees then
        showHint = true
        hint.Text = T("am.lockKey")
        hint.Position = UDim2.fromOffset(aimC.sx, aimC.sy + 34)
      end
    end
    if hint.Visible ~= showHint then hint.Visible = showHint end
  end
  if G.frameConn then G.frameConn("AirMarks", step) else game:GetService("RunService").RenderStepped:Connect(step) end
end

return AirMarks
