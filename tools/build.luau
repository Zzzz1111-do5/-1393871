--!nocheck
-- 把 src/ 下的脚本拼成一个能直接用 Roblox Studio 打开的 RobloxTotalBattlefield.rbxlx（和 Rojo 的目录约定一样）：
--   src/<服务名>/... ；目录 = Folder；X.lua = ModuleScript；X.server.lua = Script；X.client.lua = LocalScript；
--   目录里有 init.server.lua / init.client.lua / init.lua 时，这个目录本身就是那个脚本，其余文件是它的子模块
-- 用法（仓库根目录）：lune run tools/build.luau [输出文件，默认 RobloxTotalBattlefield.rbxlx]
--   第八十三包：lune run tools/build.luau --rts [输出文件，默认 SandtableNations.rbxlx]——另一个游戏「沙盘建国」（建国 RTS 单独成一个游戏）：
--   同一套脚本，地点文件里 Workspace 带字符串属性 GameMode = "rts"（开服就进建国，Config.Mode 不用改）、关掉流式加载、地形不长草叶。
--   只换脚本的更新包 ScriptsUpdate.rbxmx 两个游戏共用（模式看 Workspace 的属性，不在脚本里）
--   第八十八包：lune run tools/build.luau --med [输出文件，默认 IronCrown.rbxlx]——第三个游戏「铁冠」（中世纪即时战斗）：
--   Workspace 属性 GameMode = "med"、关掉流式加载（战场地形是客户端按种子写的）、地形长草叶（草场）
--   第一百包：lune run tools/build.luau map=vermilion [输出文件，默认 TotalBattlefield_VermilionPass.rbxlx]——同一个游戏的另一张图
--   （也认 --map vermilion；Lune 0.8.9 起两杠开头的参数前面要加一个 --：lune run tools/build.luau -- --map vermilion，--rts / --med 同）
--   《赤桥雪谷》自己的地点文件：Workspace 带字符串属性 MapName = "vermilion"（开服就开这张图，Main/init.server.lua waitMap；Studio 插件
--   照它烘焙这张图的地形）、编辑器里的光照照这张图的白天、草叶短一点。脚本和主文件一模一样（更新包 ScriptsUpdate.rbxmx 共用，这一种不另写）
local roblox = require("@lune/roblox")
local fs = require("@lune/fs")
local process = require("@lune/process")

local Instance = roblox.Instance
local rtsBuild = false
local medBuild = false
local outArg = nil
local mapBuild = nil   -- --map <图的 id>：这张图自己的地点文件
-- 12-19 晚（用户「codex 直接做了一个 roblox 版本的，你直接沿用那个吧」）：lune run tools/build.luau map=vermilion codex=<目录>
--   <目录> 里是 tools/vermilion/codex_place.py fetch + prepare 出来的 codex_lz4.rbxl（codex 的 VermilionPass_Ready.rbxl）和 VermilionDetail.lua。
--   出的是二进制的 TotalBattlefield_VermilionPass.rbxl：游戏的脚本 + codex 的整张地图（零件拼的房子、桥、树、石头、远山 +
--   内嵌的高精度模型 + 他那段把高精度模型换上去的客户端脚本），打开就能玩，不用导入模型。见下面「codex 的地图」那一段
-- 12-21（用户「看最新提交 新版本然后完善」：codex 新做的《雾冠河谷》）：lune run tools/build.luau map=mistfall codex=<目录>
--   <目录> 里是 tools/mistfall/mist_place.py fetch + data 出来的 Mistfall_Rainforest.rbxlx（codex 的工程）、SmoothGrid.game.bin
--   （照游戏的高度基准重写的地形）、mistfall.json。出的是二进制的 TotalBattlefield_Mistfall.rbxl：游戏的脚本 + codex 的雨林
--   （三万多个零件、瀑布的水带和水雾、小植物的原型和摆放表）+ 烘好的地形，打开就能玩。见下面「雾冠河谷」那一段
local codexDir = nil
do
	local args, i = process.args, 1
	while i <= #args do
		local a = args[i]
		if a == "--rts" then rtsBuild = true
		elseif a == "--med" then medBuild = true
		elseif a == "--map" then
			mapBuild = args[i + 1]
			i += 1
		elseif string.match(a, "^map=(%w+)$") then
			mapBuild = string.match(a, "^map=(%w+)$")
		elseif string.match(a, "^codex=(.+)$") then
			codexDir = string.match(a, "^codex=(.+)$")
		elseif not outArg then outArg = a end
		i += 1
	end
end
local MAP_OUT = { vermilion = "TotalBattlefield_VermilionPass.rbxlx" }
if mapBuild then
	local modName = "Map" .. string.upper(string.sub(mapBuild, 1, 1)) .. string.sub(mapBuild, 2)
	if not fs.isFile("src/ReplicatedStorage/" .. modName .. ".lua") then
		error("没有这张图：" .. tostring(mapBuild) .. "（src/ReplicatedStorage/" .. modName .. ".lua 不存在）")
	end
end
if codexDir and mapBuild ~= "vermilion" and mapBuild ~= "mistfall" then error("codex=<目录> 只和 map=vermilion / map=mistfall 一起用") end
if codexDir then
	MAP_OUT.vermilion = "TotalBattlefield_VermilionPass.rbxl"
	MAP_OUT.mistfall = "TotalBattlefield_Mistfall.rbxl"
end
local out = outArg or (mapBuild and (MAP_OUT[mapBuild] or ("TotalBattlefield_" .. mapBuild .. ".rbxlx")))
	or (rtsBuild and "SandtableNations.rbxlx" or (medBuild and "IronCrown.rbxlx" or "RobloxTotalBattlefield.rbxlx"))

-- 构建标记（用户 11-22：不知道新脚本换没换上）：Config.lua 里的 Config.Build = "dev" 换成「月-日 时:分 提交号」
local stamp = os.date("%m-%d %H:%M")
do
	local ok, r = pcall(process.exec or process.spawn, "git", { "rev-parse", "--short", "HEAD" })   -- Lune 0.9 起 spawn 改名 exec
	if ok and r and r.ok then stamp = stamp .. " " .. (string.gsub(r.stdout, "%s+", "")) end
