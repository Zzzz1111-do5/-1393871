-- 挡车的「离得远直接跳过」（VehCollide.apart，12-02 卡顿排查）：python3 tools/mock/run.py tools/mock/vcfast.lua
--   电脑车每一步对身边一百多格里的每辆车、每个残骸算好几遍分离轴（SAT），服务器纯脚本里占一成半；现在中心隔得够远（√2 ×（两个外接圆半径 + SKIN））
--   就不算——数学上保证那种情况 SAT ≤ −SKIN，resolve / sweep 里本来就什么都不做。这里和不跳过的原写法（下面 ref*，照抄改之前的）逐位对照：
--   ① 随机摆的车、残骸（平放的、侧翻的、俯仰的），两万组 resolve + sweep：挡完的位置、碰着的列表（法线、深度、新撞 / 原来叠着）、sweep 找到的那个，一个都不能差
--   ② 省了多少：SAT 调用次数
local R = dofile(MOCK_DIR .. "/rbx.lua")
dofile(MOCK_DIR .. "/load.lua")(R, SRC_DIR)
local RS = R.services.ReplicatedStorage
local VC = R.require(RS:FindFirstChild("VehCollide"))
local CF, V3, Ang = R.CFrame.new, R.Vector3.new, R.CFrame.Angles
local fails = 0
local function check(ok, what)
  print((ok and "  通过 " or "  不对 ") .. what)
  if not ok then fails = fails + 1 end
end
-- 改之前的写法（不跳过）：只用 VC 里没改的 boxYaw / yOver / sat
local function refResolve(me, old, d, obs, dt)
  local C = VC
  local px, pz = me.x, me.z
  local b0 = C.boxYaw(old.x, old.y, old.z, old.yaw, d)
  local allow = {}
  for i, o in ipairs(obs) do
    local a = -C.SKIN
    if C.yOver(b0, o.box) > C.Y_TOL then
      local dep0 = C.sat(b0, o.box)
      if dep0 > C.SKIN then a = dep0 end
    end
    allow[i] = a
  end
  local hits, seen = {}, {}
  for i, o in ipairs(obs) do
    if allow[i] > C.SKIN then
      local b = C.boxYaw(px, me.y, pz, me.yaw, d)
      if C.yOver(b, o.box) > C.Y_TOL then
        local dep, nx, nz = C.sat(b, o.box)
        if dep > 0 then
          local s = math.min(dep, C.SEP_V * (o.share or 1) * dt)
          px, pz = px + nx * s, pz + nz * s
          allow[i] = math.max(C.SKIN, math.min(allow[i], dep - s))
          seen[i] = true
          table.insert(hits, { o = o, nx = nx, nz = nz, dep = dep, fresh = false, pre = true })
        end
      end
    end
  end
  for _ = 1, 3 do
    local moved = false
    for i, o in ipairs(obs) do
      local b = C.boxYaw(px, me.y, pz, me.yaw, d)
      if C.yOver(b, o.box) > C.Y_TOL then
        local dep, nx, nz = C.sat(b, o.box)
        if dep > allow[i] then
          if not seen[i] then
            seen[i] = true
            table.insert(hits, { o = o, nx = nx, nz = nz, dep = dep, fresh = allow[i] <= C.SKIN })
          end
          local push = dep - allow[i]
          px, pz = px + nx * push, pz + nz * push
          moved = true
        end
      end
    end
    if not moved then break end
  end
  return px, pz, hits
end
local function refSweep(x, y, z, hx, hz, d, ahead, obs, skip)
  local C = VC
  local m = math.sqrt(hx * hx + hz * hz)
  if m < 1e-6 then return nil end
  hx, hz = hx / m, hz / m
  local b = { x = x + hx * ahead / 2, z = z + hz * ahead / 2, fx = hx, fz = hz, rx = -hz, rz = hx, hf = d.L / 2 + ahead / 2, hr = d.W / 2 + 1.5,
    y0 = y, y1 = y + d.H }
  local best, bo = nil, nil
  for _, o in ipairs(obs) do
    if o ~= skip and C.yOver(b, o.box) > C.Y_TOL and C.sat(b, o.box) > 0 then
      local along = (o.box.x - x) * hx + (o.box.z - z) * hz
      if along > 0 and (not best or along < best) then best, bo = along, o end
    end
  end
  return best, bo
