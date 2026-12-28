--!optimize 2
-- Roblox全面大战场（客户端）——机库里配弹（用户 11-25「全部都做」④：战雷出车前选每种弹带几发）
--   机库右边「弹药」（TechUI.lua 调 G.openAmmo(科技树的键, 能打前几种)）：一件能换弹的武器一段（总数 / 满载、待发弹架几发），一种弹一行——
--   弹的图、型号、弹种、四个距离的穿深、拖动条、− / +（按住 Shift 一次 5 发，弹带 25 发）；底下「默认」「带一半」「涂装」「确定」。
--   改了就发服务器（Wt.lua G.ACT.wtAmmoSet），这一局里再出这辆车照这个配。少带弹：打中弹架不容易殉爆（弹架空了根本不炸），但打几发就得回据点补
--   没研究的弹种（科技树改装「第二种弹」「第三种弹」）灰着、配不了
--   12-27：窗口框、钢板、图标换成 UiKit（G.Kit）那一套，加了弹的图和拖动条
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local UIS = game:GetService("UserInputService")
local RunService = game:GetService("RunService")

local WtAmmo = {}

function WtAmmo.init(G)
  local VD = require(RS:WaitForChild("VehDefs"))
  local BAL = require(RS:WaitForChild("Ballistics"))
  local TT = require(RS:WaitForChild("TechTree"))
  local WD = require(RS:WaitForChild("WtDamage"))
  local me = Players.LocalPlayer
  local UD2, V2 = UDim2.new, Vector2.new
  local function T(k, ...) return G.T and G.T(k, ...) or k end
  local TH, K = G.Theme, G.Kit   -- 统一外观（docs/style.md）
  local C, S = TH.C, TH.S
  local SPLIT = { 5, 3, 2, 1, 1 }   -- 默认配弹（同服务器 Wt.lua）
  local DIST = { 0, 500, 1000, 2000 }

  local gui = Instance.new("ScreenGui")
  gui.Name = "WtAmmo"
  gui.ResetOnSpawn = false
  gui.IgnoreGuiInset = true
  gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
  gui.DisplayOrder = 14   -- 盖在机库（TechUI 12）上面
  gui.Enabled = false
  gui.Parent = me:WaitForChild("PlayerGui")

  local saved = {}   -- 科技树的键 → { 弹种 = 几发 }（这一局里记着）
  local layer = nil
  local pend = {}   -- 还没解出来的弹种图：{ 图片框, 图名 }
  local function close()
    if layer then layer:Destroy() layer = nil end
    pend = {}
    gui.Enabled = false
  end
  G.ammoPanelOpen = function() return layer ~= nil end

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
    local RH, GH, W = 58, 54, 800   -- 一行弹、一件武器的标题、窗口宽
    local nRows = 0
    for _, g in ipairs(groups) do nRows += #g.list end
    local bodyH = nRows * RH + #groups * GH + (#groups - 1) * 8
    local H = math.min(46 + 12 + bodyH + 58, 680)
    local panel
    layer, panel = K.dialog(gui, "AmmoPanel", W, H)
    K.fit(panel, W, H, 300)
    local nm = (it and T("tree." .. key)) or T("veh." .. vid)
    if nm == "tree." .. key then nm = T("veh." .. vid) end
    K.frameUp(panel, { icon = "ammo", title = T("wta2.title"), sub = nm, close = close, closeName = "CloseX" })
    local body = K.scroll(panel, "Rows", UD2(1, -32 + 8, 1, -(46 + 12 + 54)), UD2(0, 16, 0, 58))
    body.CanvasSize = UD2(0, 0, 0, bodyH)
    local rows, sums = {}, {}
    local function redraw()
      for gi, g in ipairs(groups) do
        local s0 = total(g)
        sums[gi].t.Text = T("wta2.sum", s0, g.cap) .. ((gi == 1 and rcap) and ("    " .. T("wta2.rack", math.min(rcap, math.max(0, s0 - 1)))) or "")
        sums[gi].bar(s0 / math.max(g.cap, 1))
      end
      for _, r in ipairs(rows) do
        local n = cur[r.k] or 0
        r.cnt.Text, r.cnt.TextColor3 = tostring(n), (n > 0) and C.TEXT or C.FAINT
        r.slide(n / math.max(r.cap, 1))
      end
    end
    local function send()
      saved[key] = table.clone(cur)
      G.R.Act:FireServer("wtAmmoSet", key, cur)
      redraw()
    end
    local IW = W - 32   -- 一行的宽
    local xPen, cPen = 332, 46   -- 穿深四列从哪开始、每列多宽
    local y = 0
    for gi, g in ipairs(groups) do
      local sec = K.section(body, "gun", T("vw." .. g.wid), UD2(0, 0, 0, y), UD2(0, IW, 0, 24))
      local ln = sec:FindFirstChild("Line")
      if ln then ln.Visible = false end
      local sumT = K.text(sec, "", S.small, C.TEXT, UD2(0, 330, 1, 0), UD2(1, -330, 0, 0), Enum.TextXAlignment.Right, "num")
      sumT.Name = "Sum_" .. g.wid
      local _, setB = K.bar(body, UD2(0, IW, 0, 3), UD2(0, 0, 0, y + 26), C.WARN)
      sums[gi] = { t = sumT, bar = setB }
      -- 穿深那几列的表头（用户 11-28 夜「然后各种炮弹类型都要显示穿深」）
      local ph = K.text(body, T("wta2.penM"), S.tiny, C.FAINT, UD2(0, 120, 0, 18), UD2(0, xPen - 126, 0, y + 33), Enum.TextXAlignment.Right)
      ph.Name = "PenHead"
      for i, dm in ipairs(DIST) do
        K.text(body, dm .. " m", S.tiny, C.FAINT, UD2(0, cPen, 0, 18), UD2(0, xPen + (i - 1) * cPen, 0, y + 33), Enum.TextXAlignment.Right, "num")
      end
      y += GH
      for _, k in ipairs(g.list) do
        local a = BAL.AMMO[k] or {}
        local wa = WD.AMMO and WD.AMMO[k]
        local okType = g.ok[k] == true
        local row = K.mk("Frame", body, "Ammo_" .. k, 1)
        row.Size, row.Position = UD2(0, IW, 0, RH - 5), UD2(0, 0, 0, y)
        K.skin(row, "well", { hi = false, t = okType and 0.3 or 0.55, line = Color3.new(1, 1, 1), lineT = 0.92 })
        y += RH
        -- 弹的图（弹药栏那套写实弹种图，92 × 40；还没解出来、解不出就空着，不拿线条图标顶——用户 12-28「这个太卡通」）
        local img = K.mk("ImageLabel", row, "Pic", 2)
        img.BackgroundTransparency, img.ScaleType = 1, Enum.ScaleType.Fit
        img.Size, img.Position = UD2(0, 113, 0, 49), UD2(0, 2, 0.5, -25)
        img.ImageTransparency = okType and 0 or 0.55
        local pn = G.ammoPicName and G.ammoPicName("ammo", k)
        if pn and G.ammoPicOn then
          if G.ammoPicFade and G.ammoPicFade(pn) then   -- 药筒往左伸出图外：左边先压暗、后透明（同弹药栏）
            local gr = Instance.new("UIGradient")
            gr.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.2, 0), NumberSequenceKeypoint.new(1, 0) })
            gr.Parent = img
          end
          if G.ammoPicOn(img, pn, false, 2) == nil and G.ammoPicWant then
            G.ammoPicWant(pn, false, 2)
            table.insert(pend, { img, pn })
          end
        end
        -- 型号 + 弹种（按现在的语言：用户 11-28「弹种这些还是根据语言改变吧」；原来写 [SABOT] / [穿甲] 这种火控上的字，中英混着）
        local kd = BAL.kindOf and BAL.kindOf(k)
        local nm2 = (G.ammoInfo and select(1, G.ammoInfo(k))) or (BAL.desig and BAL.desig(k)) or a.name or k
        K.text(row, nm2, S.body, okType and C.TEXT or C.FAINT, UD2(0, 204, 0, 20), UD2(0, 126, 0.5, -20)).Name = "Name"
        K.text(row, kd and T("ammo.t." .. kd) or "", S.tiny, okType and C.MUTE or C.FAINT, UD2(0, 204, 0, 16), UD2(0, 126, 0.5, 2)).Name = "Kind"
        if okType then
          -- 穿深：0 / 500 / 1000 / 2000 米（同资料卡；破甲弹、榴弹不随距离掉）
          if wa and wa.p0 then
            for i, dm in ipairs(DIST) do
              local okP, pm = pcall(WD.pen, { ammo = k }, dm)
              local pt = K.text(row, tostring(math.floor(((okP and pm) or wa.p0) + 0.5)), S.body, C.TEXT, UD2(0, cPen, 1, 0), UD2(0, xPen + (i - 1) * cPen, 0, 0), Enum.TextXAlignment.Right, "num")
              pt.Name = "Pen" .. i
            end
          end
        else
          local lk = K.icon(row, "lock", 14, C.FAINT, true, 2)
          lk.AnchorPoint, lk.Position = V2(0, 0.5), UD2(0, xPen + 30, 0.5, 0)
          K.text(row, T("wta2.locked"), S.small, C.FAINT, UD2(0, 150, 1, 0), UD2(0, xPen + 52, 0, 0))
        end
        local minus, mp = K.button(row, { name = "Minus", icon = "minus", iconSize = 13, kind = "btn", mark = false, size = UD2(0, 28, 0, 28), pos = UD2(1, -106, 0.5, 0), anchor = V2(0, 0.5), z = 2 })
        local cnt = K.text(row, "0", S.sub, C.TEXT, UD2(0, 42, 1, 0), UD2(1, -78, 0, 0), Enum.TextXAlignment.Center, "num")
        cnt.Name = "Count"
        local plus, pp = K.button(row, { name = "Plus", icon = "add", iconSize = 13, kind = "btn", mark = false, size = UD2(0, 28, 0, 28), pos = UD2(1, -36, 0.5, 0), anchor = V2(0, 0.5), z = 2 })
        if not okType then mp.off(true) pp.off(true) end
        local function put(n)   -- 这一种带 n 发：别的种类不动，总数不超过满载
          n = math.clamp(math.floor(n + 0.5), 0, (cur[k] or 0) + g.cap - total(g))
          if n == cur[k] then return end
          cur[k] = n
          send()
        end
        local sl, slide = K.slider(row, UD2(0, IW - 116 - (xPen + 4 * cPen + 22), 0, 24), UD2(0, xPen + 4 * cPen + 22, 0.5, -12), function(q) put(q * g.cap) end, C.NEUTRAL, 2)
        sl.Visible = okType
        local function step(sgn)
          if not okType then return end
          local by = UIS:IsKeyDown(Enum.KeyCode.LeftShift) and ((g.cap >= 100) and 25 or 5) or 1   -- 弹带几百发：Shift 一次 25
          put((cur[k] or 0) + sgn * by)
        end
        minus.MouseButton1Click:Connect(function() step(-1) end)
        plus.MouseButton1Click:Connect(function() step(1) end)
        table.insert(rows, { k = k, cnt = cnt, slide = slide, cap = g.cap })
      end
      y += 8
    end
    -- 底下一排
    local x = 16
    local function foot(o)
      o.size, o.pos, o.ts, o.iconSize = UD2(0, o.w, 0, 34), UD2(0, x, 1, -46), S.small, 15
      x += o.w + 8
      return K.button(panel, o)
    end
    foot({ name = "Default", icon = "swap", text = T("wta2.def"), w = 108, align = "center", onClick = function() defaults() send() end })
    foot({ name = "Half", icon = "minus", text = T("wta2.half"), w = 118, align = "center", onClick = function()
      defaults()
      for _, g in ipairs(groups) do for _, k in ipairs(g.list) do cur[k] = math.floor((cur[k] or 0) / 2) end end
      send()
    end })
    -- 涂装、贴花（⑯，WtSkin.lua）：从配弹面板进
    if G.openSkin then
      foot({ name = "SkinBtn", icon = "skin", text = T("wsk.title"), w = 128, align = "center", onClick = function() close() G.openSkin(key) end })
    end
    K.button(panel, { name = "Close", icon = "ok", iconSize = 16, text = T("wta2.close"), kind = "main", align = "center", size = UD2(0, 150, 0, 34), pos = UD2(1, -166, 1, -46), onClick = close })
    layer.Visible = true
    redraw()
    if not prev then send() end   -- 第一次打开：把默认配法也记下（服务器按它配）
  end
  G.closeAmmo = close
  -- 出击了 / 机库关了：面板收起；没解出来的弹种图一帧解一张
  G.frameConn("WtAmmo", function()
    if layer and G.S and G.S.alive then close() end
  end)
  RunService.Heartbeat:Connect(function()
    if #pend == 0 then return end
    if G.ammoPicPump then G.ammoPicPump() end
    for i = #pend, 1, -1 do
      local p = pend[i]
      if not p[1].Parent then
        table.remove(pend, i)
      else
        local r = G.ammoPicOn(p[1], p[2], false, 2)
        if r ~= nil then table.remove(pend, i) end
      end
    end
  end)
end

return WtAmmo
