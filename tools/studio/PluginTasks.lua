-- 全面大战场：更新包（ScriptsUpdate.rbxmx）自带的额外步骤——一键换脚本插件换脚本时先跑这个（tools/studio/ScriptsSwapPlugin.lua ③）
--   11-29 第六包（用户「这些低画质山看起来太难受了」「我想要游戏画质更高」）：上一版插件把导入的山体、树、房子的网格精度改成了 Performance
--   （Roblox 这一档为了帧数会牺牲外观，山成了一块块棱角）。这里改回来：谷外的雪山 Precise、岩石扫描山和房子、树 Automatic。
--   旧插件（没有 ver 号）换完脚本还会再跑一遍它自己的「改成 Performance」，所以这里等一秒再改；
--   以后每次打开地点旧插件还会改回去——Output 里提醒换插件（Workspace 里「全面大战场插件_右键存成本地插件」右键存成本地插件、覆盖旧的）
--   11-29 第八包（用户「然后现在飞机还是会撞空气坠毁 而且飞机还是卡」）：地形没烘焙、或者烘的是旧版本，换完脚本自动烘焙一次雪山图——
--   用户的命令栏打不开，原来写在说明里的 require(…TerrainBake)() 一直跑不了：每次开服服务器都在后台写十几二十分钟地形
--   （Studio 里服务器、客户端在同一台机器上，一直卡；没写到的地方又是一块块平地）。烘好按 ⌘S 存档，之后开服不再写地形
return function(ctx)
	-- 11-29 B 第九包（用户「能不能不做流式优化」）：关掉流式加载。游戏脚本改不了 Workspace.StreamingEnabled，插件在编辑状态下能改；
	--   改不动（Studio 不让）就在 Output 里提示手动去掉勾
	do
		local okR, running = pcall(function() return game:GetService("RunService"):IsRunning() end)
		local on = false
		pcall(function() on = workspace.StreamingEnabled == true end)
		if on and not (okR and running) then
			pcall(function() workspace.StreamingEnabled = false end)
			local still = true
			pcall(function() still = workspace.StreamingEnabled == true end)
			if still then
				warn("[全面大战场] 流式加载没关掉：资源管理器里点 Workspace，属性面板里把 StreamingEnabled 的勾去掉，再保存（⌘S / Ctrl+S）")
			else
				pcall(function() game:GetService("ChangeHistoryService"):SetWaypoint("StreamingOff") end)
				print("[全面大战场] 更新包：流式加载关掉了（Workspace.StreamingEnabled）。记得保存（⌘S / Ctrl+S）")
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
			print("[全面大战场] 更新包：" .. n .. " 块网格精度改好了（谷外雪山 Precise，别的 Automatic）。记得保存（⌘S / Ctrl+S）")
		end
	end
	-- 地形自动烘焙：等插件把新脚本换上去（PluginTasks 在换之前跑）再开始；游戏在跑、没有烘焙脚本、已经烘好了这一版的都不动
	task.delay(3, function()
		local okR, running = pcall(function() return game:GetService("RunService"):IsRunning() end)
		if okR and running then return end
		local main = ctx.SSS:FindFirstChild("Main")
		local tb = main and main:FindFirstChild("TerrainBake")
		local ms = ctx.RS:FindFirstChild("MapHoggar")
		if not (tb and tb:IsA("ModuleScript") and ms and ms:IsA("ModuleScript")) then return end
		local okV, ver = pcall(function() return require(ms).TERRAIN_VER end)
		if not okV or not ver then return end
		local cur = nil
		pcall(function() cur = workspace.Terrain:GetAttribute("Baked") end)
		if cur == "hoggar|" .. tostring(ver) then
			print("[全面大战场] 地形已经烘焙好了（" .. tostring(cur) .. "）")
			return
		end
		warn("[全面大战场] 地形" .. (cur and ("烘的是旧版本（" .. tostring(cur) .. "）") or "还没烘焙") .. "：现在自动烘焙阿哈加尔图（" .. tostring(ver)
			.. "）。要几分钟，这期间 Studio 会有点卡，Output 每 5 秒报一次进度；出现「烘焙完了」以后按 ⌘S 保存——之后开服不再在后台写地形")
		local okB, err = pcall(function() require(tb)("hoggar") end)
		if not okB then warn("[全面大战场] 烘焙地形出错：" .. tostring(err)) end
	end)
	if (ctx.ver or 1) < 2 then
		task.delay(1, fix)
		warn("[全面大战场] 插件是旧版本：请在资源管理器 Workspace 里右键「全面大战场插件_右键存成本地插件」→「Save as Local Plugin…」覆盖旧插件，"
			.. "再把它删掉、保存。不换的话下次打开地点，旧插件又会把雪山的网格精度改回 Performance（山又变成一块块棱角）")
	else
		fix()
	end
end
