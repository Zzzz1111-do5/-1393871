--!optimize 2
-- 全面大战场（客户端）——弹坑的网格（12-28 第一百一十包）：一圈翻起来的沙、熏黑的坑底、往外抛的一道道焦痕，一个坑一块网格
--   平滑沙丘盖在体素上面以后，挖体素看不见了（服务器也不挖，Battle.lua 只记哪儿炸过）；原来那种八个压扁的球围一圈，近看就是八个球。
--   现场烤三种样子（ReplicatedStorage/Bake.lua），按坑的大小缩放、贴着地面的坡摆。烤不成返回 nil：Scars.lua 照原来的零件拼
local CM = { kinds = nil, busy = false }
local RS = game:GetService("ReplicatedStorage")
local V = Vector3.new
local sin, cos, sqrt, floor, clamp, max, min = math.sin, math.cos, math.sqrt, math.floor, math.clamp, math.max, math.min
local EXT = 2.05          -- 网格铺到坑口半径的几倍
local RINGS = { 0.16, 0.32, 0.46, 0.58, 0.69, 0.79, 0.88, 0.96, 1.04, 1.13, 1.25, 1.42, 1.64, 1.86, EXT }
local SEG = 44
local SAND = { 197, 154, 128 }                      -- 最外沿：和沙丘网格一个颜色（零件自带的沙子材质要亮一点才对得上）
local FLOOR, WALL, RIM = { 58, 48, 41 }, { 112, 91, 74 }, { 158, 126, 105 }
CM.SAND = SAND

local function noise(seed)   -- 绕一圈的起伏（周期 2π）：几个谐波
  local a = {}
  for k = 1, 7 do
    local r1 = sin(seed * 12.9898 + k * 78.233) * 43758.5453
    local r2 = sin(seed * 39.425 + k * 11.135) * 24634.6345
    a[k] = { (r1 - floor(r1)) * 6.2832, 0.35 + (r2 - floor(r2)) }
  end
  return function(t, lo, hi)
    local s, w = 0, 0
    for k = lo, hi do
      local q = a[k] or a[1]
      s += sin(t * k + q[1]) * q[2]
      w += q[2]
    end
    return s / w
  end
end
local function mix(a, b, t) return { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t } end
local function smooth(a, b, x)
  local t = clamp((x - a) / (b - a), 0, 1)
  return t * t * (3 - 2 * t)
end
-- 第 seed 种坑：离中心 r（坑口 = 1）、方位 t → 高、颜色
local function shape(seed)
  local n = noise(seed)
  return function(r, t)
    local crest = 0.19 * (1 + 0.42 * n(t, 1, 4) + 0.20 * n(t * 1, 5, 7))   -- 坑沿：高高低低
    local rr = r * (1 - 0.07 * n(t + 0.7, 2, 5))
    local h
    if rr < 1 then
      h = 0.012 + (crest - 0.012) * smooth(0.50, 1.0, rr) ^ 1.15
    else
      local q = clamp((rr - 1) / (EXT - 1.08), 0, 1)
      h = crest * (1 - q) ^ 2.7 - 0.030 * q * q * (1 + 0.7 * n(t + 2.3, 2, 6))   -- 越往外越薄，斜着没进沙里（边缘弯弯曲曲，不是一个圆饼）
    end
    local col = mix(FLOOR, WALL, smooth(0.42, 0.86, rr))
    col = mix(col, RIM, smooth(0.82, 1.03, rr))
    local ray = max(0, n(t * 1 + 1.9, 4, 7)) * (1 - smooth(1.05, EXT - 0.1, rr))   -- 抛出去的焦土：一道一道的
    col = mix(col, mix(SAND, FLOOR, min(0.72, 0.95 * ray)), smooth(1.02, 1.4, rr))
    return h, col
  end
end

local function build(Bake, seed, tick)
  local em = Bake.newMesh()
  if not em then return nil end
  local f = shape(seed)
  local P, C, vid, nid, cid = {}, {}, {}, {}, {}
  local function put(r, t)
    local h, c = f(r, t)
    P[#P + 1] = V(cos(t) * r, h, sin(t) * r)
    C[#C + 1] = Color3.fromRGB(clamp(c[1], 0, 255), clamp(c[2], 0, 255), clamp(c[3], 0, 255))
  end
  put(0, 0)
  for _, r in ipairs(RINGS) do
    for s = 0, SEG - 1 do put(r, s * 6.28318530718 / SEG) end
  end
  local T, N = {}, table.create(#P, Vector3.zero)
  local function tri(a, b, c)
    T[#T + 1] = { a, b, c }
    local m = (P[b] - P[a]):Cross(P[c] - P[a])
    N[a] += m
    N[b] += m
    N[c] += m
  end
  for s = 0, SEG - 1 do
    local a, b = 2 + s, 2 + (s + 1) % SEG
    tri(1, b, a)   -- 从上往下看逆时针：Z 朝下的屏幕上，方位角往大是顺时针
    for k = 1, #RINGS - 1 do
      local p, q, r2, t2 = a + (k - 1) * SEG, b + (k - 1) * SEG, a + k * SEG, b + k * SEG
      tri(p, q, r2)
      tri(q, t2, r2)
    end
  end
  local lo, hi = math.huge, -math.huge
  for _, p in ipairs(P) do lo, hi = min(lo, p.Y), max(hi, p.Y) end
  local cy = (lo + hi) / 2
  for i, p in ipairs(P) do
    vid[i] = em:AddVertex(V(p.X, p.Y - cy, p.Z))
    nid[i] = em:AddNormal(N[i].Unit)
    cid[i] = em:AddColor(C[i], 1)
    if i % 200 == 0 then tick() end
  end
  for i, t in ipairs(T) do
    local id = em:AddTriangle(vid[t[1]], vid[t[2]], vid[t[3]])
    em:SetFaceNormals(id, { nid[t[1]], nid[t[2]], nid[t[3]] })
    em:SetFaceColors(id, { cid[t[1]], cid[t[2]], cid[t[3]] })
    if i % 200 == 0 then tick() end
  end
  local p = Bake.part(em)
  em:Destroy()
  if not p then return nil end
  p.Name = "Crater"
  p.Anchored = true
  p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = false, false, false, false
  p.Material = Enum.Material.Sand
  p.Color = Color3.new(1, 1, 1)
  return { part = p, cy = cy, size = V(EXT * 2, hi - lo, EXT * 2) }
end

function CM.start()
  if CM.kinds or CM.busy then return end
  CM.busy = true
  task.spawn(function()
    local ok, err = pcall(function()
      local Bake = require(RS:WaitForChild("Bake"))
      local out = {}
      for i = 1, 3 do
        out[i] = build(Bake, i * 7 + 3, function() task.wait() end)
        if not out[i] then error(Bake.fail or "烤不成", 0) end
        task.wait()
      end
      CM.kinds = out
    end)
    if not ok then CM.why = tostring(err) end
  end)
end

-- 摆一个：cf 原点在地面上、Y 轴顺着地面的法线；rc 坑口半径。没烤好返回 nil
function CM.put(cf, rc, seed, parent)
  local K = CM.kinds
  if not K then return nil end
  local k = K[seed % #K + 1]
  local p = k.part:Clone()
  p.Size = k.size * rc
  p.CFrame = cf * CFrame.new(0, k.cy * rc, 0)
  p.Parent = parent
  return p
end
CM._shape = shape

return CM
