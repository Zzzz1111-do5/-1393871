--!nocheck
-- 直升机刚体 + 教官（src/ReplicatedStorage/HeliPhys.lua 的 HP.body / bodyStep / instructor，第七十三包）：lune run tools/test/heli_body.luau [型号]
--   用户 12-09「直升机没有物理引擎」：Fly.lua 的直升机改成整架当刚体算（桨盘倾斜 → 力矩 → 角速度 → 姿态；拉力沿桨盘法线 → 加速度 → 速度 → 位置），
--   玩家给想要的姿态 / 升降，教官（同战雷）只能用这架真有的操纵力矩和功率去打杆。每一型都飞一遍：
--   ① 悬停：功率对得上性能表（HP.perf 的悬停功率，±0.06）、10 秒不飘（< 1 米）、升降 0；单旋翼歪一点（尾桨侧推力，主轴歪掉一半：0.5～4°），共轴 / 纵列不歪
--   ② 定速平飞 180 km/h：定得住高度、机头压 1～10°（桨盘比机身多倾几度：速度稳定 / 平尾）
--   ③ 最大平飞：扭矩到顶前能飞到的速度离性能表 ±8% 以内
--   ④ 爬升：最佳爬升速度、额定扭矩拉到底的爬升率离性能表 ±25% 以内（动态的：转速、旋翼入流跟着变）
--   ⑤ 滚转：0→27° 一秒以内；跷跷板式（AH-1W）比无铰式（虎）慢
--   ⑥ 涡环：垂直往下 9 米 / 秒进涡环，往前 60 km/h 不进；从垂直下降里停住比往前飞着停多掉高度
--   ⑦ 熄火自转（130 km/h）：教官放总距保住转速（25 秒后 95～108%）、下降 7～16 米 / 秒；落地前抬头 + 拉总距
--   ⑧ 最大起飞重量（按住 W 主减速器短时超扭矩到 110%）：AH-64E 离得了地、垂直爬得很慢（额定功率下地效外悬停升限 0），UH-60 爬得上去；
--      AH-1W 默认满挂（重量封顶到最大起飞重量）按住 W 能垂直爬
--   ⑨ 旋翼从停着转到 92%：5 秒以内
--   ⑩ 大坡度 / 倒飞：滚到 150° 教官不往死里拉总距（拉力朝下只会把飞机往下推：拉力收到重量的六成以下），再滚回来 3 秒内回平
--   ⑪ 姿态矩阵：HP.Rof → HP.attitude 来回一致；飞完还是正交的
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local roblox = require("@lune/roblox")

local function loadMod(name, env)
	local path = "src/ReplicatedStorage/" .. name .. ".lua"
	return luau.load(fs.readFile(path), { debugName = path, environment = env or {} })()
end
local mods = {}
local env
env = {
	Vector3 = roblox.Vector3, CFrame = roblox.CFrame, Color3 = roblox.Color3, Vector2 = roblox.Vector2,
	warn = function() end,
	script = { Parent = { WaitForChild = function(_, name) return { __n = name } end, FindFirstChild = function(_, name) return { __n = name } end } },
	require = function(m)
		local n = m.__n
		if mods[n] == nil then mods[n] = loadMod(n, env) end
		return mods[n]
	end,
}
local AD = loadMod("AirDefs", env)
local HP = loadMod("HeliPhys")
HP.M = AD.M
local deg, rad = math.deg, math.rad

local bad = 0
local function check(ok, msg)
	print((ok and "  通过 " or "  不对 ") .. msg)
	if not ok then bad += 1 end
end

local dt = 1 / 60
-- 一架试飞的直升机
local function newSim(id)
	local d = AD.D[id]
	local P = HP.params(d)
	local sim = { id = id, P = P, pf = HP.perf(P), m = P.mN, engK = 1, H0 = 300, C = {}, out = {}, t = 0, spdI = 0 }
	sim.B = HP.body(P, { 0, 0, 0 }, HP.Rof(0, 0, 0), { 0, 0, 0 }, "idle")
	return sim
