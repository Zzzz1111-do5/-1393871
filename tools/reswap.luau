-- 把已经出好的地点文件里的游戏脚本换成现在 src/ 里的：地图、模型、地形、属性一个不动。
--   《赤桥雪谷》《雾冠河谷》的地点文件要从 codex 的工程并地图（tools/build.luau map=… codex=<目录>，要先取回源文件、赤桥还要 Blender
--   取一份缓存）；只改了脚本的时候用这个就行（12-27，第一百零五包）：
--     python3 -I tools/vermilion/codex_place.py <pylib> unpack <地点文件.rbxl> <中间.rbxl>    zstd 的块改成 LZ4（Lune 认得）
--     lune run tools/reswap.luau <中间.rbxl> <换好.rbxl> [构建标记]     不给标记就用现在的时间和提交号
--     python3 -I tools/vermilion/codex_place.py <pylib> pack <换好.rbxl> <地点文件.rbxl>
--   src/ 里没有、文件里有的脚本（codex 的 VermilionDetail 这种）留着，名字打出来看一眼。
local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")

local inPath, outPath = process.args[1], process.args[2]
assert(inPath and outPath, "lune run tools/reswap.luau <进> <出>")
local t0 = os.clock()
local stamp = process.args[3] or os.date("%m-%d %H:%M")
if not process.args[3] then
	local ok, r = pcall(process.exec or process.spawn, "git", { "rev-parse", "--short", "HEAD" })
	if ok and r and r.ok then stamp = stamp .. " " .. (string.gsub(r.stdout, "%s+", "")) end
end

local game = roblox.deserializePlace(fs.readFile(inPath))
print(string.format("读进来了（%.1f 秒）", os.clock() - t0))

local CLS = { { "%.server%.lua$", "Script" }, { "%.client%.lua$", "LocalScript" }, { "%.lua$", "ModuleScript" } }
local function kindOf(file)
	for _, c in CLS do
		if string.match(file, c[1]) then return c[2], (string.gsub(file, c[1], "")) end
	end
	return nil
end
local function readSrc(path)
	local s = fs.readFile(path)
	if string.match(path, "ReplicatedStorage/Config%.lua$") then
		local s2, n = string.gsub(s, 'Config%.Build = "dev"', 'Config.Build = "' .. stamp .. '"', 1)
		assert(n == 1, "Config.lua 里没有构建标记")
		s = s2
	end
	return s
end

local seen = {}   -- [实例] = true：src/ 里有的
local nSame, nChanged, added = 0, 0, {}
local function put(parent, cls, name, src)
	local inst = nil
	for _, c in parent:GetChildren() do
		if c.Name == name and c.ClassName == cls then inst = c break end
	end
	if not inst then
		inst = roblox.Instance.new(cls)
		inst.Name = name
		inst.Source = src
		inst.Parent = parent
		table.insert(added, inst:GetFullName())
	elseif inst.Source ~= src then
		inst.Source = src
		nChanged += 1
	else
		nSame += 1
	end
	seen[inst] = true
	return inst
end
local function walk(dir, parent)
	local list = fs.readDir(dir)
	table.sort(list)
	for _, name in list do
		local path = dir .. "/" .. name
		if fs.isDir(path) then
			local inst = nil
			for _, init in { "init.server.lua", "init.client.lua", "init.lua" } do
				if fs.isFile(path .. "/" .. init) then
					inst = put(parent, (kindOf(init)), name, readSrc(path .. "/" .. init))
					break
				end
			end
			if not inst then
				inst = parent:FindFirstChild(name)
				assert(inst, "文件里没有 " .. path .. " 这一层")
			end
			walk(path, inst)
		elseif not string.match(name, "^init%.") then
			local cls, base = kindOf(name)
			if cls then put(parent, cls, base, readSrc(path)) end
		end
	end
end
local svcs = fs.readDir("src")
table.sort(svcs)
for _, svc in svcs do walk("src/" .. svc, game:GetService(svc)) end

-- src/ 里没有的脚本：codex 的留着；游戏自己删掉的模块列出来（不自动删）
local left = {}
for _, svc in svcs do
	for _, d in game:GetService(svc):GetDescendants() do
		if (d.ClassName == "ModuleScript" or d.ClassName == "LocalScript" or d.ClassName == "Script") and not seen[d] then
			table.insert(left, d:GetFullName())
		end
	end
end
local bin = roblox.serializePlace(game)
fs.writeFile(outPath, bin)
print(string.format("脚本：换了 %d 个，一样的 %d 个，新加 %d 个（%s）", nChanged, nSame, #added, table.concat(added, "、")))
print("src/ 里没有、留着的：" .. (#left > 0 and table.concat(left, "、") or "没有"))
print(string.format("写好了 %s（%.1f MB，构建标记 %s，%.1f 秒）", outPath, #bin / 1e6, stamp, os.clock() - t0))
