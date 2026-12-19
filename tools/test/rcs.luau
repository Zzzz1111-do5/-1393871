--!nocheck
-- 雷达反射截面（src/ReplicatedStorage/Rcs.lua，纯数据 + 公式，一两秒跑完）：lune run tools/test/rcs.luau
--   用户 12-08「挂导弹要能影响隐身 你把rcs做的细节一点」
--   ① 每一型都有迎头值和外形类别；隐身机干净构型迎头很小、侧面 / 尾后 / 下面大一些（RC.summary）
--   ② 挂导弹影响隐身：同一架隐身机挂了外挂迎头大几十上百倍、被发现距离远几倍（歼-20「野兽」、F-35「野兽」）；挂在弹舱里的不算；
--      打光了（Stores 全 0）变小，但空挂架还在（比干净大）；抛了副油箱变小；多联挂架另算挂架梁；外挂按弹的尺寸（大弹比小弹大）
--   ③ 弹舱：主弹舱开门迎头大、从正下方看更大；侧弹舱：歼-20 闭门（转出的中间门开着最大，转出去以后门关上、弹在外面）
--   ④ 起落架放下、被打坏（WtaP）变大
--   ⑤ 方位：三维——普通飞机正侧面最大（镜面闪），隐身机前缘法线方向一道窄尖峰（F-22 42°）、斜垂尾侧闪在侧面偏上（外倾角）；从正下方看最大；
--      细纹：一样的方位每次一样（确定的）
--   ⑥ 波段：隐身机 L > S > C > X > Ku；普通飞机不分波段
--   ⑦ 雷达方程：rangeK = (σ / 5)^(1/4)；方位图 RC.polar 一圈 n 个、都是正数
--   ⑧ 实体：RC.ofModel 读属性（Model / Load / Stores / Bay / Gear / WtaP），属性没变用缓存、变了重算；RC.emAt 按 CFrame 算方位
--   ⑨ 雷达表：机载雷达都是 X 波段；地面防空雷达每一型都有搜索 / 跟踪波段（GroundRadars）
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
local RC = loadMod("Rcs")
local RD = loadMod("Radars")
local GR = loadMod("GroundRadars")

local bad = 0
local function check(ok, msg)
	print((ok and "  通过 " or "  不对 ") .. msg)
	if not ok then bad += 1 end
end
local function fmt(x) return (x < 0.1) and string.format("%.3g", x) or string.format("%.1f", x) end
local function build(id, preset, o)
	local d = AD.get(id)
	o = o or {}
	o.W = AD.W
	if preset then o.load = AD.presetLoad(d, preset) end
	return RC.build(d, o), d
end
local function sm(S, band) return RC.summary(S, band) end

print("① 每一型：迎头值、外形类别")
local missing, ids = {}, {}
local adSrc = fs.readFile("src/ReplicatedStorage/AirDefs.lua")
for id in string.gmatch(adSrc, "\nD%.([%w_]+) = ") do
	table.insert(ids, id)
	if RC.FRONT[id] == nil then table.insert(missing, id) end