end
local function V(s) return math.sqrt(s.B.v[1] ^ 2 + s.B.v[3] ^ 2) end
local function step(s, want)
	local B, P = s.B, s.P
	local e = { m = s.m, h = s.H0 + B.p[2], z = B.p[2] + P.hHub, engK = s.engK }
	HP.instructor(P, B, e, want, dt, s.C)
	HP.bodyStep(P, B, s.C, e, dt, s.out)
	if B.p[2] < 0 then   -- 地面（轮子）
		if B.v[2] < -0.5 then s.hitV = B.v[2] end
		B.p[2] = 0
		if B.v[2] < 0 then B.v[2] = 0 end
		B.v[1], B.v[3] = B.v[1] * 0.9, B.v[3] * 0.9
		B.w[1], B.w[2], B.w[3] = 0, 0, 0
		B.R = HP.Rof(math.atan2(B.R[3], B.R[9]), 0, 0)
		B.af, B.ar = 0, 0
	end
	s.t += dt
end
local function run(s, sec, want)
	for _ = 1, math.floor(sec / dt + 0.5) do step(s, want) end
end
local function holdSpeed(s, sec, vt, extra)
	for _ = 1, math.max(1, math.floor(sec / dt + 0.5)) do
		local err = vt - V(s)
		s.spdI = math.clamp(s.spdI + err * dt * 0.004, -0.25, 0.25)
		local want = { pitch = math.clamp(-0.02 * err - s.spdI, -0.45, 0.3), roll = 0, vy = 0 }
		if extra then for k, x in pairs(extra) do want[k] = x end end
		step(s, want)
	end
end
local function goAlt(s, y, sec)
	for _ = 1, sec do run(s, 1, { pitch = 0, roll = 0, vy = math.clamp((y - s.B.p[2]) * 0.2, -6, 8), drift = 1 }) end
end

