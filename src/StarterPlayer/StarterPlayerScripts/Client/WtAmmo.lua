--!optimize 2
-- Roblox全面大战场（客户端）——机库里配弹（用户 11-25「全部都做」④：战雷出车前选每种弹带几发）
--   机库出击阵容卡片上的「弹药」（TechUI.lua 调 G.openAmmo(科技树的键, 能打前几种)）：主炮每种弹一行（名字、0 米穿深、− / +，
--   按住 Shift 一次 5 发），底下总数 / 满载、待发弹架几发；「默认」「带一半」「满载」；改了就发服务器（Wt.lua G.ACT.wtAmmoSet），
--   这一局里再出这辆车照这个配。少带弹：打中弹架不容易殉爆（弹架空了根本不炸），但打几发就得回据点补
--   没研究的弹种（科技树改装「第二种弹」「第三种弹」）灰着、配不了
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local UIS = game:GetService("UserInputService")

local WtAmmo = {}

function WtAmmo.init(G)
  local VD = require(RS:WaitForChild("VehDefs"))
  local BAL = require(RS:WaitForChild("Ballistics"))
  local TT = require(RS:WaitForChild("TechTree"))
  local WD = require(RS:WaitForChild("WtDamage"))
  local me = Players.LocalPlayer
  local RGB, UD2, V2 = Color3.fromRGB, UDim2.new, Vector2.new
  local function T(k, ...) return G.T and G.T(k, ...) or k end
  local BOLD, MED = Enum.Font.BuilderSansMedium, Enum.Font.BuilderSans
  local TH = G.Theme   -- 统一外观（docs/style.md）
  local WHITE, DIM, GOLD, BAD = TH.C.TEXT, TH.C.MUTE, TH.C.WARN, TH.C.BAD
  local SPLIT = { 5, 3, 2, 1, 1 }   -- 默认配弹（同服务器 Wt.lua）

  local gui = Instance.new("ScreenGui")
  gui.Name = "WtAmmo"
  gui.ResetOnSpawn = false
  gui.IgnoreGuiInset = true
  gui.DisplayOrder = 14   -- 盖在机库（TechUI 12）上面
  gui.Enabled = false
  gui.Parent = me:WaitForChild("PlayerGui")

  local function frame(parent, size, pos, col, tr, anchor)
    local f = Instance.new("Frame")
    f.Size, f.Position, f.AnchorPoint = size, pos or UD2(), anchor or V2()
    f.BackgroundColor3, f.BackgroundTransparency, f.BorderSizePixel = col or RGB(10, 12, 14), tr or 0, 0
    f.Parent = parent
    return f
  end
  local function text(parent, s, size, pos, ts, col, font, align)
    local l = Instance.new("TextLabel")
    l.Size, l.Position = size, pos or UD2()
    l.BackgroundTransparency = 1
    l.Text, l.TextSize, l.TextColor3, l.Font = s or "", ts or 14, col or WHITE, font or BOLD
    l.TextXAlignment = align or Enum.TextXAlignment.Left
    l.Parent = parent
    return l
  end
  local function button(parent, s, size, pos, on)
    local b = Instance.new("TextButton")
    b.Size, b.Position = size, pos or UD2()
    b.BackgroundColor3, b.BackgroundTransparency, b.BorderSizePixel = (on == false) and RGB(40, 42, 46) or RGB(58, 64, 70), 0.1, 0   -- 12-04：按钮中性的深灰（原来发绿）
    b.Text, b.TextSize, b.TextColor3, b.Font = s, 14, (on == false) and DIM or WHITE, BOLD
    b.AutoButtonColor = on ~= false
    b.Parent = parent
    return b
  end

  local saved = {}   -- 科技树的键 → { 弹种 = 几发 }（这一局里记着）
  local panel = nil
  local function close()
    if panel then panel:Destroy() panel = nil end
    gui.Enabled = false
  end
  G.ammoPanelOpen = function() return panel ~= nil end

  -- nA：研究效果表（WtMods.fx：ammo 能打前几种弹、atgm「攻击-T」能打前几种）或者老的只给一个数（= ammo）
  --   11-29（用户「机库里不能像战雷那样配『2 发串联 + 2 发温压』」）：每件能换弹的武器一栏（主炮 / 机关炮的弹种、BMPT「攻击-T」的两种导弹），
  --   各自的总数是各自的弹量；都发给服务器（Wt.lua 的 wtAmmoSet：弹种的键不重复，一张表就行）
  function G.openAmmo(key, nA)
    close()
    local it = TT.get and TT.get(key)
    local vid = (it and (it.veh or it.base)) or key
    local d = VD.get and VD.get(vid) or VD[vid]
    if not d then return end
    local fx = (type(nA) == "table") and nA or {}
    local groups = {}
    for _, wid0 in ipairs(d.weapons or {}) do
      local w0 = VD.W[wid0]
      -- 12-04：这辆车的这门炮打哪几种弹照战雷那辆车的弹药表（Ballistics.gunList）；要研究的那几种没研究的锁着、配不了（fx.shells；没给 = 不限）
      local list0 = BAL.GUN[wid0] and BAL.gunList(wid0, d.id)
      if list0 and w0 then
        local ok, nOk = {}, 0
        for _, k in ipairs(list0) do
          ok[k] = BAL.canUse(wid0, d.id, fx.shells, k)
          if ok[k] then nOk += 1 end
        end
        table.insert(groups, { wid = wid0, list = list0, ok = ok, cap = (w0.mag or 1) + (w0.reserve or 0), n = nOk })
      end
    end
    if #groups == 0 then
      if G.toast then G.toast(T("wta2.noGun"), "info") end
      return
    end
    local lay = WD.prof(d).lay
    local rcap = d.rdyN or ((lay == "e3" or lay == "b3") and 22 or ((lay == "w4") and 15 or nil))   -- 待发弹架：只管第一栏（主炮）
    -- 现在的配法：配过的照旧，没配过的按默认比例
    local cur = {}
    local prev = saved[key]
    local function defaultsOf(g)   -- 能配的那几种按 5 : 3 : 2 : 1 : 1 分（同服务器 Wt.lua：首发弹最多，别的照弹药表的顺序，烟幕弹最后）
      local order = BAL.loadOrder(g.wid, d.id, fx.shells) or {}
      local tw = 0
      for j = 1, #order do tw += SPLIT[j] or 1 end
      for _, k in ipairs(g.list) do cur[k] = 0 end
      local sum = 0
      for j, k in ipairs(order) do
        cur[k] = math.floor(g.cap * (SPLIT[j] or 1) / math.max(tw, 1))
        sum += cur[k]
      end
      local first = order[1] or g.list[1]
      cur[first] = (cur[first] or 0) + g.cap - sum
    end
    local function defaults() for _, g in ipairs(groups) do defaultsOf(g) end end
    if prev then
      for _, g in ipairs(groups) do
        local any = false
        for _, k in ipairs(g.list) do if prev[k] then any = true end end
        if any then for _, k in ipairs(g.list) do cur[k] = prev[k] or 0 end else defaultsOf(g) end
      end
    else defaults() end
    local function total(g) local s0 = 0 for _, k in ipairs(g.list) do s0 += cur[k] or 0 end return s0 end

    gui.Enabled = true
    local nRows = 0
    for _, g in ipairs(groups) do nRows += #g.list end
    local H = 118 + nRows * 40 + (#groups - 1) * 44
    panel = frame(gui, UDim2.fromOffset(440, H), UD2(0.5, 0, 0.5, 0), RGB(12, 14, 17), 0.05, V2(0.5, 0.5))
    panel.Name = "AmmoPanel"
    do
      local st = Instance.new("UIStroke")
      st.Color, st.Transparency = RGB(110, 120, 126), 0.35
      st.Parent = panel
    end
    local nm = (it and G.T and T("tree." .. key)) or T("veh." .. vid)
    if nm == "tree." .. key then nm = T("veh." .. vid) end
    text(panel, nm .. "  ·  " .. T("wta2.title"), UD2(1, -24, 0, 24), UD2(0, 12, 0, 10), 16, WHITE)
    local rows = {}
    local sums = {}
    local function redraw()
      for gi, g in ipairs(groups) do
        local s0 = total(g)
        sums[gi].Text = ((#groups > 1) and (T("vw." .. g.wid) .. "   ·   ") or "") .. T("wta2.sum", s0, g.cap)
          .. ((gi == 1 and rcap) and ("   ·   " .. T("wta2.rack", math.min(rcap, math.max(0, s0 - 1)))) or "")
          .. ((s0 < g.cap) and ("   ·   " .. T("wta2.less")) or "")
      end
      for _, r in ipairs(rows) do r.cnt.Text = tostring(cur[r.k] or 0) end
    end
    local function send()
      saved[key] = table.clone(cur)
      G.R.Act:FireServer("wtAmmoSet", key, cur)
      redraw()
    end
    local y = 36
    for gi, g in ipairs(groups) do
      local sumT = text(panel, "", UD2(1, -24, 0, 18), UD2(0, 12, 0, y), 13, DIM, MED)
      sumT.Name = "Sum_" .. g.wid
      sums[gi] = sumT
      -- 穿深那一列的表头（用户 11-28 夜「然后各种炮弹类型都要显示穿深」）
      local ph = text(panel, T("wta2.penHead"), UD2(0, 260, 0, 14), UD2(0.42, 16, 0, y + 10), 11, DIM, MED)
      ph.Name = "PenHead"
      y = y + 26
      for _, k in ipairs(g.list) do
        local a = BAL.AMMO[k] or {}
        local wa = WD.AMMO and WD.AMMO[k]
        local okType = g.ok[k] == true
        local row = frame(panel, UD2(1, -24, 0, 34), UD2(0, 12, 0, y), RGB(22, 25, 29), 0.1)
        row.Name = "Ammo_" .. k
        y = y + 40
        -- 型号 + 弹种（按现在的语言：用户 11-28「弹种这些还是根据语言改变吧」；原来写 [SABOT] / [穿甲] 这种火控上的字，中英混着）
        local kd = BAL.kindOf and BAL.kindOf(k)
        local nm2 = (G.ammoInfo and select(1, G.ammoInfo(k))) or (BAL.desig and BAL.desig(k)) or a.name or k
        text(row, nm2 .. (kd and ("  ·  " .. T("ammo.t." .. kd)) or ""), UD2(0.42, 0, 1, 0), UD2(0, 8, 0, 0), 13, okType and WHITE or DIM)
        -- 穿深（用户 11-28 夜「然后各种炮弹类型都要显示穿深」）：0 / 500 / 1000 / 2000 米（同资料卡；破甲弹、榴弹不随距离掉）
        local pen = ""
        if wa and wa.p0 then
          local ps = {}
          for _, dm in ipairs({ 0, 500, 1000, 2000 }) do
            local okP, pm = pcall(WD.pen, { ammo = k }, dm)
            ps[#ps + 1] = tostring(math.floor(((okP and pm) or wa.p0) + 0.5))
          end
          pen = table.concat(ps, " / ") .. " mm"
        end
        text(row, okType and pen or T("wta2.locked"), UD2(0, 190, 1, 0), UD2(0.42, 4, 0, 0), 12, okType and GOLD or BAD, MED)
        local minus = button(row, "−", UDim2.fromOffset(30, 26), UD2(1, -112, 0, 4), okType)
        minus.Name = "Minus"
        local cnt = text(row, "0", UDim2.fromOffset(40, 34), UD2(1, -78, 0, 0), 15, WHITE, BOLD, Enum.TextXAlignment.Center)
        cnt.Name = "Count"
        local plus = button(row, "+", UDim2.fromOffset(30, 26), UD2(1, -36, 0, 4), okType)
        plus.Name = "Plus"
        local function step(sgn)
          if not okType then return end
          local by = UIS:IsKeyDown(Enum.KeyCode.LeftShift) and ((g.cap >= 100) and 25 or 5) or 1   -- 弹带几百发：Shift 一次 25
          if sgn > 0 then by = math.min(by, g.cap - total(g)) end
          cur[k] = math.max(0, (cur[k] or 0) + sgn * by)
          send()
        end
        minus.MouseButton1Click:Connect(function() step(-1) end)
        plus.MouseButton1Click:Connect(function() step(1) end)
        table.insert(rows, { k = k, cnt = cnt })
      end
      y = y + 4
    end
    local by = H - 46
    local b1 = button(panel, T("wta2.def"), UDim2.fromOffset(96, 32), UD2(0, 12, 0, by))
    b1.MouseButton1Click:Connect(function() defaults() send() end)
    local b2 = button(panel, T("wta2.half"), UDim2.fromOffset(96, 32), UD2(0, 116, 0, by))
    b2.MouseButton1Click:Connect(function()
      defaults()
      for _, g in ipairs(groups) do for _, k in ipairs(g.list) do cur[k] = math.floor((cur[k] or 0) / 2) end end
      send()
    end)
    -- 涂装、贴花（⑯，WtSkin.lua）：机库顶栏的图标键放不下了，从配弹面板进
    if G.openSkin then
      local b4 = button(panel, T("wsk.title"), UDim2.fromOffset(110, 32), UD2(0, 216, 0, by))
      b4.Name = "SkinBtn"
      b4.MouseButton1Click:Connect(function() close() G.openSkin(key) end)
    end
    local b3 = button(panel, T("wta2.close"), UDim2.fromOffset(96, 32), UD2(1, -108, 0, by))
    b3.Name = "Close"
    b3.MouseButton1Click:Connect(close)
    redraw()
    if not prev then send() end   -- 第一次打开：把默认配法也记下（服务器按它配）
  end
  G.closeAmmo = close
  -- 出击了 / 机库关了：面板收起
  G.frameConn("WtAmmo", function()
    if panel and G.S and G.S.alive then close() end
  end)
end

return WtAmmo
