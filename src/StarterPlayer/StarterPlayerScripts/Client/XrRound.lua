--!optimize 2
-- X 光命中回放里飞进去的那一发（用户 12-03「现在导弹炮弹打中的x光里 我也要该型号武器的建模打进去的动画」）：
--   按这一发的型号拼出模型（服务器 Wt.lua 的 xr.am 弹种键 / xr.wid 武器型号 / xr.wk 弹的类别），WtHud 的回放里沿来向飞到命中点。
--   · 机载导弹、炸弹（AirDefs.W 有的型号）：WeaponModels.make——同飞出去、挂在飞机上的那一枚一模一样（导入了原模型就是原模型）
--   · 车载反坦克导弹（VehDefs.W 的 kornet、konkurs、tow……）、炮射导弹（3UBK14「反射」）：借外形最像的机载型号（ATGM_LIKE）
--   · 火箭弹：细长弹体、杀爆战斗部、尾部四片折叠翼
--   · 坦克炮弹：按弹种类型（Ballistics.kindOf）照真弹的结构拼——尾翼稳定脱壳穿甲弹是细长的钨 / 贫铀杆、尖头、尾部六片铝尾翼、尾端曳光管；
--     旋转稳定的脱壳穿甲弹是短粗的弹芯；全口径穿甲 / 穿甲爆破 / 风帽穿甲弹是卵形头、铜弹带；破甲弹是长探针 + 锥形头 + 细尾管 + 尾翼；
--     榴弹是长卵形头 + 引信 + 黄色环；霰弹是平头铝筒。口径按开炮的那门炮（VehDefs.W 的键里的数：gun120l44 → 120，例外见 CAL）
--   XrRound.build(父, xr) → { parts, offs, L 弹长（格）} 或 nil（认不出来）：坐标同 WeaponModels（弹体中心为原点，−Z 是弹头），
--   每帧 XrRound.place(r, cf) 把整枚摆到 cf（cf 的 −Z 朝飞行方向）；XrRound.hide(r, 透明)
local RS = game:GetService("ReplicatedStorage")

local XrRound = {}

local V = Vector3.new
local CF = CFrame.new
local RGB = Color3.fromRGB
local MAT = Enum.Material
local S = 2.8   -- 1 米 = 2.8 格
local ALONG_Z = CFrame.Angles(0, math.pi / 2, 0)   -- Roblox 圆柱的轴是 X：转到 Z

local AD, VD, B, WM = nil, nil, nil, nil
local function mods()
  if AD then return true end
  local ok = pcall(function()
    AD = require(RS:WaitForChild("AirDefs", 5))
    VD = require(RS:WaitForChild("VehDefs", 5))
    B = require(RS:WaitForChild("Ballistics", 5))
    WM = require(RS:WaitForChild("WeaponModels", 5))
  end)
  return ok and AD ~= nil
end

-- 车载反坦克导弹 → 外形最像的机载型号（WeaponModels 有描述的）
XrRound.ATGM_LIKE = { tow1 = "tow", tow2 = "tow", kornet = "vikhr", konkurs = "hot3", milan = "hot3", malyutka = "shturm",
  hj73 = "shturm", hj73c = "shturm", hj73c4 = "shturm", ataka = "ataka", refleks = "vikhr", hj8 = "hj8",
  -- 12-04 照战雷的弹药表新加的导弹（按弹的键；炮射的没有发射架那个键）：橡树棍、眼镜蛇、GP125、9M119 借外形最像的
  mgm51b = "tow", mgm51c = "tow", m112 = "vikhr", m119 = "vikhr", gp125 = "vikhr", m113 = "hot3", m14 = "shturm", hj73e = "shturm",
  m133 = "vikhr", m133fm3 = "vikhr", tow = "tow", tow2a = "tow", tow2b = "tow", m120 = "ataka", m120f = "ataka",
  hf114l = "agm114" }   -- 12-11 第七十七包：M-SHORAD 的长弓地狱火借机载地狱火的外形