-- 整套试飞（每一型都跑）：返回量到的数
local function flight(id)
	local s = newSim(id)
	local P, B, pf, out = s.P, s.B, s.pf, s.out
	local r = { id = id, P = P, pf = pf }
	B.S.mode = "fly"
	run(s, 6, { pitch = 0, roll = 0, colDirect = 0 })
	local t0 = s.t
	while B.p[2] < 100 and s.t - t0 < 90 do run(s, 0.25, { pitch = 0, roll = 0, colMax = true, drift = 1 }) end
	r.up = B.p[2] >= 100
	-- ① 悬停
	run(s, 12, { pitch = 0, roll = 0, vy = 0, drift = 1 })
	local x0, z0 = B.p[1], B.p[3]
	run(s, 10, { pitch = 0, roll = 0, vy = 0, drift = 1 })
	local _, rollH = HP.attitude(B)
	r.hoverTq, r.hoverRoll, r.hoverVy = out.tq, deg(rollH), B.v[2]
	r.drift = math.sqrt((B.p[1] - x0) ^ 2 + (B.p[3] - z0) ^ 2)
	-- ② 180 km/h
	goAlt(s, 250, 30)
	holdSpeed(s, 40, 180 / 3.6)
	r.v180, r.pitch180, r.vy180 = V(s) * 3.6, deg((HP.attitude(B))), B.v[2]
	-- ③ 最大平飞
	local vmax = 0
	for kmh = 200, 420, 6 do
		holdSpeed(s, 12, kmh / 3.6)
		if B.v[2] < -0.6 or out.tq > 1.02 then break end
		if math.abs(V(s) * 3.6 - kmh) < 8 then vmax = V(s) * 3.6 end
	end
	r.vmax = vmax
	holdSpeed(s, 25, 0)
	goAlt(s, 300, 30)
	run(s, 8, { pitch = 0, roll = 0, vy = 0, drift = 1 })
	-- ⑤ 滚转
	local tR = s.t
	for _ = 1, 150 do
		step(s, { pitch = 0, roll = rad(30), vy = 0 })
		local _, r2 = HP.attitude(B)
		if not r.roll27 and r2 > rad(27) then r.roll27 = s.t - tR end
	end
	run(s, 6, { pitch = 0, roll = 0, vy = 0, drift = 1 })
	-- ⑩ 倒飞：滚到 150°
	local tInv = -1
	for _ = 1, 3 * 60 do
		step(s, { pitch = 0, roll = rad(150), vy = 0 })
		local _, r2 = HP.attitude(B)
		if math.abs(r2) > rad(120) then tInv = math.max(tInv, out.T / (s.m * 9.81)) end
	end
	r.invOk = tInv > 0 and tInv < 0.6
	local tBack = s.t
	while s.t - tBack < 6 do
		step(s, { pitch = 0, roll = 0, vy = 0 })
		local p2, r2 = HP.attitude(B)
		if math.abs(r2) < rad(5) and math.abs(p2) < rad(10) then break end
	end
	r.invBack = s.t - tBack
	goAlt(s, 300, 40)
	-- ④ 爬升
	holdSpeed(s, 20, pf.vy)
	holdSpeed(s, 15, pf.vy, { colMax = true, vy = nil, tqMax = 1.0 })   -- 额定扭矩（性能表按额定功率算；按住 W 默认能超到 110%）
	r.roc = B.v[2]
	-- ⑥ 涡环
	holdSpeed(s, 25, 0, { drift = 1 })
	goAlt(s, 500, 40)
	run(s, 10, { pitch = 0, roll = 0, vy = 0, drift = 1 })
	local vrsV = 0
	for _ = 1, 8 * 60 do
		step(s, { pitch = 0, roll = 0, vy = -9, drift = 1 })
		vrsV = math.max(vrsV, out.vrs or 0)
	end
	local yA, tA = B.p[2], s.t
	while B.v[2] < -0.5 and s.t - tA < 25 do step(s, { pitch = 0, roll = 0, vy = 0, drift = 1 }) end
	r.vrsV, r.vrsLossV = vrsV, yA - B.p[2]
	goAlt(s, 500, 40)
	holdSpeed(s, 15, 60 / 3.6)
	local vrsF = 0
	for _ = 1, 8 * 60 do
		holdSpeed(s, dt, 60 / 3.6, { vy = -9 })
		vrsF = math.max(vrsF, out.vrs or 0)
	end
	yA, tA = B.p[2], s.t
	while B.v[2] < -0.5 and s.t - tA < 25 do holdSpeed(s, dt, 60 / 3.6) end
	r.vrsF, r.vrsLossF = vrsF, yA - B.p[2]
	-- ⑦ 熄火自转
	for _ = 1, 50 do holdSpeed(s, 1, 130 / 3.6, { vy = math.clamp((800 - B.p[2]) * 0.15, -8, 12) }) end
	holdSpeed(s, 10, 130 / 3.6)
	B.S.mode = "off"
	s.engK = 0
	local tO = s.t
	while s.t - tO < 25 do holdSpeed(s, dt, 130 / 3.6) end
	r.autoOm, r.autoVy = B.S.om, -B.v[2]
	s.hitV = nil
	while B.p[2] > 40 do holdSpeed(s, dt, 130 / 3.6) end
	while B.p[2] > 8 do step(s, { pitch = rad(14), roll = 0, vy = 0 }) end
	while B.p[2] > 0.05 do step(s, { pitch = rad(3), roll = 0, colMax = true }) end
	r.autoHit = -(s.hitV or 0)
	-- ⑪ 正交
	local R = B.R
	local function dot(a, b, c, x, y, z) return a * x + b * y + c * z end
	local e1 = math.abs(dot(R[1], R[4], R[7], R[1], R[4], R[7]) - 1) + math.abs(dot(R[2], R[5], R[8], R[2], R[5], R[8]) - 1)
		+ math.abs(dot(R[1], R[4], R[7], R[2], R[5], R[8])) + math.abs(dot(R[2], R[5], R[8], R[3], R[6], R[9]))
	r.ortho = e1 < 1e-6
	return r
end

local only = process.args[1]
local ids = {}
for id, d in pairs(AD.D) do
	if d.kind == "heli" and d.rotor and not d.like and (not only or id == only) then table.insert(ids, id) end
