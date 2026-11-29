-- 全面大战场：更新包（ScriptsUpdate.rbxmx）自带的额外步骤——一键换脚本插件换脚本时先跑这个（tools/studio/ScriptsSwapPlugin.lua ③）
--   11-29 第六包（用户「这些低画质山看起来太难受了」「我想要游戏画质更高」）：上一版插件把导入的山体、树、房子的网格精度改成了 Performance
--   （Roblox 这一档为了帧数会牺牲外观，山成了一块块棱角）。这里改回来：谷外的雪山 Precise、岩石扫描山和房子、树 Automatic。
--   旧插件（没有 ver 号）换完脚本还会再跑一遍它自己的「改成 Performance」，所以这里等一秒再改；
--   以后每次打开地点旧插件还会改回去——Output 里提醒换插件（Workspace 里「全面大战场插件_右键存成本地插件」右键存成本地插件、覆盖旧的）
return function(ctx)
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
	if (ctx.ver or 1) < 2 then
		task.delay(1, fix)
		warn("[全面大战场] 插件是旧版本：请在资源管理器 Workspace 里右键「全面大战场插件_右键存成本地插件」→「Save as Local Plugin…」覆盖旧插件，"
			.. "再把它删掉、保存。不换的话下次打开地点，旧插件又会把雪山的网格精度改回 Performance（山又变成一块块棱角）")
	else
		fix()
	end
end