end
local function stampSource(path, src)
	if string.match(path, "ReplicatedStorage/Config%.lua$") then
		local s2, n = string.gsub(src, 'Config%.Build = "dev"', 'Config.Build = "' .. stamp .. '"', 1)
		if n == 1 then return s2 end
	end
	return src
end

local game = Instance.new("DataModel")
local count = { Script = 0, LocalScript = 0, ModuleScript = 0, Folder = 0 }

local function kindOf(file)
	if file:match("%.server%.lua$") then return "Script", file:gsub("%.server%.lua$", "") end
	if file:match("%.client%.lua$") then return "LocalScript", file:gsub("%.client%.lua$", "") end
	if file:match("%.lua$") then return "ModuleScript", file:gsub("%.lua$", "") end
	return nil
end

local function sorted(list)
	table.sort(list)
	return list
end

local function build(dir, parent)
	for _, name in sorted(fs.readDir(dir)) do
		local path = dir .. "/" .. name
		if fs.isDir(path) then
			local inst
			for _, init in { "init.server.lua", "init.client.lua", "init.lua" } do
				if fs.isFile(path .. "/" .. init) then
					local cls = kindOf(init)
					inst = Instance.new(cls)
					inst.Source = fs.readFile(path .. "/" .. init)
					count[cls] += 1
					break
				end
			end
			if not inst then
				-- StarterPlayer 下面这两个是专门的类（不能是普通 Folder，不然脚本不会被复制给玩家）
				local special = (name == "StarterPlayerScripts" or name == "StarterCharacterScripts") and parent.ClassName == "StarterPlayer"
				inst = parent:FindFirstChild(name) or Instance.new(special and name or "Folder")
				if not special then count.Folder += 1 end
			end
			inst.Name = name
			inst.Parent = parent
			build(path, inst)
		elseif not name:match("^init%.") then
			local cls, base = kindOf(name)
			if cls then
				local s = Instance.new(cls)
				s.Name = base
				s.Source = stampSource(path, fs.readFile(path))
				s.Parent = parent
				count[cls] += 1
			end
		end
	end
end

for _, svcName in sorted(fs.readDir("src")) do
	local svc = game:GetService(svcName)
	build("src/" .. svcName, svc)
end