end
table.sort(ids)
local R = {}
print(string.format("① ～ ⑦ 逐型试飞（%d 型）", #ids))
for _, id in ipairs(ids) do
	local r = flight(id)
	R[id] = r
	local P, pf = r.P, r.pf
	print(string.format("  %-7s %-11s 悬停 %.2f/%.2f 坡度 %4.1f° 飘 %.1f 米 | 180 km/h 俯仰 %4.1f° 升降 %5.2f | 最大 %3.0f/%3.0f km/h | 爬升 %4.1f/%4.1f | 滚转 27° %.2f 秒 | 倒飞回平 %.1f 秒 | 涡环 %.2f/%.2f 多掉 %.0f/%.0f 米 | 自转 %3.0f%% %4.1f 米/秒 触地 %.1f",
		id, P.hub .. "/" .. P.layout, r.hoverTq, pf.pHover, r.hoverRoll, r.drift, r.pitch180, r.vy180, r.vmax, pf.vmax * 3.6, r.roc, pf.roc, r.roll27 or -1, r.invBack,
		r.vrsV, r.vrsF, r.vrsLossV, r.vrsLossF, r.autoOm * 100, r.autoVy, r.autoHit))
end
local function every(f, msg)
	local badIds = {}
	for _, id in ipairs(ids) do if not f(R[id]) then table.insert(badIds, id) end end
	check(#badIds == 0, msg .. ((#badIds > 0) and ("（" .. table.concat(badIds, " ") .. "）") or ""))
end
every(function(r) return r.up end, "都能起飞爬到 100 米")
every(function(r) return math.abs(r.hoverTq - r.pf.pHover) < 0.06 end, "悬停功率对得上性能表（±0.06）")
every(function(r) return r.drift < 1 and math.abs(r.hoverVy) < 0.1 end, "悬停 10 秒飘移 < 1 米、升降 < 0.1 米/秒")
every(function(r)
	if r.P.layout == "single" and r.P.tail then return math.abs(r.hoverRoll) > 0.5 and math.abs(r.hoverRoll) < 4 end
	return math.abs(r.hoverRoll) < 0.5
end, "悬停坡度：单旋翼 0.5～4°（尾桨侧推一半靠主轴歪掉），共轴 / 纵列 < 0.5°")
every(function(r) return math.abs(r.v180 - 180) < 6 and math.abs(r.vy180) < 0.2 and r.pitch180 < -1 and r.pitch180 > -10 end, "180 km/h 平飞定高、机头压 1～10°")
every(function(r) return r.pf.vmax <= 0 or math.abs(r.vmax / (r.pf.vmax * 3.6) - 1) < 0.08 end, "最大平飞速度离性能表 ±8%")
every(function(r) return r.pf.roc <= 0 or math.abs(r.roc / r.pf.roc - 1) < 0.25 end, "最佳爬升速度、额定扭矩的爬升率离性能表 ±25%")
every(function(r) return r.roll27 ~= nil and r.roll27 < 1.0 end, "滚转 0→27° 一秒以内")
every(function(r) return r.vrsV > 0.5 and r.vrsF < 0.05 end, "垂直下降 9 米/秒进涡环，往前 60 km/h 不进")
every(function(r) return r.vrsLossV >= r.vrsLossF - 1 end, "从涡环里停住比往前飞着停多掉（或一样）")
every(function(r) return r.autoOm > 0.95 and r.autoOm < 1.08 and r.autoVy > 7 and r.autoVy < 16 end, "熄火自转：转速保住（95～108%）、下降 7～16 米/秒")
every(function(r) return r.autoHit < 10.7 end, "自转落地：抬头 + 拉总距，触地下降 < 10.7 米/秒（不摔）")
every(function(r) return r.invOk and r.invBack < 3 end, "滚到 150°：拉力收到重量的六成以下（不往下推），滚回来 3 秒内回平")
every(function(r) return r.ortho end, "飞完姿态矩阵还是正交的")
if R.ah1w and R.tiger then
	check(R.ah1w.roll27 > R.tiger.roll27, string.format("跷跷板式 AH-1W 滚得比无铰式虎慢（%.2f > %.2f 秒）", R.ah1w.roll27, R.tiger.roll27))
end

-- ⑧ 最大起飞重量
-- 垂直起飞按住 W 25 秒：爬多高、最后的爬升率、扭矩（m 不给按正常起飞重量）
local function vclimb(id, m)
	local s = newSim(id)
	if m then s.m = m end
	s.B.S.mode = "fly"
	run(s, 6, { pitch = 0, roll = 0, colDirect = 0 })
	local t0 = s.t
	while s.B.p[2] < 3 and s.t - t0 < 20 do step(s, { pitch = 0, roll = 0, colMax = true, drift = 1 }) end
	local ige = s.B.p[2] >= 3
	run(s, 25, { pitch = 0, roll = 0, colMax = true, drift = 1 })
	return ige, s.B.p[2], s.B.v[2], s.out.tq, HP.perf(s.P, s.m)
end
if not only or only == "ah64e" or only == "uh60" then
	print("⑧ 最大起飞重量（按住 W：主减速器短时超扭矩到 110%）")
	local P64 = HP.params(AD.D.ah64e)
	local _, _, vyN = vclimb("ah64e")
	local ige, y, vy, tq, pfh = vclimb("ah64e", P64.mMax)
	check(ige and vy < 2.5 and vy < vyN * 0.35 and tq > 1.02 and tq < 1.12 and pfh.hoge < 1,
		string.format("AH-64E 最大起飞重量：离得了地，垂直爬得很慢（%.1f 米 / 秒，正常重量 %.1f；扭矩 %.0f%%；性能表额定功率下地效外悬停升限 %.0f 米）", vy, vyN, tq * 100, pfh.hoge))
	ige, y, vy, tq, pfh = vclimb("uh60", HP.params(AD.D.uh60).mMax)
	check(ige and y >= 60 and pfh.hoge > 500, string.format("UH-60 最大起飞重量：能垂直爬上去（25 秒 %.0f 米；性能表地效外悬停升限 %.0f 米）", y, pfh.hoge))
	local Pw = HP.params(AD.D.ah1w)
	local mw = HP.mass(Pw, 1, { "aim9l", "aim9l", "agm114", "agm114", "ffar", "ffar" }, { 1, 1, 4, 4, 19, 19 }, "m197", 750, AD.D.ah1w.st)
	ige, y, vy, tq = vclimb("ah1w", mw)
	check(mw <= Pw.mMax + 1e-6 and ige and vy > 0.5, string.format("AH-1W 默认满挂（重量封顶到最大起飞重量 %.0f kg）：按住 W 能垂直爬（%.1f 米 / 秒，扭矩 %.0f%%）", mw, vy, tq * 100))
end

-- ⑨ 旋翼转起来
print("⑨ 旋翼从停着转到 92%")
local slow = {}
for _, id in ipairs(ids) do
	local P = HP.params(AD.D[id])
	local S = HP.new(P, "fly")
	S.om, S.pe = 0, 0
	local U = { m = P.mN, col = 0, vn = 0, vt = 0, V = 0, h = 0, z = P.hHub }
	local o, t = {}, 0
	while S.om < 0.92 and t < 10 do HP.step(P, S, U, dt, o) t += dt end
	if t >= 5 then table.insert(slow, string.format("%s %.1f", id, t)) end
end
check(#slow == 0, "都在 5 秒以内" .. ((#slow > 0) and ("（" .. table.concat(slow, "、") .. "）") or ""))

-- ⑪ 姿态
print("⑪ 姿态矩阵")
local worst = 0
for _, a in ipairs({ { 0.3, 0.2, -0.4 }, { -2.5, -0.6, 1.2 }, { 1.0, 0.05, 2.9 }, { 0, -1.2, 0 } }) do
	local B = { R = HP.Rof(a[1], a[2], a[3]) }
	local p, r = HP.attitude(B)
	worst = math.max(worst, math.abs(p - a[2]), math.abs(r - a[3]))
	-- 同 CFrame.Angles(0, yaw, 0) * CFrame.Angles(pitch, 0, −roll)
	local cf = roblox.CFrame.Angles(0, a[1], 0) * roblox.CFrame.Angles(a[2], 0, -a[3])
	local c = { cf:GetComponents() }
	for i = 1, 9 do worst = math.max(worst, math.abs(c[i + 3] - B.R[i])) end
end
check(worst < 1e-6, string.format("HP.Rof 同 CFrame.Angles、HP.attitude 读回来一样（最大差 %.1e）", worst))

print(bad == 0 and "全部通过" or ("有 " .. bad .. " 项不对"))
process.exit(bad == 0 and 0 or 1)
