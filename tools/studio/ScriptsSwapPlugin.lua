-- 全面大战场：一键换脚本 + 导入模型优化插件（用户 11-29「我按command加9没出来」「window里面找到command bar点了也出不来」——命令栏打不开时用它）
--   装法：在 Studio 里新建一个 Script（资源管理器 ServerStorage 旁边的「+」→ Script），把这整段贴进去，
--         在资源管理器里右键这个 Script →「Save as Local Plugin…」（存成本地插件）。存好那一下插件就跑一次。
--         11-29 起 ScriptsUpdate.rbxmx 里带着这个插件（Workspace 里的「全面大战场插件_右键存成本地插件」）：右键它存成本地插件、覆盖旧的，再把它删掉
--   作用：
--   ① 换脚本：在编辑状态下，地点里有 ScriptsUpdate 文件夹（插在 ServerStorage、ServerScriptService、Workspace 都行）就把里面的脚本换上去——
--      同名的旧脚本删掉、新的放到原来的位置（ReplicatedStorage、ServerScriptService、StarterPlayerScripts），导入的模型、地图不动，
--      ScriptsUpdate 文件夹自己删掉，Output 里写「脚本换好了：… 项」。之后记得保存。
--   ② 导入模型优化（用户 11-29「导入建模后游戏里卡的要死」「目前游戏地图不是很精细反而特别卡」，照 Roblox 官方的优化建议）：
--      · 山体（P_）、树木石头（N_）、房子（B_）的网格：RenderFidelity 改成 Performance（远处自动减面；游戏脚本改不了这一项，只能在 Studio 里改）
--      · 冬季树包的叶片（N_wt / N_ws）：SurfaceAppearance.AlphaMode 改成 Transparency、零件 Transparency = 0（镂空；原来导成实心的深色卡片）
--      插件装着时每次打开地点、每次导入新模型都会自动做一遍；Output 里写「导入模型优化：… 块」
--   ③ ScriptsUpdate 里带了 PluginTasks（ModuleScript）的话照着它多做几件事（以后的更新不用再换插件）
--   插件一直留着就行：以后每次「Insert from File…」插入新的 ScriptsUpdate.rbxmx，它会自动换好（不用再找命令栏）。
--   不想要了：Plugins 标签 →「Plugins Folder」打开插件文件夹，删掉这个插件的文件。
local RunService = game:GetService("RunService")
if not RunService:IsEdit() then return end   -- 测试运行中不动（那时候改的东西停下来就没了）

local SSS = game:GetService("ServerScriptService")
local SS = game:GetService("ServerStorage")
local RS = game:GetService("ReplicatedStorage")

-- ② 导入模型优化
local function optimizeImports(quiet)
	local nFid, nAlpha = 0, 0
	for _, root in ipairs({ workspace, RS, SS }) do
		for _, d in ipairs(root:GetDescendants()) do
			if d:IsA("MeshPart") then
				local nm = d.Name
				if string.match(nm, "^[PNB]_[%w_]-__") then
					local ok, cur = pcall(function() return d.RenderFidelity end)
					if ok and cur ~= Enum.RenderFidelity.Performance then
						if pcall(function() d.RenderFidelity = Enum.RenderFidelity.Performance end) then nFid += 1 end
					end
				end
				if string.match(nm, "^N_w[ts]%d+__") then   -- 冬季树、灌木的叶片卡片
					local sa = d:FindFirstChildOfClass("SurfaceAppearance")
					if sa and sa.AlphaMode ~= Enum.AlphaMode.Transparency then
						if pcall(function() sa.AlphaMode = Enum.AlphaMode.Transparency end) then nAlpha += 1 end
					end
					if d.Transparency ~= 0 then d.Transparency = 0 end
				end
			end
		end
	end
	if nFid + nAlpha > 0 then
		pcall(function() game:GetService("ChangeHistoryService"):SetWaypoint("ImportOptimize") end)
		print("[全面大战场] 导入模型优化：" .. nFid .. " 块网格改成 Performance（远处自动减面），" .. nAlpha .. " 块叶片改成镂空。记得保存（⌘S / Ctrl+S）")
	elseif not quiet then
		print("[全面大战场] 导入模型优化：都已经是优化过的了")
	end
end

-- ① 换脚本
local function apply()
	local u = SSS:FindFirstChild("ScriptsUpdate") or SS:FindFirstChild("ScriptsUpdate") or workspace:FindFirstChild("ScriptsUpdate")
	if not u then return end
	u.Parent = SS   -- 先挪出 ServerScriptService（放在那里的服务器脚本会跟着运行）
	for _, c in ipairs(SSS:GetChildren()) do
		if c.Name == "ScriptsUpdate" then c:Destroy() end   -- 以前多插的几份
	end
	-- ③ 更新包自带的额外步骤
	local tasks = u:FindFirstChild("PluginTasks")
	if tasks and tasks:IsA("ModuleScript") then
		local ok, err = pcall(function() local fn = require(tasks) if type(fn) == "function" then fn({ SS = SS, SSS = SSS, RS = RS }) end end)
		if not ok then warn("[全面大战场] 更新包的额外步骤出错：" .. tostring(err)) end
	end
	local to = {
		ReplicatedStorage = RS,
		ServerScriptService = SSS,
		StarterPlayerScripts = game:GetService("StarterPlayer"):FindFirstChildOfClass("StarterPlayerScripts"),
	}
	local n = 0
	for k, svc in pairs(to) do
		local f = u:FindFirstChild(k)
		if f and svc then
			for _, c in ipairs(f:GetChildren()) do
				local old = svc:FindFirstChild(c.Name)
				if old then old:Destroy() end
				c.Parent = svc
				n += 1
			end
		end
	end
	u:Destroy()
	pcall(function() game:GetService("ChangeHistoryService"):SetWaypoint("ScriptsUpdate") end)
	print("[全面大战场] 脚本换好了：" .. n .. " 项（导入的模型、地图都没动），记得保存（⌘S / Ctrl+S）")
	optimizeImports(true)
end

apply()
task.defer(function() optimizeImports(true) end)
-- 以后插入新的 ScriptsUpdate.rbxmx：插进来半秒后自动换；导入了新模型（Workspace 里多了东西）：两秒后优化一遍
local pending = false
for _, root in ipairs({ SSS, SS, workspace }) do
	root.ChildAdded:Connect(function(c)
		if c.Name == "ScriptsUpdate" then
			task.delay(0.5, apply)
		elseif root == workspace and (c:IsA("Model") or c:IsA("MeshPart")) and not pending then
			pending = true
			task.delay(2, function()
				pending = false
				optimizeImports(true)
			end)
		end
	end)
end