-- 口径（毫米）：键里的数不是口径的
XrRound.CAL = { ac2a42 = 30, ac30x2 = 30, ac30 = 30, ac30aa = 30, ac30fk = 30, zpt99 = 30, m242 = 25, m242m919 = 25, rh202 = 20, ac25 = 25, ac25g = 25,
  ac25q = 25, ac35 = 35, kpvt = 14.5, vulcan = 20, bofors40 = 40, gun152 = 152, gun152k70 = 152 }
function XrRound.calOf(wid, am)
  if wid and XrRound.CAL[wid] then return XrRound.CAL[wid] end
  local n = wid and tonumber(string.match(wid, "(%d%d%d?)"))
  if n and n >= 20 and n <= 160 then return n end
  local a = B and am and B.AMMO[am]
  n = a and tonumber(string.match(a.name or "", "(%d%d%d)"))
  if n and n >= 20 and n <= 160 then return n end
  return 120
end

-- 一块件：{ t = "cyl" | "box" | "ell"（椭球：头锥、卵形头）, size, cf（相对弹体中心）, col, mat, neon }
local function put(out, t, size, cf, col, mat, neon)
  out[#out + 1] = { t = t, size = size, cf = cf, col = col, mat = mat or MAT.SmoothPlastic, neon = neon }
end
local function cyl(out, z0, z1, dia, col, mat, neon)   -- z0 → z1（z 往弹头为负），直径 dia
  put(out, "cyl", V(math.abs(z1 - z0), dia, dia), CF(0, 0, (z0 + z1) / 2) * ALONG_Z, col, mat, neon)
end
local function ell(out, zc, len, dia, col, mat)   -- 椭球（中心 zc，沿弹轴长 len）
  put(out, "ell", V(dia, dia, len), CF(0, 0, zc), col, mat)
end
local function fins(out, n, zc, chord, rIn, rOut, th, col, rot0)
  local span = rOut - rIn
  for k = 0, n - 1 do
    local a = (rot0 or 0) + 2 * math.pi * k / n
    local r = (rIn + rOut) / 2
    put(out, "box", V(th, span, chord), CFrame.Angles(0, 0, a) * CF(0, r, zc), col, MAT.Metal)
  end
end

local STEEL, DARK, ALU, BRASS, COPPER = RGB(120, 124, 128), RGB(52, 54, 56), RGB(186, 190, 194), RGB(200, 160, 88), RGB(178, 104, 60)
local OLIVE, YEL, RED, BLACK = RGB(98, 106, 72), RGB(214, 170, 40), RGB(190, 50, 40), RGB(34, 36, 38)
local TRACER = RGB(255, 96, 60)

-- 坦克炮弹（弹体本身，不带药筒——打出去的那一截）：c 口径（格）
local function shell(kind, c, am)
  local out = {}
  local L
  if kind == "apfsds" then
    -- 长杆：直径约 0.22 倍口径、长约 6 倍口径；尖头（风帽）、尾部六片铝尾翼（展开直径约 0.85 倍口径）、尾端曳光管
    local d, Lr = c * 0.22, c * 6
    L = Lr
    local z0, z1 = Lr / 2, -Lr / 2
    local dart = (am and (string.find(am, "829") or string.find(am, "dm53") or string.find(am, "bm60"))) and RGB(74, 76, 70) or RGB(92, 94, 98)   -- 贫铀 / 钨：深灰
    cyl(out, z0, z1 + c * 0.55, d, dart, MAT.Metal)
    ell(out, z1 + c * 0.55, c * 1.1, d, ALU, MAT.Metal)   -- 风帽：前一半露在外面
    fins(out, 6, z0 - c * 0.35, c * 0.7, d * 0.4, c * 0.42, c * 0.03, ALU)
    cyl(out, z0 + c * 0.05, z0 - c * 0.02, d * 0.9, TRACER, MAT.Neon, true)   -- 曳光
  elseif kind == "apds" then
    local d, Lr = c * 0.45, c * 2.6
    L = Lr
    cyl(out, Lr / 2, -Lr / 2 + c * 0.5, d, RGB(84, 86, 90), MAT.Metal)
    ell(out, -Lr / 2 + c * 0.5, c * 1.0, d, ALU, MAT.Metal)
    cyl(out, Lr / 2 + c * 0.04, Lr / 2 - c * 0.02, d * 0.7, TRACER, MAT.Neon, true)
  elseif kind == "heat" or kind == "heatfs" or kind == "heatmp" or kind == "mpat" or kind == "jet" then
    -- 破甲弹：前面一根长探针（炸高）+ 锥形头 + 弹体 + 细尾管 + 尾翼（尾翼稳定的大，线膛炮的小）
    local fsTail = kind ~= "heat"
    local body, cone, probe, boom = c * 1.25, c * 0.9, c * (kind == "jet" and 1.6 or 1.1), fsTail and c * 1.3 or c * 0.25
    L = probe + cone + body + boom
    local z = L / 2   -- 从弹尾往前排
    local col = (kind == "jet") and RGB(70, 70, 74) or ((kind == "mpat" or kind == "heatmp") and RGB(60, 66, 56) or BLACK)
    if fsTail then
      cyl(out, z, z - boom, c * 0.32, STEEL, MAT.Metal)
      fins(out, 6, z - c * 0.25, c * 0.45, c * 0.14, c * (kind == "heatfs" and 0.85 or 0.5), c * 0.03, ALU)
      cyl(out, z + c * 0.03, z - c * 0.02, c * 0.2, TRACER, MAT.Neon, true)
    else
      cyl(out, z, z - boom, c * 0.95, COPPER, MAT.Metal)   -- 线膛炮破甲弹：弹带
    end
    z = z - boom
    cyl(out, z, z - body, c * 0.98, col)
    cyl(out, z - body * 0.35, z - body * 0.45, c * 0.995, (kind == "jet") and RED or YEL)   -- 色环
    z = z - body
    ell(out, z, cone * 2, c * 0.98, col)   -- 锥形头（椭球前一半）
    cyl(out, z - cone * 0.6, z - cone - probe, c * 0.16, STEEL, MAT.Metal)   -- 探针
    ell(out, z - cone - probe, c * 0.3, c * 0.22, STEEL, MAT.Metal)
  elseif kind == "can" then
    L = c * 1.6
    cyl(out, L / 2, -L / 2, c * 0.98, ALU, MAT.Metal)
    cyl(out, -L / 2 + c * 0.02, -L / 2 - c * 0.01, c * 0.9, DARK)
  else
    -- 全口径：穿甲 / 风帽穿甲 / 穿甲爆破 / 硬芯 / 榴弹 / 碎甲（卵形头、弹带）
    local he = kind == "hefrag" or kind == "hesh"
    local body, nose = c * (he and 2.4 or 2.0), c * (he and 1.6 or 1.2)
    L = body + nose
    local z = L / 2
    local col = he and OLIVE or (kind == "apcr" and RGB(64, 66, 70) or BLACK)
    cyl(out, z, z - c * 0.12, c * 0.9, col)   -- 弹底
    cyl(out, z - c * 0.12, z - c * 0.3, c * 1.02, COPPER, MAT.Metal)   -- 铜弹带
    cyl(out, z - c * 0.3, z - body, c * 0.98, col)
    if he then cyl(out, z - body * 0.55, z - body * 0.65, c * 0.99, YEL) end   -- 黄环
    ell(out, z - body, nose * 2, c * 0.98, col)
    if he then
      cyl(out, z - body - nose * 0.75, z - body - nose * 1.02, c * 0.26, ALU, MAT.Metal)   -- 引信
    elseif kind == "aphe" or kind == "apbc" then
      ell(out, z - body - nose * 0.2, nose * 1.2, c * 0.8, RED)   -- 风帽 / 弹头红漆
    end
    if B and am and B.AMMO[am] and B.AMMO[am].tr then cyl(out, z + c * 0.03, z - c * 0.02, c * 0.3, TRACER, MAT.Neon, true) end
  end
  return out, L
end

local function rocket(c)
  local out = {}
  local L = c * 19
  cyl(out, L / 2, -L / 2 + c * 3, c, RGB(92, 98, 78))   -- 发动机段
  cyl(out, -L / 2 + c * 3, -L / 2 + c * 1.4, c * 1.02, OLIVE)   -- 战斗部
  cyl(out, -L / 2 + c * 2.4, -L / 2 + c * 2.25, c * 1.03, YEL)
  ell(out, -L / 2 + c * 1.4, c * 2.8, c * 1.02, OLIVE)
  fins(out, 4, L / 2 - c * 0.8, c * 1.4, c * 0.4, c * 1.5, c * 0.05, STEEL, math.pi / 4)
  cyl(out, L / 2 + c * 0.05, L / 2 - c * 0.05, c * 0.6, DARK)
  return out, L
end

-- 这一发的零件描述：返回 { spec = 零件表, L } 或 nil
function XrRound.spec(xr)
  if not mods() or type(xr) ~= "table" then return nil end
  local wid, am, wk = xr.wid, xr.am, xr.wk
  local a = am and B.AMMO[am]
  -- ① 机载导弹、炸弹：照 WeaponModels（和飞出去的那一枚一样）
  local aw = wid and AD.W[wid]
  if aw and (aw.kind == "rkt") then
    local sp, L = rocket((aw.cal or 70) / 1000 * S)
    return { spec = sp, L = L, rocket = true }
  end
  if not aw and (wid or (a and a.cls == "atgm")) then
    local like = XrRound.ATGM_LIKE[wid or ""] or (a and a.cls == "atgm" and XrRound.ATGM_LIKE[am or ""]) or nil
    local vw = wid and VD.W[wid]
    if not like and vw and (vw.kind == "atgm" or vw.kind == "sam") then like = (vw.kind == "sam") and "igla" or "hot3" end
    if not like and a and a.cls == "atgm" then like = "hot3" end   -- 没登记的炮射 / 车载导弹：通用的筒射导弹外形
    aw = like and AD.W[like] or nil
  end
  if aw and WM and aw.kind ~= "gun" and aw.kind ~= "tank" then
    local ok, sp = pcall(WM.spec, aw, true)
    if ok and type(sp) == "table" and #sp > 0 then return { spec = sp, L = (aw.shape and aw.shape.L) or 5, wm = true } end
  end
  -- ② 炮弹
  if wk == "rocket" then
    local sp, L = rocket(80 / 1000 * S)
    return { spec = sp, L = L, rocket = true }
  end
  local kind = a and B.kindOf and B.kindOf(am) or nil
  if not kind then
    if wk ~= "shell" then return nil end
    kind = "hefrag"
  end
  if kind == "belt" then kind = "ap" end
  if kind == "atgm" then return nil end
  local sp, L = shell(kind, XrRound.calOf(wid, am) / 1000 * S, am)
  return { spec = sp, L = L }
end

-- 拼出来（藏着：先透明），返回 { parts, offs, L }
function XrRound.build(parent, xr)
  local s = XrRound.spec(xr)
  if not s then return nil end
  local parts, offs = {}, {}
  for _, e in ipairs(s.spec) do
    local p
    if s.wm then
      p = WM.part(e, parent)
      table.insert(offs, WM.offset(e))
    else
      p = Instance.new("Part")
      p.Size = e.size
      if e.t == "cyl" then p.Shape = Enum.PartType.Cylinder
      elseif e.t == "ell" then
        local m = Instance.new("SpecialMesh")
        m.MeshType = Enum.MeshType.Sphere
        m.Parent = p
      end
      p.Color, p.Material = e.col, e.mat
      p.Parent = parent
      table.insert(offs, e.cf)
    end
    p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
    p.Name = "XrRound"
    p:SetAttribute("XrRound", true)
    p:SetAttribute("T0", p.Transparency)
    p.Transparency = 1
    table.insert(parts, p)
  end
  -- 导弹、火箭弹绕纵轴顺时针转着飞（从后面看；同 Fx.lua 飞行中的导弹）
  return { parts = parts, offs = offs, L = s.L, spin = s.wm and 10 or (s.rocket and 18) or nil }
end

function XrRound.place(r, cf)
  if r.spin then cf = cf * CFrame.Angles(0, 0, -((os.clock() * r.spin) % (math.pi * 2))) end   -- 自转：从后面看顺时针（绕弹轴转负角）
  for i, p in ipairs(r.parts) do p.CFrame = cf * r.offs[i] end
end
function XrRound.show(r, on)
  if r.on == on then return end
  r.on = on
  for _, p in ipairs(r.parts) do p.Transparency = on and (p:GetAttribute("T0") or 0) or 1 end
end

return XrRound