end
table.sort(missing)
check(#ids > 40 and #missing == 0, string.format("%d 型都写了迎头 RCS", #ids) .. ((#missing > 0) and ("（缺：" .. table.concat(missing, " ") .. "）") or ""))
local clsBad = {}
for id, af in pairs(RC.AF) do if not RC.CLS[af.cls] then table.insert(clsBad, id) end end
check(#clsBad == 0, "外形类别都在 CLS 里")
for _, id in ipairs({ "f22", "f35", "j20", "j35", "su57" }) do
	check(RC.clsOf(AD.get(id)) == "stealth" and RC.AF[id].le ~= nil and RC.AF[id].cant ~= nil, id .. "：隐身类、写了前缘后掠角和垂尾外倾角")
end
for _, id in ipairs({ "b2", "gj11", "j36" }) do check(RC.clsOf(AD.get(id)) == "wing", id .. "：飞翼 / 无尾") end
check(RC.clsOf(AD.get("ah64d")) == "heli" and RC.clsOf(AD.get("rah66")) == "hstealth", "直升机默认 heli，科曼奇 hstealth")
local f22 = sm(build("f22"))
check(f22.front < 0.001 and f22.side > f22.front * 10 and f22.rear > f22.front * 3 and f22.below > f22.side,
	string.format("F-22 干净：迎头 %s < 侧面 %s、尾后 %s < 正下方 %s m²", fmt(f22.front), fmt(f22.side), fmt(f22.rear), fmt(f22.below)))
local su27 = sm(build("su27"))
check(su27.front > 10 and su27.side > su27.front * 10, string.format("苏-27 干净：迎头 %s、侧面 %s m²", fmt(su27.front), fmt(su27.side)))
local j10a = RC.build(AD.get("j10"), { key = "cn_j10a", W = AD.W })
check(RC.frontOf(AD.get("j10"), "cn_j10a") == 3 and RC.frontOf(AD.get("j10")) == 1.5 and sm(j10a).front > 2, "科技树版本自己的迎头（歼-10A 3 m²，歼-10C 1.5 m²）")

print("② 挂导弹影响隐身（12-08 用户「挂导弹要能影响隐身」）")
local j20aa, j20d = build("j20", "aa")
local j20b = build("j20", "beast")
local a, b = sm(j20aa), sm(j20b)
check(j20aa.nExt == 0 and j20aa.nBay > 0 and a.front < 0.02, string.format("歼-20 全挂弹舱（%d 枚）：迎头照样 %s m²（弹舱里的不算）", j20aa.nBay, fmt(a.front)))
check(j20b.nExt > 0 and b.front > a.front * 30 and RC.rangeK(b.front) > RC.rangeK(a.front) * 2.5,
	string.format("歼-20「野兽」挂 %d 件外挂：迎头 %s → %s m²，被发现距离 ×%.1f", j20b.nExt, fmt(a.front), fmt(b.front), RC.rangeK(b.front) / RC.rangeK(a.front)))
check(b.side > a.side * 30, string.format("侧面更明显：%s → %s m²（圆柱形的弹侧面是镜面）", fmt(a.side), fmt(b.side)))
local f35a, f35b = sm(build("f35", "aa")), sm(build("f35", "beast"))
check(f35b.front > f35a.front * 30, string.format("F-35「野兽」：迎头 %s → %s m²", fmt(f35a.front), fmt(f35b.front)))
-- 打光了：外挂没了、挂架还在
local ld = AD.presetLoad(j20d, "beast")
local zero = {}
for i = 1, #ld do zero[i] = 0 end
local j20e = sm(RC.build(j20d, { load = ld, stores = zero, W = AD.W }))
check(j20e.front < b.front * 0.2 and j20e.front > a.front * 2, string.format("打光了（Stores 全 0）：迎头 %s m²（比满挂 %s 小、比干净 %s 大——空挂架还在）", fmt(j20e.front), fmt(b.front), fmt(a.front)))
local one = {}
for i, s in ipairs(j20d.st) do one[i] = ld[i] and AD.count(s, ld[i]) or 0 end
local half = table.clone(one)
for i, w in ipairs(ld) do if w == "kd88" and half[i] > 0 then half[i] = 0 break end end
local j20h = sm(RC.build(j20d, { load = ld, stores = half, W = AD.W }))
check(j20h.front < b.front and j20h.front > j20e.front, string.format("打出去一枚 KD-88：%s → %s m²", fmt(b.front), fmt(j20h.front)))
-- 副油箱抛了
local f16d = AD.get("f16")
local f16ld
for _, p in ipairs(f16d.presets or {}) do
	local l = AD.presetLoad(f16d, p.key)
	for _, w in ipairs(l) do if w and AD.W[w] and AD.W[w].kind == "tank" then f16ld = l end end
	if f16ld then break end
end
if f16ld then
	local full, drop = {}, {}
	for i, s in ipairs(f16d.st) do
		full[i] = f16ld[i] and AD.count(s, f16ld[i]) or 0
		drop[i] = (f16ld[i] and AD.W[f16ld[i]].kind == "tank") and 0 or full[i]
	end
	local s1 = sm(RC.build(f16d, { load = f16ld, stores = full, W = AD.W }))
	local s2 = sm(RC.build(f16d, { load = f16ld, stores = drop, W = AD.W }))
	check(s2.side < s1.side * 0.8, string.format("F-16 抛了副油箱：侧面 %s → %s m²", fmt(s1.side), fmt(s2.side)))
else
	check(false, "F-16 有带副油箱的预设")
end
-- 弹越大越大
local small, big = RC.storeSig(AD.W.aim9x or AD.W.pl10), RC.storeSig(AD.W.aim120)
local huge = RC.storeSig(AD.W.tk370)
check(small.n < big.n and big.n < huge.n and small.b < big.b and big.b < huge.b,
	string.format("按弹的尺寸：近距弹迎头 %s < 中距弹 %s < 副油箱 %s m²", fmt(small.n), fmt(big.n), fmt(huge.n)))
-- 多联挂架
local h6 = build("h6k", "bomb")
local racks = 0
for _, e in ipairs(h6.ext) do if e.pylon and e.n == RC.RACK.n then racks += 1 end end
check(racks > 0, string.format("轰-6K 多联挂架另算挂架梁（%d 个）", racks))

print("③ 弹舱门")
local cl = sm(build("j20", "aa"))
local op = build("j20", "aa", { bay = 1 })
local o = sm(op)
check(o.front > cl.front * 50 and o.below > o.front * 5, string.format("主弹舱开门：迎头 %s → %s m²、正下方 %s m²", fmt(cl.front), fmt(o.front), fmt(o.below)))
local half2 = sm(build("j20", "aa", { bay = 0.5 }))
check(half2.front > cl.front and half2.front < o.front, "开一半在中间")
local sMid, sOut = sm(build("j20", "aa", { bayS = 0.5 })), sm(build("j20", "aa", { bayS = 1 }))
check(sMid.front > sOut.front and sOut.front > cl.front * 5, string.format("歼-20 侧弹舱：转出的中间门开着 %s m²，转出去门关上（弹挂在外面）%s m²，都比关着 %s 大",
	fmt(sMid.front), fmt(sOut.front), fmt(cl.front)))
local f22s = sm(build("f22", "aa", { bayS = 1 }))
check(f22s.front > f22.front * 20, string.format("F-22 侧弹舱（没有闭门）伸出 AIM-9：门一直开着 %s m²", fmt(f22s.front)))

print("④ 起落架、损伤")
local gd = sm(build("f22", nil, { gear = 1 }))
check(gd.front > f22.front * 100 and gd.below > gd.front, string.format("F-22 放起落架：迎头 %s m²（正下方 %s）", fmt(gd.front), fmt(gd.below)))
local dm = sm(build("f22", nil, { wtaP = "999599" }))
local dm2 = sm(build("f22", nil, { wtaP = "339059" }))
check(dm.front > f22.front * 10 and dm2.front > dm.front, string.format("打坏一块：%s m²，打烂几块：%s m²", fmt(dm.front), fmt(dm2.front)))
local dmOk = sm(build("f22", nil, { wtaP = "999999" }))
check(math.abs(dmOk.front - f22.front) < 1e-9, "满血不加")

print("⑤ 方位（三维）")
local S22 = build("f22")
local function at(S, az, el) return RC.atAE(S, az, el or 0) end
local spike, nb1, nb2 = at(S22, 42), at(S22, 30), at(S22, 55)
check(spike > nb1 * 5 and spike > nb2 * 5, string.format("F-22 前缘 42° 的尖峰 %s m²，旁边 30° %s、55° %s", fmt(spike), fmt(nb1), fmt(nb2)))
check(at(S22, -42) > nb1 * 5, "左右对称（−42° 也有）")
local up, lv = at(S22, 90, 28), at(S22, 90, 10)
check(up > lv * 3, string.format("斜垂尾侧闪：侧面偏上 28° %s m²，偏上 10° %s m²", fmt(up), fmt(lv)))
local S27 = build("su27")
check(at(S27, 90) > at(S27, 70) * 3, string.format("苏-27 正侧面镜面闪：90° %s、70° %s m²", fmt(at(S27, 90)), fmt(at(S27, 70))))
check(at(S27, 0, -90) > at(S27, 0, -10) * 10, "从正下方看是大平面")
check(at(S22, 13.7, 3.1) == at(S22, 13.7, 3.1), "细纹是确定的（同一方位每次一样）")
local rr = {}
for i = 0, 20 do rr[#rr + 1] = at(S22, 5 + i * 0.5) end
local mx, mn = math.max(table.unpack(rr)), math.min(table.unpack(rr))
check(mx / mn > 1.5, string.format("细纹：迎头附近 5～15° 之间 σ 跳 %.1f 倍（散射点干涉）", mx / mn))
-- 外挂的方位：从上面看翼下的被机翼挡住
local fb = build("f16", "aa")
local fromUp, fromDown = RC.atAE(fb, 0, 89), RC.atAE(fb, 0, -89)
local cleanUp, cleanDown = RC.atAE(build("f16"), 0, 89), RC.atAE(build("f16"), 0, -89)
check(fromDown - cleanDown > (fromUp - cleanUp) * 2, string.format("翼下外挂从下面看多 %s m²、从上面看只多 %s m²（被机翼挡住）", fmt(fromDown - cleanDown), fmt(fromUp - cleanUp)))

print("⑥ 波段")
local bx, bku, bc, bs, bl = sm(S22, "X").front, sm(S22, "Ku").front, sm(S22, "C").front, sm(S22, "S").front, sm(S22, "L").front
check(bl > bs and bs > bc and bc > bx and bx > bku, string.format("F-22 迎头：Ku %s < X %s < C %s < S %s < L %s m²", fmt(bku), fmt(bx), fmt(bc), fmt(bs), fmt(bl)))
check(math.abs(sm(S27, "S").front - sm(S27, "X").front) < 1e-9, "普通飞机不分波段")
local Sb = build("j20", "beast")
check(sm(Sb, "L").front < sm(Sb, "X").front * 2, "外挂不分波段（隐身机挂满了，L 波段也就大一点）")

print("⑦ 雷达方程、方位图")
check(math.abs(RC.rangeK(5) - 1) < 1e-9 and math.abs(RC.rangeK(80) - 2) < 1e-9 and math.abs(RD.rangeK(0.0003) - RC.rangeK(0.0003)) < 1e-12,
	"rangeK = (σ / 5)^(1/4)（Rcs 和 Radars 一样）")
local pol = RC.polar(S22, 72, 0)
local allPos = #pol == 72
for _, v in ipairs(pol) do if not (v > 0) then allPos = false end end
check(allPos and math.abs(pol[1] - RC.atAE(S22, 0, 0)) < 1e-12 and math.abs(pol[19] - RC.atAE(S22, 90, 0)) < 1e-12, "方位图一圈 72 个、从机头顺时针")

print("⑧ 实体（属性）")
local CF = roblox.CFrame
local function fakeEm(attrs)
	local m = { a = attrs }
	function m:GetAttribute(k) return self.a[k] end
	return m
end
local em = fakeEm({ Model = "j20", Load = table.concat((function() local t = {} for i = 1, #ld do t[i] = ld[i] or "" end return t end)(), ",") })
local S1 = RC.ofModel(em, AD)
check(S1 ~= nil and S1.nExt > 0 and RC.ofModel(em, AD) == S1, "按 Model / Load 建状态；属性没变用缓存")
local st = {}
for i = 1, #one do st[i] = string.char(48 + one[i]) end
em.a.Stores = table.concat(st)
local S2 = RC.ofModel(em, AD)
check(S2 ~= S1 and S2.nExt == S1.nExt, "Stores 写了（满）：重算、件数一样")
for i = 1, #one do st[i] = "0" end
em.a.Stores = table.concat(st)
local S3 = RC.ofModel(em, AD)
check(S3.nExt == 0 and sm(S3).front < sm(S2).front, "Stores 全 0：外挂没了（挂架还在）")
em.a.Bay = 1
check(sm(RC.ofModel(em, AD)).front > sm(S3).front * 5, "Bay = 1：主弹舱开门")
-- 方位按 CFrame：机头朝 -Z，雷达在正前方 / 正侧面
local cf = CF.new(0, 1000, 0)
local front = RC.emAt(em, cf, roblox.Vector3.new(0, 1000, -10000), "X", AD)
local side = RC.emAt(em, cf, roblox.Vector3.new(10000, 1000, 0), "X", AD)
check(side > front * 3, string.format("emAt：正前方 %s、正侧面 %s m²（按 CFrame 算方位）", fmt(front), fmt(side)))
check(RC.emAt(fakeEm({ Model = "tank99" }), cf, roblox.Vector3.new(0, 0, -100), "X", AD) == RC.SIGMA0, "不是飞机：按 5 m²")

print("⑨ 雷达波段")
local rbad = {}
for k, r in pairs(RD.T) do if r.band ~= "X" then table.insert(rbad, k) end end
check(#rbad == 0, "机载火控雷达都是 X 波段")
local gbad = {}
for id in pairs(GR.DEF) do
	local r = GR.of(id)
	if not (r and r.band and r.tband and GR.BAND[id]) then table.insert(gbad, id) end
end
table.sort(gbad)
check(#gbad == 0, "地面防空雷达每一型都有搜索 / 跟踪波段" .. ((#gbad > 0) and ("（缺：" .. table.concat(gbad, " ") .. "）") or ""))
check(GR.of("gepard1a2").band == "S" and GR.of("gepard1a2").tband == "Ku" and GR.of("patriot").band == "C", "猎豹 S 搜索 / Ku 跟踪、爱国者 C 波段")

print(bad == 0 and "全部通过" or ("有 " .. bad .. " 项不对"))
process.exit(bad == 0 and 0 or 1)
