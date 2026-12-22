-- 《赤桥雪谷》：离线把 codex 那段客户端脚本（打过补丁的 VermilionDetail）跑一遍——这台机器开不了 Studio，脚本里用到的引擎接口
--   （AssetService 的 EditableMesh / EditableImage、EncodingService 的 Base64 / Zstd、实例树、事件）这里各搭一个替身，数据全是真的：
--   并好的地点文件里的 VP_Source、Workspace.VermilionPass（房子那几类全带、林子只带镜头附近的格、雪山全带）。
--   查的是：脚本从头跑到尾不报错、不退回「Keeping native …」；补丁改的几处对不对（缩到 0.875、房子一座一块、电线杆是第 31 种树、
--   地表高出多少）；造出来的零件位置和数据对得上。引擎接口本身在真机上的表现这里查不了。
--     lune run tools/vermilion/sim_detail.luau <目录> [镜头 x] [镜头 z] [等几秒] [live=1] [liveon=1] [empty=1]
--   live=1：当成上线的游戏（RunService:IsStudio() 是假）——没设 VpDetailLive 的话脚本一开头就该退出、什么都不造、零件拼的一个不藏；
--   liveon=1：再给 Workspace 设上 VpDetailLive = true，该照常跑；empty=1：造出来的网格零件是空的（MeshSize 是 0，
--   模拟「接口没报错可是没东西」）——该退回零件拼的那一版、零件一个不藏
--   <目录>：codex_place.py prepare + simdata 出的那个（里面有 sim.bin，还有 out_lz4.rbxl：tools/build.luau map=vermilion codex=<目录> <目录>/out_lz4.rbxl）
local roblox = require("@lune/roblox")
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local task = require("@lune/task")
local process = require("@lune/process")
local CFrame, Vector3, Vector2, Color3 = roblox.CFrame, roblox.Vector3, roblox.Vector2, roblox.Color3

