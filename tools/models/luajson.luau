--!nocheck
-- 把一个纯数据的 Lua 模块（ImportedAir.lua、AirDefs.lua……）转成 JSON 打到标准输出（tools/models/airtop.py 用）
--   meta2json.luau 碰到数字键和字符串键混着的表会报错；这里照 Lua 的样子转：1..n 连着的当数组，别的键一律转成字符串；
--   函数跳过，Vector3 / CFrame 转成数组（AirDefs 里有）
-- 用法（仓库根目录）：lune run tools/models/luajson.luau src/ReplicatedStorage/ImportedAir.lua > 输出.json
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")
local process = require("@lune/process")

local path = process.args[1]
local env = setmetatable({ Vector3 = roblox.Vector3, CFrame = roblox.CFrame, Color3 = roblox.Color3 }, { __index = _G })
local t = luau.load(fs.readFile(path), { environment = env, debugName = path })()

local function conv(v, seen)
	local ty = typeof(v)
	if ty == "Vector3" then return { v.X, v.Y, v.Z } end
	if ty == "CFrame" then return { v.Position.X, v.Position.Y, v.Position.Z } end
	if ty == "Color3" then return { v.R, v.G, v.B } end
	if ty == "function" or ty == "userdata" or ty == "thread" then return nil end
	if ty ~= "table" then return v end
	if seen[v] then return nil end
	seen[v] = true
	local n, cnt = #v, 0
	for _ in pairs(v) do cnt += 1 end
	local out = {}
	if n > 0 and cnt == n then
		for i = 1, n do out[i] = conv(v[i], seen) end
	else
		for k, x in pairs(v) do
			local c = conv(x, seen)
			if c ~= nil then out[tostring(k)] = c end
		end
	end
	seen[v] = nil
	return out
end
print(serde.encode("json", conv(t, {}), false))