-- 在 Studio 里导入过一次的原模型（用户把导入的 MeshPart 收进一个文件夹、右键「保存到文件」存成 models/imported/*.rbxm / *.rbxmx）：
--   放进 ServerStorage.ImportedModels，开服时 Imports.lua 按名字收进 ReplicatedStorage.Imported——以后每个版本的地图文件都带着，不用再导一遍
local nImported = 0
if fs.isDir("models/imported") then
	local holder = Instance.new("Folder")
	holder.Name = "ImportedModels"
	for _, name in sorted(fs.readDir("models/imported")) do
		if name:match("%.rbxmx?$") then
			local ok, list = pcall(roblox.deserializeModel, fs.readFile("models/imported/" .. name))
			if ok then
				for _, inst in list do
					inst.Parent = holder
					for _, d in inst:GetDescendants() do
						if d:IsA("BasePart") then nImported += 1 end
					end
					if inst:IsA("BasePart") then nImported += 1 end
				end
			else
				print("读不了 models/imported/" .. name .. "：" .. tostring(list))
			end
		end
	end
	if nImported > 0 then holder.Parent = game:GetService("ServerStorage") end
end

-- 不是脚本的东西：放导入模型的文件夹、流式加载（同 tools/build_rbxlx.py 的说明：用户 11-24 晚「streaming 优化」；
--   原来关着是因为客户端要从 workspace 复制服务器的单位模型——现在模型都在 ReplicatedStorage.Imported，不受 streaming 影响）
local rs = game:GetService("ReplicatedStorage")
if not rs:FindFirstChild("UnitModels") then
	local f = Instance.new("Folder")
	f.Name = "UnitModels"
	f.Parent = rs
end
local ws = game:GetService("Workspace")
-- 11-29 用户「能不能不做流式优化」：关掉（进游戏一次下载整张图，不再走到哪加载到哪）。下面几项半径之类关着时不起作用，留着——想开回来只改这一行
-- 12-01 用户「把流逝加载开开 然后范围调大」：重新打开（11-29 关过），最小 2048 格、目标 8192 格（同 tools/studio/PluginTasks.lua）
-- 12-02：开着，只在内存紧的时候才卸（LowMemory）、目标半径 16384（见 tools/build_rbxlx.py 同一处）
-- 12-07 建国（Config.Mode = "rts"）：关掉流式加载——沙盘的地形是客户端自己按种子写的（服务器那边是空的），开着流式的话服务器下发的空地形块会把它盖掉；
--   单位、建筑也都是客户端自己拼的，没有要流式的东西。Config.lua 里改回 wt 再构建就照旧开着
local rtsMode = rtsBuild or medBuild   -- 铁冠也关流式（地形是客户端写的）
do
	local okC, cfgSrc = pcall(fs.readFile, "src/ReplicatedStorage/Config.lua")
	if okC and string.find(cfgSrc, 'Config.Mode = "rts"', 1, true) then rtsMode = true end
end
ws.StreamingEnabled = not rtsMode
if rtsMode then print("建国模式：关掉流式加载（StreamingEnabled = false）") end
if medBuild then
	ws:SetAttribute("GameMode", "med")
	print("铁冠：Workspace 属性 GameMode = med")
end
if rtsBuild then
	-- 「沙盘建国」的地点文件：开服就进建国（Main/init.server.lua、Client/init.client.lua 开头看这个属性），Studio 插件（PluginTasks）也认它
	ws:SetAttribute("GameMode", "rts")
	print("沙盘建国：Workspace 属性 GameMode = rts")
end
if mapBuild then
	-- 这张图自己的地点文件：开服就开它（不投票、不看地点名），Studio 插件（PluginTasks）照它烘焙地形、提醒导入这张图的模型
	ws:SetAttribute("MapName", mapBuild)
	print("地图 " .. mapBuild .. "：Workspace 属性 MapName = " .. mapBuild)
end
ws.StreamingMinRadius = 2048
ws.StreamingTargetRadius = 16384
pcall(function() ws.ModelStreamingBehavior = roblox.Enum.ModelStreamingBehavior.Improved end)
pcall(function() ws.StreamOutBehavior = roblox.Enum.StreamOutBehavior.LowMemory end)   -- 12-02：只在内存紧的时候才卸（原来 Opportunistic：出了目标半径就卸，飞机上一直进进出出）
pcall(function() ws.StreamingIntegrityMode = roblox.Enum.StreamingIntegrityMode.Disabled end)   -- 不暂停等加载
-- 地形草叶（用户 11-24 发截图：「这个 roblox 的这种草你给海岛地图加上吧」）：Terrain.Decoration、GrassLength 脚本改不了，只能写进地点文件——
--   草叶只长在 Grass 材质上（海岛图写地形时草地照写 Grass：Map.GRASS）；草长 1 = Roblox 最长（截图那样），嫌高在 Studio 里 Workspace → Terrain 调小
local terrainSV = false
do
	local t = ws:FindFirstChildOfClass("Terrain")
	if not t then
		t = roblox.Instance.new("Terrain")
		t.Parent = ws
	end
	-- 沙盘建国：不长草叶——草叶是固定的真实尺寸，沙盘上的车、楼都缩到四分之一，长出来的草比坦克还高
	t.Decoration = not rtsBuild
	t.GrassLength = medBuild and 0.7 or 1   -- 铁冠：草没过脚踝（人高 6.3 格）
	if mapBuild == "vermilion" then t.GrassLength = 0.45 end   -- 赤桥雪谷：高山草场的草短（一格多高：不盖住履带、不挡瞄准镜）
	-- SmoothVoxelsUpgraded 关着（用户 11-24 晚：沙海卡在「正在生成地图……%」）：Roblox 员工在论坛说这是没做完的功能，开着时 FillBlock 等地形操作慢几千到几万倍，
	--   「Please keep it as False」；地点文件里不写的话由 Studio 定默认值。Lune 不认这个属性时 build 末尾直接往 XML 里补
	terrainSV = pcall(function() t.SmoothVoxelsUpgraded = false end)
end
-- 光照（11-27）：Technology 弃用了，换成新版的两项（游戏脚本都写不了——写权限要 PluginOrOpenCloud，只能写进地点文件）：
--   LightingStyle = Realistic（写实：硬的太阳影子、高光，原来 Future 的样子）；
--   PrioritizeLightingQuality = false：画质档往下降时先保住视野距离、先降光照和着色（true 反过来：先保近处的高级阴影、视野先缩）。
--   用户 11-22 要「视野无限远」、11-27 要 M3 上非常丝滑（跟不上时 Roblox 自动把画质档往下调）：false；满画质时两样一样。
--   Technology 不再写：原来写的 Future 对应 Realistic + true，Lune 按属性名排序、它排在这两项后面，Studio 读到它再对一遍就把 false 盖回去了
--   （World.lighting 开服时也写这两项，但游戏脚本写不了，以这里为准；同 tools/build_rbxlx.py）
local L = game:GetService("Lighting")
if not pcall(function()
	L.LightingStyle = roblox.Enum.LightingStyle.Realistic
	L.PrioritizeLightingQuality = false
end) then
	L.Technology = roblox.Enum.Technology.Future   -- 老版本的 Lune 不认这两项：照旧写 Future
	print("注意：这个 Lune 不认 LightingStyle / PrioritizeLightingQuality，地点文件里照旧写 Technology = Future（Studio 里把 Lighting 的 PrioritizeLightingQuality 取消勾选）")
end
L.GlobalShadows = true
if rtsBuild or medBuild then
	L.ClockTime, L.Brightness = 2.3, 2.2
	L.EnvironmentDiffuseScale, L.EnvironmentSpecularScale = 1, 1
else
	-- 编辑器和加载画面沿用开服的阿哈加尔白天参数。LightLooks 只依赖颜色和向量类型。
	local looks = require("@lune/luau").load(fs.readFile("src/ReplicatedStorage/LightLooks.lua"), {
		environment = { Color3 = roblox.Color3, Vector3 = roblox.Vector3 },
	})()
	local lk = (mapBuild and looks.LOOK[mapBuild]) and mapBuild or "hoggar"   -- --map：照那张图的白天
	if lk == "hoggar" then L.ClockTime, L.TimeOfDay = 16.6, "16:36:00"   -- 同 Config.DayNight.lockDayMap
	else L.ClockTime, L.TimeOfDay = 11, "11:00:00" end
	L.GeographicLatitude = looks.LAT[lk]
	for k, path in pairs(looks.PROP) do
		local name = string.match(path, "^Lighting%.(.+)$")
		if name then L[name] = looks.LOOK[lk].day[k] end
	end
end

-- 新版（2022）材质（12-01 深夜用户「目前游戏地图交战区那个沙子太白了 跟外界不一样」）：交战区是 Roblox 的体素地形、外面是零件 / 网格，
--   两边给的是同一个沙色（HoggarTerrain.COLORS.Sand）、同一种材质，可是这个地点文件一直没写 MaterialService.Use2022Materials——没写就是旧版材质：
--   旧版地形的自定义颜色是「在原贴图上按（给的颜色 − 默认颜色）偏」，默认沙色 (143,126,95) 很暗、我们给的 (238,192,112) 亮得多，
--   本来就浅的沙子贴图被推得发白；零件那边是「颜色 × 细节纹」，出来就是给的那个赭黄——所以交战区比外面白。
--   新版材质的地形默认沙色是 (207,203,167)（Roblox 文档 Materials 页的默认颜色表），地形和零件按同一套办法上色（Roblox 发新版材质时说的：
--   地形和零件要能对上颜色）。游戏脚本改不了这一项（Roblox 脚本权限），只能写进地点文件；在 Studio 里是 MaterialService 的属性 Use2022Materials
--   （存档里的名字是 Use2022MaterialsXml）。还差一点的话设置里有「交战区沙色」滑条（Client/Settings.lua）
if not pcall(function() game:GetService("MaterialService").Use2022Materials = true end) then
	print("注意：这个 Lune 写不了 MaterialService.Use2022Materials——在 Studio 里选中 MaterialService，把 Use2022Materials 勾上")
end

-- Lune 把 Source 写成 <string>，Studio 认的是 <ProtectedString>：逐个改过来（CDATA 里的内容不动）
local function protectSource(xml)
	local parts, pos, fixed = {}, 1, 0
	while true do
		local a, b = string.find(xml, '<string name="Source">', pos, true)
		if not a then break end
		table.insert(parts, string.sub(xml, pos, a - 1))
		table.insert(parts, '<ProtectedString name="Source">')
		local i = b + 1
		while true do
			if string.sub(xml, i, i + 8) == "<![CDATA[" then
				local e = string.find(xml, "]]>", i + 9, true)
				table.insert(parts, string.sub(xml, i, e + 2))
				i = e + 3
			elseif string.sub(xml, i, i + 8) == "</string>" then
				table.insert(parts, "</ProtectedString>")
				i += 9
				break
			else
				local nxt = string.find(xml, "<", i, true)
				table.insert(parts, string.sub(xml, i, nxt - 1))
				i = nxt
			end
		end
		fixed += 1
		pos = i
	end
	table.insert(parts, string.sub(xml, pos))
	return table.concat(parts), fixed
end
-- 12-01 夜（用户「你发我游戏文件不要script」：现在发的是整个游戏文件，不再往自己的地点里插更新包）：
--   游戏文件里也带一个只装着 PluginTasks 的 ScriptsUpdate 文件夹（放在 ServerStorage）——装着一键换脚本插件的 Studio 一打开这个文件，
--   插件就照 PluginTasks 做那几件游戏脚本做不了的事：没烘焙的地形自动烘焙（画面上方有进度）、导入的地形 / 石头网格精度改成 Precise、
--   提醒还有哪个模型没导入；做完这个文件夹自己删掉（里面没有脚本可换）。没装插件：这个文件夹就搁着，什么也不做。
--   旁边再放一份插件本体（右键 →「Save as Local Plugin…」就装上了；ServerStorage 里的脚本不运行）
do
	local SS = game:GetService("ServerStorage")
	local upd = Instance.new("Folder")
	upd.Name = "ScriptsUpdate"
	local pt = Instance.new("ModuleScript")
	pt.Name = "PluginTasks"
	pt.Source = fs.readFile("tools/studio/PluginTasks.lua")
	pt.Parent = upd
	upd.Parent = SS
	local plug0 = Instance.new("Script")
	plug0.Name = "全面大战场插件_右键存成本地插件"
	plug0.Source = fs.readFile("tools/studio/ScriptsSwapPlugin.lua")
	plug0.Parent = SS
end
-- ---------------------------------------------------------------- 雾冠河谷（map=mistfall codex=<目录>）
--   codex 的工程本来就是 1 米 ≈ 2.8 格，不用缩；游戏把水面放在 0（codex 的水面在 20），所以整张图往下挪 20 格：
--   · 零件（Workspace.Rainforest，三万多个：树干树冠、石灰岩、瀑布、藤、灌木）原样带上，只挪高度；全都不碰撞、不挡射线——
--     碰撞归游戏自己照这些零件量出来的那 3008 个看不见的碰撞体（Main/MistfallBuild.lua，数据在 MistfallMeta.col）
--   · 地形：tools/mistfall/mist_place.py data 照 codex 的高度表重写好的体素（SmoothGrid.game.bin：水面在 0、四周垫到 ±2048 格、
--     底下垫一层岩石），直接写进地点文件——开服不用现写（Terrain 属性 Baked = "mistfall|<版本>"；开服 World.bakeCheck 再用射线对一遍）
--   · 小植物（蕨、露兜、姜、兰、芋、芭蕉、芦苇、睡莲、落叶、榕须、藤、垂叶 12 种的原型 + 7905 处摆放表）放进 ReplicatedStorage.MistfallKit，
--     客户端照镜头远近现摆（Client/MistfallView.lua）
--   · codex 自己那套对战脚本（Battle、Pilot、Valley 里的规则 / 界面 / 遥控事件、RiverFX、试飞用的载具模型）不要：打仗是游戏自己的
if codexDir and mapBuild == "mistfall" then
	local t0 = os.clock()
	local serde = require("@lune/serde")
	local info = serde.decode("json", fs.readFile(codexDir .. "/mistfall.json"))
	local ver = string.match(fs.readFile("src/ReplicatedStorage/MapMistfall.lua"), 'Map%.TERRAIN_VER = "([^"]+)"')
	assert(ver, "MapMistfall.lua 里没找到 Map.TERRAIN_VER")
	local cg = roblox.deserializePlace(fs.readFile(codexDir .. "/Mistfall_Rainforest.rbxlx"))
	local cws = cg:GetService("Workspace")
	local rf = cws:FindFirstChild("Rainforest")
	assert(rf and rf.ClassName == "Folder", "codex 的工程里没有 Workspace.Rainforest")
	local LIFT = info.lift
	assert(type(LIFT) == "number" and LIFT > 0, "mistfall.json 里没有 lift")
	local CFn = roblox.CFrame.new
	local SEEN = { Folder = true, Model = true, SpecialMesh = true, Attachment = true, Beam = true, ParticleEmitter = true }
	local nPart, nSolid, nFx = 0, 0, 0
	for _, d in ipairs(rf:GetDescendants()) do
		local cn = d.ClassName
		if cn == "Part" then
			local x, y, z, r00, r01, r02, r10, r11, r12, r20, r21, r22 = d.CFrame:GetComponents()
			d.CFrame = CFn(x, y - LIFT, z, r00, r01, r02, r10, r11, r12, r20, r21, r22)
			if d.CanCollide then nSolid += 1 end
			d.CanCollide, d.CanQuery, d.CanTouch = false, false, false
			nPart += 1
		elseif cn == "Beam" or cn == "ParticleEmitter" then
			nFx += 1
		elseif not SEEN[cn] then
			error("codex 的地图里有没见过的东西：" .. cn .. " " .. d:GetFullName())
		end
	end
	-- 数据模块（MistfallMeta.col）是照同一个文件量的：会碰撞的零件数对不上就是两边不是同一版
	assert(nSolid == info.colliders, string.format("会碰撞的零件 %d 个，数据模块里是 %d 个——先重跑 tools/mistfall/mist_place.py data", nSolid, info.colliders))
	-- 撞得倒的树（小树、椰树；MistfallMeta.trees，编号 = 第几行）：一格里零件的顺序是「树干、这棵的枝叶……、下一棵的树干……」，
	--   照这个顺序把每棵树的零件收进一个叫 T<编号> 的模型——客户端倒树（Client/MistfallView.lua）按名字找到整棵，绕树根放倒。
	--   编号按树根的位置对（和数据模块里那一行差不到 0.1 格），对不上就是两边不是同一版
	local meta = require("@lune/luau").load(fs.readFile("src/ReplicatedStorage/MistfallMeta.lua"))()
	assert(#meta.trees == info.trees, "MistfallMeta.trees 的棵数和 mistfall.json 对不上——先重跑 tools/mistfall/mist_place.py data")
	local tgrid = {}
	for id, t in ipairs(meta.trees) do
		local key = math.floor(t[2] / 8) * 4096 + math.floor(t[4] / 8)
		tgrid[key] = tgrid[key] or {}
		table.insert(tgrid[key], { id = id, x = t[2], y = t[3], z = t[4], n = 0 })
	end
	local function treeAt(x, y, z)
		local gx, gz = math.floor(x / 8), math.floor(z / 8)
		for ix = gx - 1, gx + 1 do
			for iz = gz - 1, gz + 1 do
				for _, q in ipairs(tgrid[ix * 4096 + iz] or {}) do
					if math.abs(q.x - x) < 0.1 and math.abs(q.y - y) < 0.1 and math.abs(q.z - z) < 0.1 then return q end
				end
			end
		end
		return nil
	end
	local TRUNK = { ["Understorey"] = "Sapling", ["Coconut palms"] = "Palm bole" }
	local nTree, nTreePart = 0, 0
	for fname, trunkName in pairs(TRUNK) do
		local f = rf:FindFirstChild(fname)
		assert(f, "codex 的地图里没有 " .. fname)
		for _, cell in ipairs(f:GetChildren()) do
			local cur = nil
			for _, d in ipairs(cell:GetChildren()) do   -- GetChildren 是照文件里的顺序
				if d.ClassName == "Part" then
					if d.Name == trunkName then
						-- 树根 = 圆柱（轴是零件的 X）低的那一头；这时候零件已经往下挪过了
						local cf = d.CFrame
						local half = cf.XVector * (d.Size.X / 2)
						local a, b = cf.Position - half, cf.Position + half
						local base = (a.Y <= b.Y) and a or b
						local q = treeAt(base.X, base.Y, base.Z)
						assert(q and q.n == 0, "有一棵树在数据模块里找不到（或者重了）：" .. d:GetFullName())
						q.n = 1
						cur = Instance.new("Model")
						cur.Name = "T" .. q.id
						cur.Parent = cell
						nTree += 1
					end
					if cur then
						d.Parent = cur
						nTreePart += 1
					end
				end
			end
		end
	end
	assert(nTree == #meta.trees, string.format("收了 %d 棵树，数据模块里是 %d 棵", nTree, #meta.trees))
	-- 小植物的原型和摆放表
	local valley = cg:GetService("ReplicatedStorage"):FindFirstChild("Valley")
	local plants = valley and valley:FindFirstChild("Plants")
	local habitat = valley and valley:FindFirstChild("Habitat")
	local sites = habitat and habitat:FindFirstChild("Sites")
	assert(plants and sites and sites.ClassName == "StringValue", "codex 的工程里没有 Valley.Plants / Valley.Habitat.Sites")
	assert(#sites.Value % 11 == 0, "Sites 的长度不是 11 的倍数")
	local nKit = 0
	for _, d in ipairs(plants:GetDescendants()) do
		local cn = d.ClassName
		if cn == "Part" then
			d.CanCollide, d.CanQuery, d.CanTouch = false, false, false
			d.Anchored = true
			nKit += 1
		elseif cn ~= "Model" and cn ~= "SpecialMesh" then
			error("小植物的原型里有没见过的东西：" .. cn .. " " .. d:GetFullName())
		end
	end
	local kit = Instance.new("Folder")
	kit.Name = "MistfallKit"
	plants.Parent = kit
	sites.Parent = kit
	kit.Parent = rs
	-- 地形
	local grid = fs.readFile(codexDir .. "/SmoothGrid.game.bin")
	assert(#grid == info.grid_bytes, string.format("SmoothGrid.game.bin 是 %d 字节，mistfall.json 里记的是 %d", #grid, info.grid_bytes))
	local ct = cws:FindFirstChildOfClass("Terrain")
	local mt = ws:FindFirstChildOfClass("Terrain")
	assert(ct and mt, "没有 Terrain")
	mt.SmoothGrid = grid
	mt:SetAttribute("Baked", "mistfall|" .. ver)
	mt.WaterColor, mt.WaterTransparency, mt.WaterReflectance = ct.WaterColor, ct.WaterTransparency, ct.WaterReflectance
	mt.WaterWaveSize, mt.WaterWaveSpeed = ct.WaterWaveSize, ct.WaterWaveSpeed
	mt.Decoration = true
	mt.GrassLength = ct.GrassLength
	local clouds = ct:FindFirstChildOfClass("Clouds")
	if clouds and not mt:FindFirstChildOfClass("Clouds") then clouds.Parent = mt end
	rf.Parent = ws
	ws:SetAttribute("MfCodex", true)
	-- 流式加载：这张图连垫的海底一共 ±2048 格、零件三万多个（赤桥雪谷是四十多万个）——照游戏别的图的办法整张送：
	--   一定送到的 1536 格（约 550 米）、尽量送到的 16384 格；只在内存紧的时候才卸。远处没送到的格由 Roblox 换成低精度的替身
	--   （codex 的每格模型是 Automatic）。codex 自己定的是 292 / 1144（坦克够用，飞机上看远处的树一片片冒出来）
	ws.StreamingMinRadius = 1536
	ws.StreamingTargetRadius = 16384
	local bin = roblox.serializePlace(game)
	fs.writeFile(out, bin)
	-- 写完再读一遍对一下：地形原样在、标记在、零件数对
	local back = roblox.deserializePlace(bin)
	local bws = back:GetService("Workspace")
	local bt = bws:FindFirstChildOfClass("Terrain")
	assert(bt.SmoothGrid == grid, "读回来的地形和写进去的不一样")
	assert(bt:GetAttribute("Baked") == "mistfall|" .. ver, "读回来的 Baked 标记不对")
	assert(bws:GetAttribute("MapName") == "mistfall" and bws:GetAttribute("MfCodex") == true, "读回来的 Workspace 属性不对")
	local bParts, bLow = 0, 1e9
	for _, d in ipairs(bws.Rainforest:GetDescendants()) do
		if d.ClassName == "Part" then
			bParts += 1
			assert(not d.CanCollide and not d.CanQuery, "读回来有零件还会碰撞")
			bLow = math.min(bLow, d.CFrame.Position.Y)
		end
	end
	assert(bParts == nPart, "读回来的零件数不对")
	local bTrees = 0
	for _, d in ipairs(bws.Rainforest:GetDescendants()) do
		if d.ClassName == "Model" and string.match(d.Name, "^T%d+$") then bTrees += 1 end
	end
	assert(bTrees == nTree, "读回来的树的模型数不对")
	local bKit = back:GetService("ReplicatedStorage"):FindFirstChild("MistfallKit")
	assert(bKit and bKit:FindFirstChild("Plants") and #bKit.Plants:GetChildren() == 12 and #bKit.Sites.Value == #sites.Value, "读回来的小植物不对")
	assert(not back:GetService("ReplicatedStorage"):FindFirstChild("Valley") and not back:GetService("ServerScriptService"):FindFirstChild("Battle"), "codex 的对战脚本混进来了")
	print(string.format("雾冠河谷并进来了：零件 %d 个（往下挪 %g 格，都不碰撞；原来会碰撞的 %d 个）、水带和水雾 %d 个、小植物原型 %d 件 / 摆放 %d 处，%.1f 秒",
		nPart, LIFT, nSolid, nFx, nKit, #sites.Value / 11, os.clock() - t0))
	print(string.format("   撞得倒的树 %d 棵（%d 个零件收进 T<编号> 模型）；地形 %d 字节（Baked = mistfall|%s）；最低的零件在 %.1f；流式加载半径 %d / %d",
		nTree, nTreePart, #grid, ver, bLow, ws.StreamingMinRadius, ws.StreamingTargetRadius))
	print(string.format("写好了 %s（二进制，%.1f MB）：Script %d、LocalScript %d、ModuleScript %d、Folder %d；构建标记 %s",
		out, #bin / 1e6, count.Script, count.LocalScript, count.ModuleScript, count.Folder, stamp))
	return
end
-- ---------------------------------------------------------------- codex 的地图（codex=<目录>）
--   codex 的工程是 1 米 = 3.2 格（谷地 ±6400 格），游戏里 1 米 = 2.8 格（车、弹道、地图模块 MapVermilion 都照这个）：
--   · 零件（45.7 万个）整体缩到 0.875：位置、大小都乘；全都不碰撞、不挡射线——碰撞和交互照旧归游戏自己的碰撞盒（VermilionBuild.lua，
--     就是照 codex 这些零件量出来的），codex 的零件只管看
--   · 地形不用 codex 写好的那份（缩不了）：游戏照同一份 Blender 高程自己写（插件打开时烘焙 / 开服时写），材质图、颜色都是 codex 的
--   · VP_Source（内嵌的高精度模型）原样带上；VermilionDetail 换成打过缩放补丁的（tools/vermilion/codex_place.py）
--   · 四个 SpawnLocation 不要（出生归游戏管）；codex 的光照抄在 LightLooks.lua 的 VERMILION 里，云带上
if codexDir and mapBuild == "vermilion" then
	local t0 = os.clock()
	local cg = roblox.deserializePlace(fs.readFile(codexDir .. "/codex_lz4.rbxl"))
	local cws = cg:GetService("Workspace")
	local vp = cws:FindFirstChild("VermilionPass")
	assert(vp and vp.ClassName == "Model", "codex 的工程里没有 Workspace.VermilionPass")
	local K = 0.875
	local CFn, V3n = roblox.CFrame.new, roblox.Vector3.new
	local nPart, nSpawn = 0, 0
	local src = cg:GetService("ReplicatedStorage"):FindFirstChild("VP_Source")
	assert(src, "codex 的工程里没有 ReplicatedStorage.VP_Source")
	-- 用不上的：看不见的岩石碰撞盒（Outcrops，六千多个；游戏的岩石碰撞体是自己摆的）、原点上那个记号
	local nDrop = 0
	for _, name in ipairs({ "Outcrops", "Origin" }) do
		local o = vp:FindFirstChild(name)
		if o then
			nDrop += #o:GetDescendants() + 1
			o:Destroy()
		end
	end
	-- tools/vermilion/codex_place.py prepare <目录> <缓存> 出的 patch/：房子的高精度模型一座一块（VPB…）、电线杆做成林子里的第 31 种「树」
	local patchNote = "没有 patch/（房子的高精度模型没拆、电线杆没换）"
	if fs.isFile(codexDir .. "/patch/manifest.json") then
		local serde = require("@lune/serde")
		local man = serde.decode("json", fs.readFile(codexDir .. "/patch/manifest.json"))
		local SEG = man.seg
		local function setValue(name, text)
			local old = src:FindFirstChild(name)
			if old then old:Destroy() end
			if #text <= SEG then
				local v = Instance.new("StringValue")
				v.Name = name
				v.Value = text
				v.Parent = src
			else   -- 同 codex 存长串的办法：一个 Folder，里面 "1"、"2"……各一段
				local f = Instance.new("Folder")
				f.Name = name
				local i = 0
				for a = 1, #text, SEG do
					i += 1
					local v = Instance.new("StringValue")
					v.Name = tostring(i)
					v.Value = string.sub(text, a, a + SEG - 1)
					v.Parent = f
				end
				f.Parent = src
			end
		end
		for _, name in ipairs(man.set) do setValue(name, fs.readFile(codexDir .. "/patch/" .. name .. ".b64")) end
		for _, name in ipairs(man.remove) do
			local old = src:FindFirstChild(name)
			assert(old, "要去掉的 " .. name .. " 本来就没有")
			old:Destroy()
		end
		-- 各格的 Field（追加了电线杆的记录）；原来没有林子模型的格照别的格的样子新建一个
		local woods = vp:FindFirstChild("Forest")
		assert(woods, "codex 的地图里没有 Forest")
		local sample = nil
		for _, c in ipairs(woods:GetChildren()) do
			if c.ClassName == "Model" and c:FindFirstChild("Field") then sample = c break end
		end
		assert(sample, "Forest 里没有带 Field 的格")
		local nField, nNew = 0, 0
		for line in string.gmatch(fs.readFile(codexDir .. "/patch/fields.tsv"), "[^\n]+") do
			local cell, b64 = string.match(line, "^(%-?%d+_%-?%d+)\t(%S+)$")
			assert(cell, "fields.tsv 里有一行看不懂")
			local m = woods:FindFirstChild(cell)
			if not m then
				m = sample:Clone()
				for _, c in ipairs(m:GetChildren()) do c:Destroy() end
				m.Name = cell
				m.Parent = woods
				nNew += 1
			end
			local fv = m:FindFirstChild("Field")
			if not fv then
				fv = Instance.new("StringValue")
				fv.Name = "Field"
				fv.Parent = m
			end
			fv.Value = b64
			nField += 1
		end
		-- 电线杆的零件（杆 timber、横担 oak、瓷瓶 glass；在 Roadside 和 Trim 的「Wires and milestones」里）挪进那根杆所在的格：
		--   之后它们就同树一样——近处 codex 的脚本换成高精度的那一根，远处是这几个零件；游戏放倒树的办法也放得倒它
		local poles, grid = {}, {}
		for line in string.gmatch(fs.readFile(codexDir .. "/patch/poles.tsv"), "[^\n]+") do
			local x, y, z, yaw, cell = string.match(line, "^(%S+)\t(%S+)\t(%S+)\t(%S+)\t(%S+)$")
			local q = { x = tonumber(x), z = tonumber(z), cell = cell, n = 0 }
			poles[#poles + 1] = q
			local key = math.floor(q.x / 64) * 100000 + math.floor(q.z / 64)
			grid[key] = grid[key] or {}
			table.insert(grid[key], q)
		end
		local POLE_PART = { timber = true, oak = true, glass = true }
		local nMoved = 0
		local function movePoles(model)
			for _, d in ipairs(model:GetDescendants()) do
				if (d.ClassName == "Part" or d.ClassName == "WedgePart") and POLE_PART[d.Name] then
					local p = d.CFrame.Position
					local best, bd = nil, 9 * 9
					local gx, gz = math.floor(p.X / 64), math.floor(p.Z / 64)
					for ix = gx - 1, gx + 1 do
						for iz = gz - 1, gz + 1 do
							for _, q in ipairs(grid[ix * 100000 + iz] or {}) do
								local dd = (q.x - p.X) ^ 2 + (q.z - p.Z) ^ 2
								if dd < bd then best, bd = q, dd end
							end
						end
					end
					assert(best, "有一个电线杆的零件离哪根杆都远：" .. d:GetFullName())
					d.Parent = woods:FindFirstChild(best.cell)
					best.n += 1
					nMoved += 1
				end
			end
		end
		for _, folder in ipairs({ "Roadside", "Trim" }) do
			local f = vp:FindFirstChild(folder)
			for _, m in ipairs(f and f:GetChildren() or {}) do
				if string.find(m.Name, "Wires and milestones", 1, true) then movePoles(m) end
			end
		end
		for _, q in ipairs(poles) do assert(q.n == 5, string.format("电线杆 (%.0f, %.0f) 的零件不是 5 个（%d）", q.x, q.z, q.n)) end
		patchNote = string.format("VP_Source 换 / 加了 %d 项、去掉 %d 项（房子 193 座一座一块）；%d 格的 Field 追加了电线杆（新建 %d 格）；%d 根电线杆的 %d 个零件挪进了林子",
			#man.set, #man.remove, nField, nNew, #poles, nMoved)
	end
	for _, d in ipairs(vp:GetDescendants()) do
		local cn = d.ClassName
		if cn == "SpawnLocation" then
			d:Destroy()
			nSpawn += 1
		elseif cn == "Part" or cn == "WedgePart" then
			local x, y, z, r00, r01, r02, r10, r11, r12, r20, r21, r22 = d.CFrame:GetComponents()
			local sz = d.Size
			d.Size = V3n(sz.X * K, sz.Y * K, sz.Z * K)
			d.CFrame = CFn(x * K, y * K, z * K, r00, r01, r02, r10, r11, r12, r20, r21, r22)
			d.CanCollide, d.CanQuery, d.CanTouch = false, false, false
			nPart += 1
		elseif cn ~= "Model" and cn ~= "Folder" and cn ~= "StringValue" then
			error("codex 的地图里有没见过的东西：" .. cn .. " " .. d:GetFullName())
		end
	end
	-- 房子、桥、掩体、车场这几类（零件拼的那一份，八千来个零件）整张图一直在：codex 的高精度模型还没造好的头一两分钟、
	--   或者那段脚本没跑起来时，远处的镇子、桥也看得见（别的——细件、林子——照旧只送身边一片）
	local nPersist = 0
	for _, fname in ipairs({ "Bridges", "Village", "Farm", "Works", "Cover", "Spawns" }) do
		local f = vp:FindFirstChild(fname)
		for _, m in ipairs(f and f:GetChildren() or {}) do
			if m.ClassName == "Model" then
				m.ModelStreamingMode = roblox.Enum.ModelStreamingMode.Persistent
				nPersist += 1
			end
		end
	end
	vp.Parent = ws
	src.Parent = rs
	local sps = game:GetService("StarterPlayer"):FindFirstChild("StarterPlayerScripts")
	assert(sps, "没有 StarterPlayerScripts")
	local ls = Instance.new("LocalScript")
	ls.Name = "VermilionDetail"
	ls.Source = fs.readFile(codexDir .. "/VermilionDetail.lua")
	ls.Parent = sps
	local ct = cws:FindFirstChildOfClass("Terrain")
	local clouds = ct and ct:FindFirstChildOfClass("Clouds")
	local mt = ws:FindFirstChildOfClass("Terrain")
	if clouds and mt and not mt:FindFirstChildOfClass("Clouds") then clouds.Parent = mt end
	ws:SetAttribute("VpCodex", true)
	-- 四十多万个零件：身边一片才送到客户端（远处的整块模型由 Roblox 换成低精度的替身：codex 给模型设了 LevelOfDetail = StreamingMesh）。
	--   codex 定的是 256 / 2048（他的尺子；这边的 224 / 1792）。游戏别的图是 2048 / 16384——这张图零件太多，取中间：
	--   一定送到的 1536 格（约 550 米）、尽量送到的 3072 格（约 1.1 公里）。再远处的地面由 HoggarFar 照真高度垫替身（体素没送到的块它认得出）；
	--   车、飞机、据点、上面那几类房子是 Persistent 的，不受这个管。嫌远处空 / 嫌卡：Studio 里改 Workspace 的这两项
	ws.StreamingMinRadius = 1536
	ws.StreamingTargetRadius = 3072
	-- 卸的办法照游戏别的图：只在内存紧的时候才卸（LowMemory）。出了目标半径就卸（Opportunistic）飞机上会一直进进出出（12-02 改掉过）
	print(string.format("codex 的地图并进来了：零件 %d 个（缩到 %.3f，都不碰撞）、SpawnLocation 去掉 %d 个、用不上的去掉 %d 个、VP_Source %d 项，%.1f 秒",
		nPart, K, nSpawn, nDrop, #src:GetDescendants(), os.clock() - t0))
	print("   " .. patchNote)
	print(string.format("   房子、桥这几类 %d 个模型设成一直在（Persistent）；流式加载半径 %d / %d", nPersist, ws.StreamingMinRadius, ws.StreamingTargetRadius))
	local bin = roblox.serializePlace(game)
	fs.writeFile(out, bin)
	print(string.format("写好了 %s（二进制，%.1f MB；再用 tools/vermilion/codex_place.py pack 压一遍）：Script %d、LocalScript %d、ModuleScript %d、Folder %d；构建标记 %s",
		out, #bin / 1e6, count.Script, count.LocalScript, count.ModuleScript, count.Folder, stamp))
	return
end
local xml, fixed = protectSource(roblox.serializePlace(game, true))
if not terrainSV or not string.find(xml, '"SmoothVoxelsUpgraded"', 1, true) then   -- Lune 的属性表里没有它：照 Roblox 地点文件的写法补进 Terrain 的 Properties
	local a = string.find(xml, '<Item class="Terrain"', 1, true)
	local b = a and string.find(xml, "<Properties>", a, true)
	if b then xml = string.sub(xml, 1, b + 11) .. '\n        <bool name="SmoothVoxelsUpgraded">false</bool>' .. string.sub(xml, b + 12) end
end
fs.writeFile(out, xml)
print("Source 改成 ProtectedString：" .. fixed .. " 处")
print(string.format("写好了 %s：Script %d、LocalScript %d、ModuleScript %d、Folder %d", out, count.Script, count.LocalScript, count.ModuleScript, count.Folder))
if nImported > 0 then print("带上了 models/imported 里导入过的原模型：" .. nImported .. " 块") end

-- 只换脚本的更新包（用户：怎么才能只改脚本）：ScriptsUpdate.rbxmx，一个 ScriptsUpdate 文件夹，里面按服务分好
--   ReplicatedStorage / ServerScriptService / StarterPlayerScripts 三个子文件夹，装着 src/ 里全部脚本。用户在自己的地点（导入过的模型、地图都在）
--   里「从文件插入」它，再在命令栏粘一行（docs/import_guide.txt「三、只换脚本」）：同名的旧脚本删掉、新的放进去，模型和地图不动
local count0 = table.clone(count)
local pack = Instance.new("Folder")
pack.Name = "ScriptsUpdate"
for _, svcName in sorted(fs.readDir("src")) do
	local f = Instance.new("Folder")
	if svcName == "StarterPlayer" then
		f.Name = "StarterPlayerScripts"
		build("src/StarterPlayer/StarterPlayerScripts", f)
	else
		f.Name = svcName
		build("src/" .. svcName, f)
	end
	f.Parent = pack
end
count = count0
-- 11-29：更新包里另带一份插件（tools/studio/ScriptsSwapPlugin.lua：换脚本 + 导入模型优化）——插进来以后右键它「Save as Local Plugin…」覆盖旧插件
--   （命令栏打不开的用户靠插件换脚本；旧插件只认 ScriptsUpdate 文件夹，这个 Script 在文件夹外面，不会被它删掉）。
--   普通 Script：编辑状态下不运行；测试运行时第一行看不是编辑状态就退出
-- 换脚本时插件先跑的额外步骤（tools/studio/PluginTasks.lua：11-29 第六包把网格精度改回来、认出旧插件就提醒换）
local ptask = Instance.new("ModuleScript")
ptask.Name = "PluginTasks"
ptask.Source = fs.readFile("tools/studio/PluginTasks.lua")
ptask.Parent = pack
local plug = Instance.new("Script")
plug.Name = "全面大战场插件_右键存成本地插件"
plug.Source = fs.readFile("tools/studio/ScriptsSwapPlugin.lua")
local packXml = protectSource(roblox.serializeModel({ pack, plug }, true))
local packOut = string.gsub(out, "[^/\\]+$", "ScriptsUpdate.rbxmx")
if mapBuild then
	print("（--map：更新包和主文件共用，这一遍不写 " .. packOut .. "）；构建标记 " .. stamp)
else
	fs.writeFile(packOut, packXml)
	print("写好了 " .. packOut .. "（只换脚本的更新包）；构建标记 " .. stamp)
end