end

local seed = 12345
local function rnd() seed = (seed * 1103515245 + 12345) % 2147483648 return seed / 2147483648 end
local function rr(a, b) return a + (b - a) * rnd() end
local DEFS = {}
for i = 1, 6 do DEFS[i] = { L = rr(10, 32), W = rr(6, 14), H = rr(5, 9) } end
local function same(a, b) return a == b or (a ~= a and b ~= b) end
local nSat = 0
local sat0 = VC.sat
local counting = false
VC.sat = function(a, b) if counting then nSat = nSat + 1 end return sat0(a, b) end
local diffs, cases, satRef, satNew, nHit = 0, 0, 0, 0, 0
for k = 1, 20000 do
  local d = DEFS[1 + k % #DEFS]
  local spread = (k % 3 == 0) and 40 or ((k % 3 == 1) and 120 or 25)
  local obs = {}
  for j = 1, 1 + math.floor(rnd() * 14) do
    local od = DEFS[1 + math.floor(rnd() * #DEFS)]
    local cf = CF(rr(-spread, spread), rr(-1, 3), rr(-spread, spread))
      * Ang(rr(-0.4, 0.4) * ((j % 4 == 0) and 4 or 1), rr(-3.2, 3.2), rr(-0.3, 0.3) * ((j % 5 == 0) and 5 or 1))
    obs[j] = { box = VC.box(cf, V3(od.W, od.H, od.L), (j % 3 == 0) and rr(0, 2) or nil), share = rnd() }
  end
  local ox, oz, oyaw = rr(-spread, spread) * 0.5, rr(-spread, spread) * 0.5, rr(-3.2, 3.2)
  local me = { x = ox + rr(-3, 3), y = 0, z = oz + rr(-3, 3), yaw = oyaw + rr(-0.2, 0.2) }
  local old = { x = ox, y = 0, z = oz, yaw = oyaw }
  me.y = rr(-1, 2)
  old.y = me.y
  local dt = rr(0.01, 0.1)
  counting = true
  nSat = 0
  local x1, z1, h1 = refResolve(me, old, d, obs, dt)
  satRef = satRef + nSat
  nSat = 0
  local x2, z2, h2 = VC.resolve(me, old, d, obs, dt)
  satNew = satNew + nSat
  local ok = same(x1, x2) and same(z1, z2) and #h1 == #h2
  for i = 1, math.min(#h1, #h2) do
    local a, b = h1[i], h2[i]
    if a.o ~= b.o or not same(a.nx, b.nx) or not same(a.nz, b.nz) or not same(a.dep, b.dep) or a.fresh ~= b.fresh or a.pre ~= b.pre then ok = false end
  end
  if #h1 > 0 then nHit = nHit + 1 end
  local hx, hz, ahead = rr(-1, 1), rr(-1, 1), rr(5, 60)
  nSat = 0
  local s1, o1 = refSweep(ox, me.y, oz, hx, hz, d, ahead, obs)
  satRef = satRef + nSat
  nSat = 0
  local s2, o2 = VC.sweep(ox, me.y, oz, hx, hz, d, ahead, obs)
  satNew = satNew + nSat
  counting = false
  if not same(s1, s2) or o1 ~= o2 then ok = false end
  cases = cases + 1
  if not ok then
    diffs = diffs + 1
    if diffs <= 3 then print("  不一样：第 " .. k .. " 组", x1, x2, z1, z2, #h1, #h2, s1, s2) end
  end
end
VC.sat = sat0
check(diffs == 0, string.format("① %d 组 resolve + sweep（%d 组真碰上了）：和不跳过的写法逐位一样（不一样的 %d 组）", cases, nHit, diffs))
check(satNew < satRef, string.format("② SAT 调用：%d → %d（%.0f%%；电脑车实战里隔得更开，省得更多）", satRef, satNew, 100 * satNew / math.max(1, satRef)))
print(fails == 0 and "全部通过" or ("有 " .. fails .. " 项不对"))
TEST_CODE = (fails == 0) and 0 or 1
