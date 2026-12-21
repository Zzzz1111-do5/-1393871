-- 全面大战场 / 沙盘建国：更新包（ScriptsUpdate.rbxmx，两个游戏共用）自带的额外步骤——一键换脚本插件换脚本时先跑这个（tools/studio/ScriptsSwapPlugin.lua ③）
--   11-29 第六包（用户「这些低画质山看起来太难受了」「我想要游戏画质更高」）：上一版插件把导入的山体、树、房子的网格精度改成了 Performance
--   （Roblox 这一档为了帧数会牺牲外观，山成了一块块棱角）。这里改回来：谷外的雪山 Precise、岩石扫描山和房子、树 Automatic。
--   旧插件（没有 ver 号）换完脚本还会再跑一遍它自己的「改成 Performance」，所以这里等一秒再改；
--   以后每次打开地点旧插件还会改回去——Output 里提醒换插件（Workspace 里「全面大战场插件_右键存成本地插件」右键存成本地插件、覆盖旧的）
--   11-29 第八包（用户「然后现在飞机还是会撞空气坠毁 而且飞机还是卡」）：地形没烘焙、或者烘的是旧版本，换完脚本自动烘焙一次雪山图——
--   用户的命令栏打不开，原来写在说明里的 require(…TerrainBake)() 一直跑不了：每次开服服务器都在后台写十几二十分钟地形
--   （Studio 里服务器、客户端在同一台机器上，一直卡；没写到的地方又是一块块平地）。烘好按 ⌘S 存档，之后开服不再写地形
return function(ctx)
	-- 第八十三包：「沙盘建国」的地点（Workspace 属性 GameMode = rts，tools/build.luau --rts 出的文件；同一个插件、同一个更新包）——
	--   流式加载必须关着（沙盘、首都的地形都是每个客户端自己写的，开着的话服务器那边空的地形块会把它盖掉），
	--   不烘焙阿哈加尔图（那是载具对战的地图，建国开服时整个清掉）、不提醒导入远处地形 / 大石头；网格精度照旧改（车、飞机的原模型也在里面）
	local rts = false
	pcall(function() rts = workspace:GetAttribute("GameMode") == "rts" end)
	if rts then
		local okR, running = pcall(function() return game:GetService("RunService"):IsRunning() end)
		if not (okR and running) then
			local cur = nil
			pcall(function() cur = workspace.StreamingEnabled end)
			if cur ~= false then
				pcall(function() workspace.StreamingEnabled = false end)
				local now = nil
				pcall(function() now = workspace.StreamingEnabled end)
				if now == false then
					pcall(function() game:GetService("ChangeHistoryService"):SetWaypoint("RtsStreamingOff") end)
					print("[沙盘建国] 更新包：流式加载关掉了（沙盘的地形是客户端自己写的）。记得保存（⌘S / Ctrl+S）")
				else
					warn("[沙盘建国] 流式加载没关掉：资源管理器里点 Workspace，属性面板里把 StreamingEnabled 取消勾选，再保存")
				end
			else
				print("[沙盘建国] 流式加载关着（沙盘的地形是客户端自己写的）")
			end
		end
		local FIDr = Enum.RenderFidelity
		local n = 0
		for _, root in ipairs({ workspace, ctx.RS, ctx.SS }) do
			for _, d in ipairs(root:GetDescendants()) do
				if d:IsA("MeshPart") and string.match(d.Name, "^[NB]_[%w_]-__") then
					local ok, curF = pcall(function() return d.RenderFidelity end)
					if ok and curF == FIDr.Performance and pcall(function() d.RenderFidelity = FIDr.Automatic end) then n += 1 end
				end
			end
		end
		if n > 0 then print("[沙盘建国] 更新包：" .. n .. " 块网格精度改回 Automatic。记得保存（⌘S / Ctrl+S）") end
		return
	end
	-- 12-02：流式加载开着，但只在内存紧时才卸、目标半径 16384（用户「开飞机我会看见地图区块没加载出来」；没送到的块客户端按真高度垫远处地形）——下面是 12-01 打开时的说明
	-- 12-01（用户「把流逝加载开开 然后范围调大 然后 我需要平滑的streaming 而不是移动到一块突然蹦出来一个东西」）：流式加载重新打开、范围调大。
	--   11-29「能不能不做流式优化」那次插件把它关了；现在一张图 65 公里、东西多，全收到本机太卡。
	--   这几项游戏脚本改不了，插件在编辑状态下能改：
	--   · StreamingEnabled 开；最小半径 2048 格（这一圈以内一定先送到）、目标半径 8192 格（约 2.9 公里；关掉以前是 512 / 4096）
	--   · 出了目标半径的才卸（Opportunistic：身边留着的东西有个上限，不会越飞越多）；不暂停等加载（飞机一秒飞上千格，暂停会一直卡住）
	--   平滑：新流进来的东西在客户端淡入、远处先有简化的替身垫着（Client/Stream.lua、Client/FarLod.lua）。改不动（Studio 不让）就在 Output 里提示手动改
	do
		local okR, running = pcall(function() return game:GetService("RunService"):IsRunning() end)
		if not (okR and running) then
			local changed, failed = {}, {}
			local function set(k, v, show)
				local cur = nil
				local okG = pcall(function() cur = workspace[k] end)
				if okG and cur == v then return end
				pcall(function() workspace[k] = v end)
				local now = nil
				pcall(function() now = workspace[k] end)
				if now == v then table.insert(changed, k) else table.insert(failed, k .. " = " .. show) end
			end
			-- 12-02：开着，只在内存紧的时候才卸（LowMemory，原来 Opportunistic）、目标半径 16384（见 tools/build_rbxlx.py 同一处）
			set("StreamingEnabled", true, "勾上")
			set("StreamingMinRadius", 2048, "2048")
			set("StreamingTargetRadius", 16384, "16384")
			for _, kv in ipairs({ { "ModelStreamingBehavior", "Improved" }, { "StreamOutBehavior", "LowMemory" }, { "StreamingIntegrityMode", "Disabled" } }) do
				local okE, e = pcall(function() return Enum[kv[1]][kv[2]] end)
				if okE and e then set(kv[1], e, kv[2]) end
			end
			if #failed > 0 then
				warn("[全面大战场] 流式加载这几项没改动：资源管理器里点 Workspace，属性面板里改成 " .. table.concat(failed, "、") .. "，再保存（⌘S / Ctrl+S）")
			end
			if #changed > 0 then
				pcall(function() game:GetService("ChangeHistoryService"):SetWaypoint("StreamingLowMemory") end)
				print("[全面大战场] 更新包：流式加载改成只在内存紧时才卸（目标半径 16384 格；改了 " .. table.concat(changed, "、") .. "）。记得保存（⌘S / Ctrl+S）")
			elseif #failed == 0 then
				print("[全面大战场] 流式加载已经是只在内存紧时才卸（目标半径 16384 格）")
			end
		end
	end
	local FID = Enum.RenderFidelity
	local function fix()
		local n = 0
		for _, root in ipairs({ workspace, ctx.RS, ctx.SS }) do
			for _, d in ipairs(root:GetDescendants()) do
				if d:IsA("MeshPart") then
					local nm = d.Name
					local want, force = nil, false
					local pk = string.match(nm, "^P_(%w+)__")
					if pk then
						want, force = (pk == "rockscan") and FID.Automatic or FID.Precise, true
					elseif string.match(nm, "^[NB]_[%w_]-__") then
						want = FID.Automatic
					end
					if want then
						local ok, cur = pcall(function() return d.RenderFidelity end)
						if ok and cur ~= want and (force or cur == FID.Performance) then
							if pcall(function() d.RenderFidelity = want end) then n += 1 end
						end
					end
				end
			end
		end
		if n > 0 then
			pcall(function() game:GetService("ChangeHistoryService"):SetWaypoint("FidelityFix") end)
			print("[全面大战场] 更新包：" .. n .. " 块网格精度改好了（地形网格、大石头 Precise，别的 Automatic）。记得保存（⌘S / Ctrl+S）")
		end
		-- 第一百包《赤桥雪谷》的网格（一千七百来块）：都不参与碰撞（挡车挡弹的是另摆的方盒；只有石头 N_vprk… 拿网格当碰撞体）——
		--   碰撞精度改成 Box（导入时默认按外形分解成凸块，白占内存、进游戏多下一份）；树的叶片是单层的面片：两面都画
		local nb, nd = 0, 0
		for _, root in ipairs({ workspace, ctx.RS, ctx.SS }) do
			for _, d in ipairs(root:GetDescendants()) do
				if d:IsA("MeshPart") then
					local nm = d.Name
					local vis = string.match(nm, "^B_vp[ts]__") or string.match(nm, "^P_vp[fmg]__") or (string.match(nm, "^N_vp") and not string.match(nm, "^N_vprk"))
					if vis then
						local ok, cur = pcall(function() return d.CollisionFidelity end)
						if ok and cur ~= Enum.CollisionFidelity.Box and pcall(function() d.CollisionFidelity = Enum.CollisionFidelity.Box end) then nb += 1 end
					end
					if string.match(nm, "^N_vp[slmpue]%d") then
						local ok, cur = pcall(function() return d.DoubleSided end)
						if ok and cur ~= true and pcall(function() d.DoubleSided = true end) then nd += 1 end
					end
				end
			end
		end
		if nb + nd > 0 then
			pcall(function() game:GetService("ChangeHistoryService"):SetWaypoint("VermilionMeshFix") end)
			print("[全面大战场] 更新包：《赤桥雪谷》的网格 " .. nb .. " 块碰撞精度改成 Box、" .. nd .. " 块树叶改成两面都画。记得保存（⌘S / Ctrl+S）")
		end
	end
	-- 地形自动烘焙：等插件把新脚本换上去（PluginTasks 在换之前跑）再开始；游戏在跑、没有烘焙脚本、已经烘好了这一版的都不动
	task.delay(3, function()
		local okR, running = pcall(function() return game:GetService("RunService"):IsRunning() end)
		if okR and running then return end
		local main = ctx.SSS:FindFirstChild("Main")
		local tb = main and main:FindFirstChild("TerrainBake")
		-- 烘哪张图：这个地点文件指定了的那张（Workspace 属性 MapName，第一百包《赤桥雪谷》的地点文件带着 "vermilion"），没指定就是阿哈加尔
		local mapId, mapZh = "hoggar", "阿哈加尔"
		pcall(function()
			local a = workspace:GetAttribute("MapName")
			if type(a) == "string" and a ~= "" and ctx.RS:FindFirstChild("Map" .. string.upper(string.sub(a, 1, 1)) .. string.sub(a, 2)) then mapId = a end
		end)
		if mapId == "vermilion" then mapZh = "赤桥雪谷" elseif mapId == "mistfall" then mapZh = "雾冠河谷" elseif mapId ~= "hoggar" then mapZh = mapId end
		local ms = ctx.RS:FindFirstChild("Map" .. string.upper(string.sub(mapId, 1, 1)) .. string.sub(mapId, 2))
		if not (tb and tb:IsA("ModuleScript") and ms and ms:IsA("ModuleScript")) then return end
		local okV, ver = pcall(function() return require(ms).TERRAIN_VER end)
		if not okV or not ver then return end
		local cur = nil
		pcall(function() cur = workspace.Terrain:GetAttribute("Baked") end)
		if cur == mapId .. "|" .. tostring(ver) then
			print("[全面大战场] 地形已经烘焙好了（" .. tostring(cur) .. "）")
			return
		end
		warn("[全面大战场] 地形" .. (cur and ("烘的是旧版本（" .. tostring(cur) .. "）") or "还没烘焙") .. "：现在自动烘焙" .. mapZh .. "图（" .. tostring(ver)
			.. "）。要几分钟，这期间 Studio 会有点卡，Output 每 5 秒报一次进度；出现「烘焙完了」以后按 ⌘S 保存——之后开服不再在后台写地形")
		-- 12-01（用户「然后就是游戏现在非常的卡」）：烘焙要几分钟，原来只在 Output 里报进度——没看 Output 就点了「开始」的话，
		--   这一局的地形是半截的、服务器还要在后台重写一遍（很卡、地面一块块冒出来）。在 Studio 的画面正上方写一行大字：正在烘焙、到百分之几、完了提醒保存
		local gui, label = nil, nil
		pcall(function()
			gui = Instance.new("ScreenGui")
			gui.Name = "TotalWarBake"
			gui.DisplayOrder = 1000
			label = Instance.new("TextLabel")
			label.AnchorPoint = Vector2.new(0.5, 0)
			label.Position = UDim2.new(0.5, 0, 0, 12)
			label.Size = UDim2.fromOffset(760, 56)
			label.BackgroundColor3 = Color3.fromRGB(20, 22, 26)
			label.BackgroundTransparency = 0.15
			label.TextColor3 = Color3.fromRGB(255, 214, 120)
			label.Font = Enum.Font.GothamBold
			label.TextSize = 18
			label.TextWrapped = true
			label.Text = "全面大战场：正在烘焙地形 0%（要几分钟）——烘完以前先不要点「开始」"
			label.Parent = gui
			gui.Parent = game:GetService("CoreGui")
		end)
		local function say(text, col)
			if label then pcall(function() label.Text = text if col then label.TextColor3 = col end end) end
		end
		local done = false
		local phase, last = 1, 0   -- 进度分两段报（先基地一带、再整张图，各从 0 到 1）：拼成一个不回头的百分比（前一段算三成）
		local okB, err = pcall(function()
			done = require(tb)(mapId, function(k)
				k = math.clamp(tonumber(k) or 0, 0, 1)
				if k < last - 0.5 then phase = 2 end
				last = k
				local pct = (phase == 1) and (k * 30) or (30 + k * 70)
				say(string.format("全面大战场：正在烘焙地形 %d%%（要几分钟）——烘完以前先不要点「开始」", math.floor(pct)))
			end) == true
		end)
		if not okB then warn("[全面大战场] 烘焙地形出错：" .. tostring(err)) end
		if okB and done then
			say("全面大战场：地形烘焙完了——现在按 ⌘S（Ctrl+S）保存，然后再点「开始」", Color3.fromRGB(140, 230, 150))
			task.delay(45, function() if gui then pcall(function() gui:Destroy() end) end end)
		else
			say("全面大战场：地形没烘完（看 Output）——不要保存，重新打开地点再插入一次更新包", Color3.fromRGB(255, 120, 110))
			task.delay(30, function() if gui then pcall(function() gui:Destroy() end) end end)
		end
	end)
	-- 12-01 夜（阿哈加尔第三版）：远处地形的光滑网格（models/terrain/dune_arrakis.glb，零件 P_dune__…）、交战区的大石头
	--   （models/rocks/rocks.glb，零件 P_rk…）要在 Studio 里「导入 3D」各导一次——没导入的在 Output 里说一声、画面上方挂一行字
	--   （没导入也能玩：远处地形用零件拼、有棱角，石头用圆球代替）
	task.delay(6, function()
		local okR, running = pcall(function() return game:GetService("RunService"):IsRunning() end)
		if okR and running then return end
		-- 第一百包：《赤桥雪谷》的地点文件（Workspace 属性 MapName = vermilion）看的是它自己的六个模型文件
		local vp = false
		pcall(function() vp = workspace:GetAttribute("MapName") == "vermilion" end)
		if vp then
			local FILES = {
				{ "^B_vpt__", "镇上的房子 vermilion_town.glb" }, { "^B_vps__", "桥、采石场、农庄、掩体、车场 vermilion_sites.glb" },
				{ "^N_vp[slmpue]%d", "树、灌木、岩石、电线杆的原型 vermilion_flora.glb" }, { "^P_vpf__", "远景的林子 vermilion_forest.glb" },
				{ "^P_vpm__", "四周的雪山 vermilion_far.glb" }, { "^N_vpsat", "小地图 vermilion_map.glb" },
			}
			-- 12-19 晚：地点文件拿 codex 的 Roblox 工程当底（Workspace 属性 VpCodex）——房子、树、雪山都是 codex 的，不用导入；
			--   只有小地图用的那张地表图要导（一个小文件，16 张图；不导小地图也能用，只是没有那张图）
			local codexMap = false
			pcall(function() codexMap = workspace:GetAttribute("VpCodex") == true end)
			if codexMap then FILES = { { "^N_vpsat", "小地图用的地表图 vermilion_map.glb（只这一个；别的模型不用导，这张图上的房子、树、雪山是 codex 的）" } } end
			local have = {}
			for _, root in ipairs({ workspace, ctx.RS, ctx.SS }) do
				for _, d in ipairs(root:GetDescendants()) do
					if d:IsA("MeshPart") then
						for i, f in ipairs(FILES) do
							if not have[i] and string.match(d.Name, f[1]) then have[i] = true end
						end
					end
				end
			end
			local miss = {}
			for i, f in ipairs(FILES) do if not have[i] then table.insert(miss, f[2]) end end
			if #miss == 0 then
				print(codexMap and "[全面大战场] 《赤桥雪谷》（codex 的地图）：小地图的地表图导入了" or "[全面大战场] 《赤桥雪谷》的六个模型文件都导入了")
				return
			end
			warn("[全面大战场] 《赤桥雪谷》还没导入：" .. table.concat(miss, "；") .. "。首页「导入 3D」选 models/vermilion/ 下的文件、点导入（导进 Workspace 就行，位置大小不用管），然后保存")
			pcall(function()
				local gui = Instance.new("ScreenGui")
				gui.Name = "TotalWarImportHint"
				gui.DisplayOrder = 999
				local label = Instance.new("TextLabel")
				label.AnchorPoint = Vector2.new(0.5, 0)
				label.Position = UDim2.new(0.5, 0, 0, 76)
				label.Size = UDim2.fromOffset(860, 30 + 22 * #miss)
				label.BackgroundColor3 = Color3.fromRGB(20, 22, 26)
				label.BackgroundTransparency = 0.15
				label.TextColor3 = Color3.fromRGB(255, 214, 120)
				label.Font = Enum.Font.GothamMedium
				label.TextSize = 15
				label.TextWrapped = true
				label.Text = "全面大战场 · 赤桥雪谷：还没「导入 3D」——" .. table.concat(miss, "；")
				label.Parent = gui
				gui.Parent = game:GetService("CoreGui")
				task.delay(90, function() pcall(function() gui:Destroy() end) end)
			end)
			return
		end
		-- 第一百零二包：《雾冠河谷》的地点文件（MapName = mistfall）——整张图是 codex 摆的零件加烘好的地形，没有要导入的模型
		local mf = false
		pcall(function() mf = workspace:GetAttribute("MapName") == "mistfall" end)
		if mf then
			local okC, codexMap = pcall(function() return workspace:GetAttribute("MfCodex") == true and workspace:FindFirstChild("Rainforest") ~= nil end)
			if okC and codexMap then
				print("[全面大战场] 《雾冠河谷》：雨林、瀑布、地形都在这个地点文件里，不用导入模型")
			else
				warn("[全面大战场] 《雾冠河谷》：这个地点文件里没有 codex 的雨林（Workspace.Rainforest）——能玩，但只看得到地形和代替用的石头、树干。请用 TotalBattlefield_Mistfall.rbxl 这个文件")
			end
			return
		end
		local haveDune, haveRock = false, false
		for _, root in ipairs({ workspace, ctx.RS, ctx.SS }) do
			for _, d in ipairs(root:GetDescendants()) do
				if d:IsA("MeshPart") then
					if string.sub(d.Name, 1, 8) == "P_dune__" then haveDune = true
					elseif string.sub(d.Name, 1, 4) == "P_rk" then haveRock = true end
				end
			end
			if haveDune and haveRock then break end
		end
		local miss = {}
		if not haveDune then table.insert(miss, "远处地形的光滑网格 models/terrain/dune_arrakis.glb（不导的话远处是零件拼的，有棱角）") end
		if not haveRock then table.insert(miss, "交战区的大石头 models/rocks/rocks.glb（不导的话用圆球代替）") end
		if #miss == 0 then
			print("[全面大战场] 远处地形的光滑网格、大石头的模型都导入了")
			return
		end
		warn("[全面大战场] 还没导入：" .. table.concat(miss, "；") .. "。首页「导入 3D」选文件、点导入（导进 Workspace 就行，位置大小不用管），然后保存")
		pcall(function()
			local gui = Instance.new("ScreenGui")
			gui.Name = "TotalWarImportHint"
			gui.DisplayOrder = 999
			local label = Instance.new("TextLabel")
			label.AnchorPoint = Vector2.new(0.5, 0)
			label.Position = UDim2.new(0.5, 0, 0, 76)
			label.Size = UDim2.fromOffset(860, 30 + 22 * #miss)
			label.BackgroundColor3 = Color3.fromRGB(20, 22, 26)
			label.BackgroundTransparency = 0.15
			label.TextColor3 = Color3.fromRGB(255, 214, 120)
			label.Font = Enum.Font.GothamMedium
			label.TextSize = 15
			label.TextWrapped = true
			label.Text = "全面大战场：还没「导入 3D」——" .. table.concat(miss, "；")
			label.Parent = gui
			gui.Parent = game:GetService("CoreGui")
			task.delay(90, function() pcall(function() gui:Destroy() end) end)
		end)
	end)
	if (ctx.ver or 1) < 2 then
		task.delay(1, fix)
		warn("[全面大战场] 插件是旧版本：请在资源管理器 Workspace 里右键「全面大战场插件_右键存成本地插件」→「Save as Local Plugin…」覆盖旧插件，"
			.. "再把它删掉、保存。不换的话下次打开地点，旧插件又会把雪山的网格精度改回 Performance（山又变成一块块棱角）")
	else
		fix()
	end
end
