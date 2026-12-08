--!optimize 2
-- 大战略（客户端）——核心：收服务器的「Gs」消息（整份 init、每 0.25 秒的变化 upd、自己国家的细节 me、师的细节 div），
--   记在 C.gs 里；首都里点「大战略」→ 发 begin → 收到整份就切到「strat」场景（GsWorld 铺地图、GsUnits 画部队、GsUI 界面、GsInput 操作）；
--   「回首都」→ 发 leave（服务器把这一局暂停着留着）→ 切回首都。设计见 docs/gs_design.md
local Gs = {}

function Gs.init(C)
  local RS = game:GetService("ReplicatedStorage")
  local G = require(RS:WaitForChild("GsDefs"))
  local GM = require(RS:WaitForChild("GsMap"))
  local RGB = Color3.fromRGB
  local floor = math.floor
  C.GD, C.GM = G, GM

  local S = { on = false, nats = {}, ctrl = {}, owner = {}, stl = {}, forts = {}, divs = {}, battles = {}, wars = {}, hour = 0, speed = 2, paused = true,
    tension = 0, you = 0 }
  C.gs = S
  local REC = "<I4BI2I2BBBBB"
  local REC_N = 14

  ---------------------------------------------------------------- 关系、颜色

  function C.gsAtWar(a, b)
    if not a or not b or a == b then return false end
    for _, w in ipairs(S.wars) do
      local sa, sb = {}, {}
      for _, x in ipairs(w.a) do sa[x] = true end
      for _, x in ipairs(w.b) do sb[x] = true end
      if (sa[a] and sb[b]) or (sb[a] and sa[b]) then return true end
    end
    return false
  end
  function C.gsAllied(a, b)
    if a == b then return true end
    local na, nb = S.nats[a], S.nats[b]
    return na ~= nil and nb ~= nil and na.camp ~= "neutral" and na.camp == nb.camp
  end
  -- 和自己的关系：self / ally / enemy / other
  function C.gsRel(nid)
    if nid == S.you then return "self" end
    if C.gsAllied(nid, S.you) then return "ally" end
    if C.gsAtWar(nid, S.you) then return "enemy" end
    return "other"
  end
  function C.gsColor(nid)
    local n = S.nats[nid]
    local c = n and n.color
    if type(c) == "table" then return RGB(c[1], c[2], c[3]) end
    return RGB(150, 150, 150)
  end
  -- 国旗（第七十包）：按国家的语言挑图案（北欧十字、拉丁竖三色、德 / 斯拉夫横三色、英式条纹带角块、中亚旗杆竖条带圆、东方圆 / 三角……），
  --   主色是国色调浓（旗子的颜色比地图上的浓），另外一两种从常见的旗色里挑（白、红、深蓝、绿、黄、黑、酒红、橙）；按种子和国号定，一局里不变
  local FLAG_PAL = { RGB(238, 236, 228), RGB(238, 236, 228), RGB(176, 34, 40), RGB(26, 60, 124), RGB(28, 104, 62), RGB(230, 180, 40), RGB(24, 24, 24),
    RGB(118, 28, 40), RGB(214, 108, 36) }
  local FLAG_KIND = {
    ger = { "tri_h", "tri_h", "tri_h_emblem" }, sla = { "tri_h", "tri_h_emblem", "bi_h" }, rom = { "tri_v", "tri_v", "disc" },
    nor = { "cross", "cross" }, ang = { "canton", "cross" }, stp = { "disc_hoist", "disc", "bi_h" }, hel = { "canton", "tri_h" },
    east = { "disc", "chevron", "canton", "tri_v" },
  }
  local function cdist(a, b) return math.abs(a.R - b.R) + math.abs(a.G - b.G) + math.abs(a.B - b.B) end
  local function flagColor(c)
    local r, g, b = c.R, c.G, c.B
    local mean = (r + g + b) / 3
    local k = (math.max(r, g, b) - math.min(r, g, b) < 0.06) and 1 or 1.7
    local function f(x) return math.clamp((mean + (x - mean) * k) * 0.88, 0.03, 0.95) end
    return Color3.new(f(r), f(g), f(b))
  end
  local flagCache = {}
  function C.gsFlag(nid)
    local n = S.nats[nid]
    if not n then return { kind = "bi_h", c = { RGB(120, 120, 120), RGB(80, 80, 80) } } end
    local key = tostring(S.seed) .. ":" .. nid .. ":" .. tostring(n.culture) .. ":" .. tostring(n.color and n.color[1])
    if flagCache[key] then return flagCache[key] end
    local function h(a) return C.RM.hash2(nid, a, (S.seed or 1) % 9973 + 17) end
    local kinds = FLAG_KIND[n.culture or ""] or { "tri_h", "tri_v", "bi_h", "disc" }
    local kind = kinds[floor(h(1) * #kinds) + 1]
    local main = flagColor(C.gsColor(nid))
    local pool = {}
    for _, c in ipairs(FLAG_PAL) do if cdist(c, main) > 0.45 then pool[#pool + 1] = c end end
    local function take(a)
      if #pool == 0 then return RGB(238, 236, 228) end
      local i = floor(h(a) * #pool) + 1
      local c = pool[i]
      for j = #pool, 1, -1 do if cdist(pool[j], c) < 0.01 then table.remove(pool, j) end end
      return c
    end
    local a2, a3 = take(2), take(3)
    local spec
    if kind == "tri_h" or kind == "tri_v" or kind == "tri_h_emblem" then
      local v = floor(h(4) * 3)
      local c = (v == 0) and { main, a2, a3 } or ((v == 1) and { a2, main, a3 } or { a3, a2, main })
      spec = { kind = kind, c = c, e = (c[2] == main) and a2 or main }
    elseif kind == "bi_h" then
      spec = { kind = kind, c = (h(4) < 0.5) and { main, a2 } or { a2, main } }
    elseif kind == "cross" then
      spec = { kind = kind, c = { main, a2, (h(5) < 0.5) and a3 or nil } }
    elseif kind == "canton" then
      spec = { kind = kind, c = { main, a2, a3 }, e = a2 }
    elseif kind == "chevron" then
      spec = { kind = kind, c = { main, a2, a3 } }
    elseif kind == "disc" then
      spec = { kind = kind, c = (h(4) < 0.6) and { a2, main } or { main, a2 } }
    else
      spec = { kind = kind, c = { main, a2 }, e = a3 }
    end
    flagCache[key] = spec
    return spec
  end
  function C.gsName(nid)
    local n = S.nats[nid]
    return n and n.name or "?"
  end
  function C.gsDate() return G.dateText(S.hour or 0) end

  ---------------------------------------------------------------- 部队（14 字节一个师）

  local function readDivs(str)
    local n = floor(#str / REC_N)
    local changed = {}
    for i = 0, n - 1 do
      local id, nat, prov, nxt, frac, org, hp, kind, fl = string.unpack(REC, str, i * REC_N + 1)
      local d = S.divs[id]
      if not d then
        d = { id = id }
        S.divs[id] = d
      end
      -- 换了省（走到了）：记一下上一个位置，画的时候从那里滑过来
      if d.prov and d.prov ~= prov then d.fromProv = d.prov d.moveT = os.clock() end
      d.nat, d.prov, d.nxt, d.frac, d.org, d.hp, d.kind, d.fl = nat, prov, nxt, frac / 255, org / 255, hp / 255, kind, fl
      d.attacking = fl % 2 == 1
      d.retreat = floor(fl / 2) % 2 == 1
      d.battle = floor(fl / 4) % 2 == 1
      d.moving = floor(fl / 8) % 2 == 1
      d.oos = floor(fl / 16) % 2 == 1
      changed[#changed + 1] = id
    end
    return changed
  end

  ---------------------------------------------------------------- 消息

  local function onInit(m)
    local newMap = (not S.map) or S.seed ~= m.seed
    S.seed = m.seed
    if newMap then S.map = GM.new(m.seed) end
    S.hour, S.speed, S.paused = m.hour or 0, m.speed or 2, m.paused
    S.tension = m.tension or 0
    S.nats = {}
    for nid, n in pairs(m.nats or {}) do S.nats[tonumber(nid) or n.id] = n end
    -- 国家的语言跟地图默认的不一样（玩家自己的国家用东方式）：按国号从小到大换一遍地名（同服务器开局时的先后，取名器的结果才一样）
    if S.map and S.map.setCulture then
      local ids = {}
      for nid in pairs(S.nats) do ids[#ids + 1] = nid end
      table.sort(ids)
      for _, nid in ipairs(ids) do
        local cul = S.nats[nid].culture
        if cul and S.map.NS[nid] and S.map.NS[nid].culture ~= cul then S.map.setCulture(nid, cul) end
      end
    end
    S.ctrl, S.owner = m.ctrl or {}, m.owner or {}
    S.stl = {}
    for sid, d in pairs(m.stl or {}) do S.stl[tonumber(sid) or sid] = { civ = d[1], mil = d[2], infra = d[3], aa = d[4], owner = d[5] } end
    S.forts = {}
    for _, f in ipairs(m.forts or {}) do S.forts[f[1]] = f[2] end
    S.you = m.you or 0
    S.wars = m.wars or {}
    S.leaders = m.leaders or {}
    S.over = m.over
    S.divs = {}
    S.battles = {}
    S.me = nil
    S.on = true
    S.seq = (S.seq or 0) + 1
    C.emit("gsInit", newMap)
    -- 自己点了「大战略」才切过去（别人那边重发的整份不把人拽走）
    if C.scene ~= "strat" and C.gsLoading then C.setScene("strat") end
  end
  local function onUpd(m)
    if not S.on then return end
    local dayBefore = floor((S.hour or 0) / 24)
    S.hour, S.speed, S.paused = m.hour or S.hour, m.speed or S.speed, m.paused
    S.tension = m.tension or S.tension
    local provs = {}
    for _, p in ipairs(m.provs or {}) do
      local id = p[1]
      local old = S.ctrl[id]
      S.ctrl[id], S.owner[id] = p[2], p[3]
      S.forts[id] = (p[4] or 0) > 0 and p[4] or nil
      provs[#provs + 1] = { id = id, from = old, to = p[2] }
    end
    for _, st in ipairs(m.stl or {}) do S.stl[st[1]] = { civ = st[2], mil = st[3], infra = st[4], aa = st[5], owner = st[6] } end
    if m.nats then
      for nid, n in pairs(m.nats) do
        local k = tonumber(nid)
        local cur = S.nats[k]
        if cur then
          cur.camp, cur.dead, cur.war, cur.divs, cur.civ, cur.mil, cur.vp, cur.vp0 = n.camp, n.dead, n.war, n.divs, n.civ, n.mil, n.vp, n.vp0
        end
      end
    end
    if m.wars then S.wars = m.wars end
    local changed = m.divs and readDivs(m.divs) or {}
    for _, id in ipairs(m.gone or {}) do
      S.divs[id] = nil
      C.emit("gsDivGone", id)
    end
    S.battles = {}
    for _, b in ipairs(m.battles or {}) do S.battles[b[1]] = { p = b[1], ratio = b[2] / 100, an = b[3], dn = b[4] } end
    S.over = m.over
    if #provs > 0 then C.emit("gsProvs", provs) end
    if m.stl then C.emit("gsStl", m.stl) end
    if m.wars or m.nats then C.emit("gsNats") end
    if #changed > 0 then C.emit("gsDivs", changed) end
    for _, e in ipairs(m.ev or {}) do C.emit("gsEvent", e) end
    if floor((S.hour or 0) / 24) ~= dayBefore then C.emit("gsDay") end
    C.emit("gsUpd", m)
  end
  local function onMe(m)
    S.me = m
    C.emit("gsMe", m)
  end

  task.spawn(function()
    local folder = RS:WaitForChild("RtsRemotes", 60)
    local r = folder and folder:WaitForChild("Gs", 60)
    local rc = folder and folder:WaitForChild("GsCmd", 60)
    if not r or not rc then C.showError("拿不到大战略的远程事件") return end
    C.R.Gs, C.R.GsCmd = r, rc
    r.OnClientEvent:Connect(function(m)
      if type(m) ~= "table" then return end
      local ok, err = pcall(function()
        if m.k == "init" then onInit(m)
        elseif m.k == "upd" then onUpd(m)
        elseif m.k == "me" then onMe(m)
        elseif m.k == "div" then C.emit("gsDiv", m) end
      end)
      if not ok then C.showError("大战略：" .. tostring(err)) end
    end)
  end)
  function C.gsCmd(op, ...)
    if C.R.GsCmd then C.R.GsCmd:FireServer(op, ...) end
  end
  -- 首都里点「大战略」：有一局就接着打，没有就开一局（new = 重新开）
  function C.gsBegin(new)
    C.gsLoading = true
    C.emit("gsLoading", 0)
    C.gsCmd("begin", new and "new" or nil)
  end
  -- 回首都：这一局在服务器上暂停着留着
  function C.gsLeave()
    C.gsCmd("leave")
    S.on = false
    C.setScene("capital")
  end

  ---------------------------------------------------------------- 地图上的位置

  -- 省中心的地面（GsWorld 有放大过的高度就用它的）
  function C.gsProvPos(p)
    local pr = S.map and S.map.P[p]
    if not pr then return Vector3.new() end
    local y = C.gsHeight and C.gsHeight(pr.x, pr.z) or pr.y or 22
    return Vector3.new(pr.x, y, pr.z)
  end
  -- 世界坐标 → 省（海上返回 nil）
  -- 一点在哪个省：按国界线的弯反着挪回去再查格子（画出来的线在哪、点哪边就是哪边）
  function C.gsProvAt(x, z)
    local m = S.map
    if not m then return nil end
    local dx, dz = GM.warp(x, z)
    local i, j = m.toCell(x - dx, z - dz)
    return m.provOfCell(i, j) or m.provOfCell(m.toCell(x, z))
  end
end

return Gs