local dir = process.args[1]
local OPT = {}
do   -- 带等号的是开关，别的照位置（目录、镜头 x、镜头 z、等几秒）
	local pos = {}
	for _, a in ipairs(process.args) do
		local k, v = string.match(a, "^(%a+)=(.*)$")
		if k then OPT[k] = v else pos[#pos + 1] = a end
	end
	process = { args = pos, exit = process.exit }
	dir = pos[1]
end
local LIVE, LIVE_ON, EMPTY = OPT.live == "1", OPT.liveon == "1", OPT.empty == "1"
assert(dir and fs.isFile(dir .. "/out_lz4.rbxl") and fs.isFile(dir .. "/sim.bin"), "用法：lune run tools/vermilion/sim_detail.luau <目录>（里面要有 out_lz4.rbxl、sim.bin）")
local K = 0.875

---------------------------------------------------------------- 实例的替身
local BASEPART = { Part = true, WedgePart = true, MeshPart = true, SpawnLocation = true }
local Inst = {}
local function fire(o, name, ...)
	local ev = rawget(o, "_ev")[name]
	if ev then
		for _, f in ipairs(ev.list) do f(...) end
	end
end
local function setParent(o, np)
	local old = rawget(o, "_parent")
	if old == np then return end
	if old then
		local ks = rawget(old, "_kids")
		for i, c in ipairs(ks) do
			if c == o then table.remove(ks, i) break end
		end
		fire(old, "ChildRemoved", o)
	end
	rawset(o, "_parent", np)
	if np then
		table.insert(rawget(np, "_kids"), o)
		fire(np, "ChildAdded", o)
		-- DescendantAdded：往上每一级有人听的，这一个和它下面的都报
		local anc = np
		while anc do
			if rawget(anc, "_ev").DescendantAdded then
				fire(anc, "DescendantAdded", o)
				for _, d in ipairs(o:GetDescendants()) do fire(anc, "DescendantAdded", d) end
			end
			anc = rawget(anc, "_parent")
		end
	end
end
local function new(cls, name)
	return setmetatable({ _kids = {}, _p = { Name = name or cls, ClassName = cls, LocalTransparencyModifier = 0, Transparency = 0 }, _ev = {}, _attr = {} }, Inst)
end
Inst.__index = function(o, k)
	local m = Inst[k]
	if m ~= nil then return m end
	local p = rawget(o, "_p")
	local v = p[k]
	if v ~= nil then return v end
	if k == "Parent" then return rawget(o, "_parent") end
	if k == "Position" then return p.CFrame and p.CFrame.Position or nil end
	if k == "ChildAdded" or k == "ChildRemoved" or k == "DescendantAdded" then
		local evs = rawget(o, "_ev")
		if not evs[k] then
			local e = { list = {} }
			function e.Connect(self, f)
				table.insert(e.list, f)
				return { Disconnect = function() end }
			end
			evs[k] = e
		end
		return evs[k]
	end
	for _, c in ipairs(rawget(o, "_kids")) do
		if rawget(c, "_p").Name == k then return c end
	end
	return nil
end
Inst.__newindex = function(o, k, v)
	if k == "Parent" then setParent(o, v) else rawget(o, "_p")[k] = v end
end
function Inst.GetChildren(o)
	return table.clone(rawget(o, "_kids"))
end
function Inst.GetDescendants(o)
	local out = {}
	local function walk(x)
		for _, c in ipairs(rawget(x, "_kids")) do
			out[#out + 1] = c
			walk(c)
		end
	end
	walk(o)
	return out
end
function Inst.FindFirstChild(o, name)
	for _, c in ipairs(rawget(o, "_kids")) do
		if rawget(c, "_p").Name == name then return c end
	end
	return nil
end
Inst.WaitForChild = Inst.FindFirstChild
function Inst.IsA(o, cls)
	local c = rawget(o, "_p").ClassName
	return c == cls or cls == "Instance" or (cls == "BasePart" and BASEPART[c] == true)
end
function Inst.Destroy(o)
	setParent(o, nil)
	rawset(o, "_dead", true)
	for _, c in ipairs(table.clone(rawget(o, "_kids"))) do c:Destroy() end
end
function Inst.Clone(o)
	local c = new(rawget(o, "_p").ClassName)
	for k, v in pairs(rawget(o, "_p")) do rawget(c, "_p")[k] = v end
	rawset(c, "_mesh", rawget(o, "_mesh"))
	for _, k in ipairs(rawget(o, "_kids")) do setParent(k:Clone(), c) end
	return c
end
function Inst.GetAttribute(o, name) return rawget(o, "_attr")[name] end
function Inst.SetAttribute(o, name, v) rawget(o, "_attr")[name] = v end

---------------------------------------------------------------- 要读的文件先都读进来
-- 这个 Lune（0.8.9）读文件是让出协程的；地点文件（四十五万个实例）读进内存以后再去读文件，隔三差五会卡死不动
--   （12-19 碰到的：CPU 占满、一直不往下走）；连着读上千个小文件也会（七八次里有一次）。所以：解压好的内容装在一个文件里
--   （sim.bin，codex_place.py simdata 出的），它和电线杆表、清单、地点文件的字节都在最前面读完，之后整个过程不再碰文件
local simData = {}
do
	local blob = fs.readFile(dir .. "/sim.bin")
	assert(string.sub(blob, 1, 4) == "VPSD", "sim.bin 的开头不对（先跑 codex_place.py simdata）")
	local n = string.unpack("<I4", blob, 5)
	local pos = 9
	for _ = 1, n do
		local kl = string.unpack("<I2", blob, pos)
		local key = string.sub(blob, pos + 2, pos + 1 + kl)
		local bl = string.unpack("<I4", blob, pos + 2 + kl)
		simData[key] = string.sub(blob, pos + 6 + kl, pos + 5 + kl + bl)
		pos += 6 + kl + bl
	end
	assert(pos == #blob + 1, "sim.bin 的长度不对")
	print(string.format("解压好的内容读进来了：%d 份、%.0f MB", n, #blob / 1e6))
end
local polesText = fs.isFile(dir .. "/patch/poles.tsv") and fs.readFile(dir .. "/patch/poles.tsv") or nil
local manText = fs.isFile(dir .. "/patch/manifest.json") and fs.readFile(dir .. "/patch/manifest.json") or nil
local placeBytes = fs.readFile(dir .. "/out_lz4.rbxl")

---------------------------------------------------------------- 真的地点文件 → 替身
local t0 = os.clock()
local place = roblox.deserializePlace(placeBytes)
placeBytes = nil
local rws, rrs = place:GetService("Workspace"), place:GetService("ReplicatedStorage")
local rvp = assert(rws:FindFirstChild("VermilionPass"), "地点文件里没有 Workspace.VermilionPass")
local detail = assert(place:GetService("StarterPlayer"):FindFirstChild("StarterPlayerScripts"):FindFirstChild("VermilionDetail"), "没有 VermilionDetail")
local nConv = 0
local function conv(real, parent)
	local cls = real.ClassName
	local o = new(cls, real.Name)
	local p = rawget(o, "_p")
	if cls == "Part" or cls == "WedgePart" then
		p.CFrame, p.Size, p.Transparency = real.CFrame, real.Size, real.Transparency
	elseif cls == "StringValue" then
		p.Value = real.Value
	end
	nConv += 1
	rawset(o, "_parent", parent)
	if parent then table.insert(rawget(parent, "_kids"), o) end
	for _, c in ipairs(real:GetChildren()) do conv(c, o) end
	return o
end
-- 镜头：默认摆在第一根电线杆旁边（poles.tsv 是 codex 的尺子，× 0.875 是游戏的）
local poles = {}
if polesText then
	for line in string.gmatch(polesText, "[^\n]+") do
		local x, y, z, yaw, cell = string.match(line, "^(%S+)\t(%S+)\t(%S+)\t(%S+)\t(%S+)$")
		poles[#poles + 1] = { x = tonumber(x) * K, y = tonumber(y) * K, z = tonumber(z) * K, yaw = tonumber(yaw), cell = cell }
	end
end
local camX = tonumber(process.args[2]) or (poles[1] and poles[1].x + 30) or -1900
local camZ = tonumber(process.args[3]) or (poles[1] and poles[1].z + 30) or -1900
local camY = (poles[1] and poles[1].y or 100) + 30
local ws = new("Workspace", "Workspace")
local vp = new("Model", "VermilionPass")
local nCells, nCellsAll = 0, 0
for _, f in ipairs(rvp:GetChildren()) do
	if f.Name == "Forest" then
		local woods = new("Folder", "Forest")
		setParent(woods, vp)
		for _, cell in ipairs(f:GetChildren()) do
			nCellsAll += 1
			local ci, cj = string.match(cell.Name, "^(%-?%d+)_(%-?%d+)$")
			local cx, cz = (tonumber(ci) + 0.5) * 350, -(tonumber(cj) + 0.5) * 350
			if math.sqrt((cx - camX) ^ 2 + (cz - camZ) ^ 2) < 1200 then
				conv(cell, woods)
				nCells += 1
			end
		end
	else
		conv(f, vp)
	end
end
setParent(vp, ws)
local rs = new("ReplicatedStorage", "ReplicatedStorage")
conv(assert(rrs:FindFirstChild("VP_Source")), rs)
rawget(ws, "_p").CurrentCamera = { CFrame = CFrame.new(camX, camY, camZ) }
print(string.format("搭好了：实例 %d 个（林子 %d / %d 格），镜头在 (%.0f, %.0f, %.0f)，%.1f 秒", nConv, nCells, nCellsAll, camX, camY, camZ, os.clock() - t0))

---------------------------------------------------------------- 引擎接口的替身
local stats = { meshes = 0, verts = 0, tris = 0, images = 0, pixels = 0, parts = 0, b64 = 0, zstd = 0 }
local SUCCESS = "Enum.CreateContentResult.Success"
local Enum = setmetatable({}, { __index = function(t, a)
	local e = setmetatable({}, { __index = function(t2, b)
		local v = "Enum." .. a .. "." .. b
		rawset(t2, b, v)
		return v
	end })
	rawset(t, a, e)
	return e
end })
local Assets = {}
function Assets.CreateEditableMesh(self)
	local m = { nv = 0, nn = 0, nu = 0, nc = 0, nf = 0, x0 = math.huge, y0 = math.huge, z0 = math.huge, x1 = -math.huge, y1 = -math.huge, z1 = -math.huge }
	function m.AddVertex(_, p)
		assert(typeof(p) == "Vector3", "AddVertex 要 Vector3")
		m.nv += 1
		local x, y, z = p.X, p.Y, p.Z
		if x < m.x0 then m.x0 = x end
		if x > m.x1 then m.x1 = x end
		if y < m.y0 then m.y0 = y end
		if y > m.y1 then m.y1 = y end
		if z < m.z0 then m.z0 = z end
		if z > m.z1 then m.z1 = z end
		return m.nv
	end
	function m.AddNormal(_, n)
		assert(n == nil or typeof(n) == "Vector3", "AddNormal 要 Vector3")
		m.nn += 1
		return m.nn
	end
	function m.AddUV(_, uv)
		assert(typeof(uv) == "Vector2", "AddUV 要 Vector2")
		m.nu += 1
		return m.nu
	end
	function m.AddColor(_, c, a)
		assert(typeof(c) == "Color3" and type(a) == "number", "AddColor(Color3, 透明度)")
		m.nc += 1
		return m.nc
	end
	function m.AddTriangle(_, a, b, c)
		assert(type(a) == "number" and type(b) == "number" and type(c) == "number" and a >= 1 and a <= m.nv and b >= 1 and b <= m.nv and c >= 1 and c <= m.nv, "AddTriangle 顶点号不对")
		m.nf += 1
		return m.nf
	end
	local function faceSet(max, what)
		return function(_, f, ids)
			assert(type(f) == "number" and f >= 1 and f <= m.nf and #ids == 3, what .. " 面号不对")
			for i = 1, 3 do assert(type(ids[i]) == "number" and ids[i] >= 1 and ids[i] <= m[max], what .. " 编号越界") end
		end
	end
	m.SetFaceNormals = faceSet("nn", "SetFaceNormals")
	m.SetFaceUVs = faceSet("nu", "SetFaceUVs")
	m.SetFaceColors = faceSet("nc", "SetFaceColors")
	function m.RemoveUnused() end
	function m.Destroy() m.dead = true end
	return m
end
function Assets.CreateEditableImage(self, opts)
	local img = { size = opts.Size }
	function img.WritePixelsBuffer(_, pos, size, buf)
		assert(buffer.len(buf) == 4 * size.X * size.Y, "WritePixelsBuffer：缓冲区大小不对")
		stats.pixels += size.X * size.Y
	end
	function img.Destroy() end
	stats.images += 1
	return img
end
function Assets.CreateDataModelContentAsync(self, content)
	assert(type(content) == "table" and content.obj, "CreateDataModelContentAsync 要 Content")
	return SUCCESS, { src = content.obj }
end
function Assets.CreateSurfaceAppearanceAsync(self, opts)
	assert(opts.ColorMap, "CreateSurfaceAppearanceAsync 要 ColorMap")
	return new("SurfaceAppearance")
end
function Assets.CreateMeshPartAsync(self, mesh, opts)
	local m = mesh.src
	assert(m and m.nf and m.nf > 0 and not m.dead, "CreateMeshPartAsync：网格是空的 / 已经销毁")
	local part = new("MeshPart")
	local p = rawget(part, "_p")
	p.CFrame = CFrame.new()
	p.Size = Vector3.new(m.x1 - m.x0, m.y1 - m.y0, m.z1 - m.z0)
	p.MeshSize = EMPTY and Vector3.new(0, 0, 0) or p.Size
	rawset(part, "_mesh", { nv = m.nv, nf = m.nf, size = p.Size, mid = Vector3.new((m.x0 + m.x1) / 2, (m.y0 + m.y1) / 2, (m.z0 + m.z1) / 2) })
	stats.meshes += 1
	stats.verts += m.nv
	stats.tris += m.nf
	return part
end
-- Base64 是真解的；Zstd 这个 Lune 解不了：照压缩内容的长度 + 头尾各 16 字节找 simdata 解好的那一份（开头就读进来了，见上）
local B64 = {}
do
	local abc = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
	for i = 1, 64 do B64[string.byte(abc, i)] = i - 1 end
end
local Encoding = {}
function Encoding.Base64Decode(self, buf)
	local s = buffer.tostring(buf)
	local n = #s
	assert(n % 4 == 0, "Base64 长度不是 4 的倍数")
	local pad = 0
	if n > 0 and string.byte(s, n) == 61 then pad += 1 end
	if n > 1 and string.byte(s, n - 1) == 61 then pad += 1 end
	local out = buffer.create(n // 4 * 3 - pad)
	local o, olen = 0, n // 4 * 3 - pad
	for i = 1, n, 4 do
		local a, b, c, d = string.byte(s, i, i + 3)
		local v = B64[a] * 262144 + B64[b] * 4096 + (B64[c] or 0) * 64 + (B64[d] or 0)
		if o < olen then buffer.writeu8(out, o, v // 65536) end
		if o + 1 < olen then buffer.writeu8(out, o + 1, (v // 256) % 256) end
		if o + 2 < olen then buffer.writeu8(out, o + 2, v % 256) end
		o += 3
	end
	stats.b64 += 1
	return out
end
function Encoding.DecompressBuffer(self, raw, algo)
	assert(algo == "Enum.CompressionAlgorithm.Zstd", "只会 Zstd")
	local n = buffer.len(raw)
	local function hex(off)
		local t = {}
		for i = 0, 15 do t[#t + 1] = string.format("%02x", buffer.readu8(raw, off + i)) end
		return table.concat(t)
	end
	local body = simData[string.format("%d_%s%s", n, hex(0), hex(n - 16))]
	assert(body, "sim.bin 里没有这一份解压好的内容（先跑 codex_place.py simdata）")
	stats.zstd += 1
	return buffer.fromstring(body)
end
local game = {}
function game.GetService(self, name)
	if name == "AssetService" then return Assets end
	if name == "EncodingService" then return Encoding end
	if name == "ReplicatedStorage" then return rs end
	if name == "RunService" then return { IsStudio = function() return not LIVE end } end
	error("没搭这个服务的替身：" .. name)
end
function game.IsLoaded() return true end
local printed = {}
local env = setmetatable({
	game = game, workspace = ws, Enum = Enum, CFrame = CFrame, Vector3 = Vector3, Vector2 = Vector2, Color3 = Color3,
	Instance = { new = function(cls) return new(cls) end },
	Content = { fromObject = function(o) return { obj = o } end },
	task = task,
	os = { clock = function() return 0 end },   -- 脚本里「干了 5 毫秒让一帧」的那个钟：一直不走，一口气跑完
	print = function(...)
		local t = {}
		for i = 1, select("#", ...) do t[#t + 1] = tostring(select(i, ...)) end
		printed[#printed + 1] = table.concat(t, " ")
		print("   [脚本] " .. table.concat(t, " "))
	end,
}, { __index = getfenv() })

---------------------------------------------------------------- 跑
local fails = 0
local function check(ok, msg)
	if not ok then fails += 1 end
	print((ok and "  通过 " or "  不对 ") .. msg)
end
if LIVE_ON then ws:SetAttribute("VpDetailLive", true) end
local source = detail.Source
local fn = luau.load(source, { debugName = "VermilionDetail", environment = env })
local t1 = os.clock()
local mainErr = nil
local mainDone = false
task.spawn(function()
	local ok, err = pcall(fn)
	if not ok then mainErr = tostring(err) end
	mainDone = true
end)
-- 等房子那一段跑完（Settlements 出现）、林子 / 地表 / 雪山转几轮
local art
for i = 1, 600 do
	art = ws:FindFirstChild("VermilionPass_ClientArt")
	if mainErr or (art and art:FindFirstChild("Settlements") and art:FindFirstChild("Landscape") and art:FindFirstChild("Alps")) then break end
	if mainDone and not art and i > 10 then break end   -- 脚本一开头就退出了（上线没设 VpDetailLive）
	if EMPTY and i > 250 then break end                 -- 造不成的：不会有 Settlements，等够了就查
	task.wait(0.1)
end
local waitMore = tonumber(process.args[4]) or 25
local tEnd = os.clock() + waitMore
local lastN = -1
while os.clock() < tEnd do
	task.wait(0.5)
	local n = 0
	for _, f in ipairs(art and art:GetChildren() or {}) do n += #f:GetDescendants() end
	if n == lastN and os.clock() > t1 + 6 then break end
	lastN = n
end
print(string.format("跑了 %.1f 秒：造网格 %d 块（顶点 %d、三角形 %d）、贴图 %d 张、Base64 解 %d 次、Zstd 取 %d 份", os.clock() - t1, stats.meshes, stats.verts, stats.tris, stats.images, stats.b64, stats.zstd))

print("① 脚本从头跑到尾")
check(mainErr == nil, "主线没有报错" .. (mainErr and ("：" .. mainErr) or ""))
-- 零件拼的那一版还露着几个、藏了几个（LocalTransparencyModifier = 1 算藏）
local function nativeShown()
	local hid, vis = 0, 0
	for _, d in ipairs(vp:GetDescendants()) do
		if d:IsA("BasePart") and d.Transparency < 1 then
			if d.LocalTransparencyModifier == 1 then hid += 1 else vis += 1 end
		end
	end
	return hid, vis
end
if (LIVE and not LIVE_ON) or EMPTY then
	local hid, vis = nativeShown()
	local nArt = 0
	for _, f in ipairs(art and art:GetChildren() or {}) do nArt += #f:GetDescendants() end
	if LIVE and not LIVE_ON then
		print("① 上线的游戏、没设 VpDetailLive")
		check(art == nil, "脚本一开头就退出了：没有造 VermilionPass_ClientArt")
		local said = false
		for _, line in ipairs(printed) do if string.find(line, "VpDetailLive", 1, true) then said = true end end
		check(said, "输出里说了为什么（要设 VpDetailLive）")
		check(stats.meshes == 0, "一个网格都没造（" .. stats.meshes .. "）")
	else
		print("① 造出来的网格是空的")
		local nat = 0
		for _, line in ipairs(printed) do
			if string.find(line, "Keeping native", 1, true) or string.find(line, "Native ", 1, true) then nat += 1 end
		end
		-- 桥、房子、林子各打印一条；地表连着两块造不成就自己收了、雪山那几片造不成就留着零件拼的，这两段不打印
		check(nat >= 3, "桥、房子、林子都退回了零件拼的那一版（脚本打印了 " .. nat .. " 条 Keeping native / Native … active）")
		check(nArt == 0, "没有留下空的高精度零件（" .. nArt .. " 个）")
	end
	check(hid == 0 and vis > 60000, string.format("零件拼的那一版一个没藏（露着 %d 个、藏了 %d 个）", vis, hid))
	print(fails == 0 and "全部通过" or ("不对 " .. fails .. " 条"))
	process.exit(fails == 0 and 0 or 1)
end
local bad = {}
for _, line in ipairs(printed) do
	if string.find(line, "Keeping native", 1, true) or string.find(line, "Native ", 1, true) then bad[#bad + 1] = line end
end
check(#bad == 0, "没有退回零件拼的那一版（脚本没打印 Keeping native / Native … active）" .. (#bad > 0 and ("：" .. table.concat(bad, "；")) or ""))
check(art ~= nil, "造出了 workspace.VermilionPass_ClientArt")
if not art then process.exit(1) end
local man = nil
if manText then man = require("@lune/serde").decode("json", manText) end

print("② 桥、房子")
do
	local br, st = art:FindFirstChild("Bridges"), art:FindFirstChild("Settlements")
	check(br ~= nil and #br:GetChildren() == 3, "Bridges：三座桥三块（" .. tostring(br and #br:GetChildren()) .. "）")
	local nB, nX, badName = 0, 0, 0
	for _, p in ipairs(st and st:GetChildren() or {}) do
		if string.match(p.Name, "^VPB%d%d%d%d$") then nB += 1 elseif string.match(p.Name, "^VPX%d%d%d%d$") then nX += 1 else badName += 1 end
	end
	local wantB = 0
	if man then for _ in pairs(man.buildings) do wantB += 1 end end
	check(st ~= nil and badName == 0 and (not man or (nB == wantB and nX == 166 - #man.remove)), string.format("Settlements：房子一座一块 %d 块（该 %d）、剩下的片 %d 块（该 %d）", nB, wantB, nX, man and (166 - #man.remove) or -1))
	-- 桥：钢桥在正中（z = 0），缩到了 0.875
	local mid = nil
	for _, p in ipairs(br and br:GetChildren() or {}) do
		if math.abs(p.Position.Z) < 50 then mid = p end
	end
	check(mid ~= nil and math.abs(mid.Size.X - 566.41 * K) < 0.5 and math.abs(mid.Position.Y - 30.37 * K) < 0.5, string.format("钢桥那一块缩到了 0.875（长 %.1f 格、中心高 %.1f）", mid and mid.Size.X or -1, mid and mid.Position.Y or -1))
	-- 教堂（church 001）：VermilionMeta 里中心 (−394.8, …, −98)
	if man then
		local key = nil
		for k, v in pairs(man.buildings) do if v == "church 001" then key = k end end
		local p = key and st:FindFirstChild(key)
		check(p ~= nil and math.abs(p.Position.X + 394.8) < 1 and math.abs(p.Position.Z + 98) < 1 and math.abs(p.Size.Y - 68.1) < 1, string.format("教堂那一块（%s）在 (%.1f, %.1f, %.1f)、高 %.1f 格", tostring(key), p and p.Position.X or 0, p and p.Position.Y or 0, p and p.Position.Z or 0, p and p.Size.Y or 0))
	end
	-- 零件拼的那几类都藏起来了（LocalTransparencyModifier = 1）
	local hid, vis = 0, 0
	for _, fname in ipairs({ "Bridges", "Village", "Farm", "Works", "Cover", "Roadside", "Spawns", "Objectives", "Trim" }) do
		local f = vp:FindFirstChild(fname)
		for _, d in ipairs(f and f:GetDescendants() or {}) do
			if d:IsA("BasePart") and d.Transparency < 1 then
				if d.LocalTransparencyModifier == 1 then hid += 1 else vis += 1 end
			end
		end
	end
	check(hid > 60000 and vis == 0, string.format("零件拼的房子、桥、细件都藏起来了（%d 个，还露着的 %d 个）", hid, vis))
end

print("③ 林子：镜头附近的格换成高精度的")
do
	local layer = art:FindFirstChild("Woodland")
	local woods = vp:FindFirstChild("Forest")
	local groups = layer and layer:GetChildren() or {}
	local okCount, nClone, nPole, hidN, visN = true, 0, 0, 0, 0
	local worstPos, worstYaw, worstSize = 0, 0, 0
	local byCell = {}
	for _, q in ipairs(poles) do
		byCell[q.cell] = byCell[q.cell] or {}
		table.insert(byCell[q.cell], q)
	end
	for _, g in ipairs(groups) do
		local cell = woods:FindFirstChild(g.Name)
		local raw = buffer.tostring(Encoding:Base64Decode(buffer.fromstring(cell.Field.Value)))
		if #g:GetChildren() ~= #raw // 37 then okCount = false end
		nClone += #g:GetChildren()
		for _, p in ipairs(cell:GetChildren()) do
			if p:IsA("BasePart") then
				if p.LocalTransparencyModifier == 1 then hidN += 1 else visN += 1 end
			end
		end
		-- 每一条记录对它造出来的那个零件：位置（零件中心 = 根 + 原型中心 × 大小，先转再缩）
		local kids = g:GetChildren()
		for i = 1, #raw // 37 do
			local index, x, y, z, sx, sy, sz, rx, ry, rz = string.unpack("<I1fffffffff", raw, (i - 1) * 37 + 1)
			local p = kids[i]
			local base = Vector3.new(x * 3.2, z * 3.2, -y * 3.2) * K
			if index == 31 then
				nPole += 1
				local c = base + Vector3.new(0, 5.35 * 3.2 * K, 0)
				worstPos = math.max(worstPos, (p.Position - c).Magnitude)
				local want = Vector3.new(math.cos(rz), 0, -math.sin(rz))
				worstYaw = math.max(worstYaw, 1 - math.abs(p.CFrame.RightVector:Dot(want)))
				worstSize = math.max(worstSize, math.abs(p.Size.X - 4.2312 * 2.8), math.abs(p.Size.Y - 10.7 * 2.8), math.abs(p.Size.Z - 0.3254 * 2.8))
				-- 也对 poles.tsv
				local hit = false
				for _, q in ipairs(byCell[g.Name] or {}) do
					if math.abs(q.x - base.X) < 0.01 and math.abs(q.z - base.Z) < 0.01 then hit = true end
				end
				if not hit then worstPos = 99 end
			elseif math.abs(rx) < 1e-6 and math.abs(ry) < 1e-6 then
				-- 没有歪的树 / 石头：零件中心在根的正上方附近（原型中心的水平偏移 × 大小，转过以后模长不变）
				local d = p.Position - base
				if math.sqrt(d.X * d.X + d.Z * d.Z) > 0.2 * math.max(sx, sy) * 2.8 + 0.5 then okCount = false end
			end
		end
	end
	check(#groups > 0 and okCount, string.format("%d 格换上了高精度的：每格的零件数 = Field 里的记录数（共 %d 个），都在自己的根附近", #groups, nClone))
	check(hidN > 0 and visN == 0, string.format("这些格里零件拼的那一份都藏起来了（%d 个）", hidN))
	-- 换上了高精度的这些格里该有几根电线杆（照 poles.tsv）
	local wantPole, q = 0, nil
	for _, g in ipairs(groups) do
		for _, pq in ipairs(byCell[g.Name] or {}) do
			wantPole += 1
			q = q or pq
		end
	end
	if man then
		check(nPole == wantPole and worstPos < 0.05 and worstYaw < 1e-4 and worstSize < 0.05, string.format("电线杆 %d 根（这几格里该有 %d 根）：位置对（差 %.3f 格）、横担朝向对、大小 4.23 × 10.7 × 0.33 米缩到了游戏的格", nPole, wantPole, worstPos))
	end
	if man and q then
		-- 电线杆的零件在林子的格里、跟着藏了
		local cell = woods:FindFirstChild(q.cell)
		local n5, h5 = 0, 0
		for _, p in ipairs(cell and cell:GetChildren() or {}) do
			if (p.Name == "timber" or p.Name == "oak" or p.Name == "glass") and math.abs(p.Position.X - q.x) < 6 and math.abs(p.Position.Z - q.z) < 6 then
				n5 += 1
				if p.LocalTransparencyModifier == 1 then h5 += 1 end
			end
		end
		check(n5 == 5 and h5 == 5, string.format("其中一根电线杆的 5 个零件在它那一格的林子模型里、换上高精度的以后藏了（%d / %d）", h5, n5))
	end
	-- 离镜头远的格不换
	local far = 0
	for _, g in ipairs(groups) do
		local ci, cj = string.match(g.Name, "^(%-?%d+)_(%-?%d+)$")
		local cx, cz = (tonumber(ci) + 0.5) * 350, -(tonumber(cj) + 0.5) * 350
		if math.sqrt((cx - camX) ^ 2 + (cz - camZ) ^ 2) > 945 * K + 1 then far += 1 end
	end
	check(far == 0, "只换镜头 790 × 0.875 = 691 格以内的格（量远近时镜头换回了 codex 的尺子）")
end

print("④ 地表")
do
	local land = art:FindFirstChild("Landscape")
	local parts = land and land:GetChildren() or {}
	local worst, far = 0, 0
	local idx = rs.VP_Source.TerrainArt.Index.Value
	local rows = {}
	for key, image, x, z, hx, hz in string.gmatch(idx, "(VPH%d+),(%d+),([%d%.%-]+),([%d%.%-]+),([%d%.]+),([%d%.]+)") do rows[key] = { x = tonumber(x), z = tonumber(z), hx = tonumber(hx), hz = tonumber(hz) } end
	for _, p in ipairs(parts) do
		local r = rows[p.Name]
		local m = rawget(p, "_mesh")
		-- 网格的顶点是相对中心的：零件中心的高 = （这一块的中心高 + 抬高）× 0.875
		local b = Encoding:DecompressBuffer(Encoding:Base64Decode(buffer.fromstring(rs.VP_Source.TerrainArt[p.Name].Value)), "Enum.CompressionAlgorithm.Zstd")
		local cy = buffer.readf32(b, 4)
		worst = math.max(worst, math.abs(p.Position.Y - (cy * K + 0.14)), math.abs(p.Position.X - r.x * K), math.abs(p.Position.Z - r.z * K), math.abs(p.Size.X - r.hx * 2 * K))
		local dx = math.max(0, math.abs(camX - r.x * K) - r.hx * K)
		local dz = math.max(0, math.abs(camZ - r.z * K) - r.hz * K)
		if math.sqrt(dx * dx + dz * dz) > 2190 * K then far += 1 end
	end
	check(#parts > 0 and worst < 0.01 and far == 0, string.format("镜头附近铺了 %d 块：位置、大小缩到了 0.875，比地形高 0.14 格（最多差 %.4f）", #parts, worst))
end

print("⑤ 雪山")
do
	local alps = art:FindFirstChild("Alps")
	local groups = alps and alps:GetChildren() or {}
	local nPart, hid = 0, 0
	local lo, hi = math.huge, -math.huge
	for _, g in ipairs(groups) do
		for _, p in ipairs(g:GetChildren()) do
			nPart += 1
			lo = math.min(lo, math.max(math.abs(p.Position.X) - p.Size.X / 2, math.abs(p.Position.Z) - p.Size.Z / 2))
			hi = math.max(hi, math.abs(p.Position.X) + p.Size.X / 2, math.abs(p.Position.Z) + p.Size.Z / 2)
		end
		local native = vp:FindFirstChild("Alpine skyline"):FindFirstChild(g.Name)
		for _, p in ipairs(native and native:GetChildren() or {}) do
			if p:IsA("BasePart") and p.LocalTransparencyModifier == 1 then hid += 1 end
		end
	end
	check(#groups > 0 and nPart > 0 and hid > 0, string.format("%d 片雪山换成了细的（%d 块零件），那几片零件拼的藏了 %d 个", #groups, nPart, hid))
	check(lo > 5600 - 1 and hi < 31780 + 1, string.format("细的雪山缩到了游戏的范围（最里 %.0f、最外 %.0f；谷边 5600、最外 31780）", lo, hi))
end

print(fails == 0 and "全部通过" or ("不对 " .. fails .. " 条"))
process.exit(fails == 0 and 0 or 1)
