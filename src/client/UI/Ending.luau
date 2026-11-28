-- エンディング。画面を暗くして文章 → 記録 → おしまい →「続ける」の順に出す。
-- 「続ける」で元の画面に戻り、空に花火を上げる。サーバーがエンディングを取り消したら途中でやめる
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local GuiService = game:GetService("GuiService")

local U = require(script.Parent)
local RPG = ReplicatedStorage:WaitForChild("RPG")
local Config = require(RPG:WaitForChild("Config"))
local StoryText = require(RPG:WaitForChild("Data"):WaitForChild("Story"))
local Remotes = RPG:WaitForChild("Remotes")
local EndingRemote = Remotes:WaitForChild("Ending")
local EndingDone = Remotes:WaitForChild("EndingDone")
local player = Players.LocalPlayer

local Ending = {}

-- カメラの正面、少し上の空に花火を上げる（どこを向いていても見えるように）
local function fireworks()
	local cam = workspace.CurrentCamera.CFrame
	local ahead = Vector3.new(cam.LookVector.X, 0, cam.LookVector.Z)
	ahead = ahead.Magnitude > 0.01 and ahead.Unit or Vector3.new(0, 0, -1)
	local center = cam.Position + ahead * 70
	local holder = Instance.new("Part")
	holder.Name = "Fireworks"
	holder.Anchored = true
	holder.CanCollide = false
	holder.CanQuery = false
	holder.Transparency = 1
	holder.Size = Vector3.new(1, 1, 1)
	holder.Position = Vector3.new(center.X, 24, center.Z)
	holder.Parent = workspace
	local colors = {
		Color3.fromRGB(255, 90, 90),
		Color3.fromRGB(255, 220, 90),
		Color3.fromRGB(110, 200, 255),
		Color3.fromRGB(150, 255, 140),
	}
	task.spawn(function()
		for i = 1, 10 do
			local att = Instance.new("Attachment")
			att.Position = Vector3.new(math.random(-25, 25), math.random(-5, 10), math.random(-10, 10))
			att.Parent = holder
			local p = Instance.new("ParticleEmitter")
			p.Color = ColorSequence.new(colors[(i - 1) % #colors + 1])
			p.LightEmission = 1
			p.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.8), NumberSequenceKeypoint.new(1, 0) })
			p.Lifetime = NumberRange.new(1.2, 1.8)
			p.Speed = NumberRange.new(18, 26)
			p.SpreadAngle = Vector2.new(180, 180)
			p.Drag = 2
			p.Acceleration = Vector3.new(0, -8, 0)
			p.Rate = 0
			p.Parent = att
			p:Emit(60)
			task.wait(0.6)
		end
		task.wait(3)
		holder:Destroy()
	end)
end

local function play(stats)
	local Kit = U.Kit
	local gui = U.Screen.gui
	local E = Config.Ending
	-- サーバーがエンディングを取り消したら（デバッグでフェーズを切り替えたときなど）、始めない
	if not player:GetAttribute("InEnding") then
		return
	end
	-- 小さい画面では文字を小さくする（元の画面を隠す前に大きさを測る）
	local small = gui.AbsoluteSize.Y < 500
	-- 元の画面とタッチ操作を隠す
	gui.Enabled = false
	Kit.setChatVisible(false)
	GuiService.TouchControlsEnabled = false

	local eg = Kit.make("ScreenGui", {
		Name = "Ending",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 10,
		ClipToDeviceSafeArea = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	}, player.PlayerGui)
	local bg = Kit.make("Frame", {
		Name = "Black",
		Size = UDim2.new(1, 600, 1, 600),
		Position = UDim2.fromOffset(-300, -300),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
	}, eg)
	-- 文章は画面の中央に縦に並べる
	local lineSize = small and 20 or 30
	local body = Kit.make("Frame", {
		Name = "Body",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(1, -32, 1, -32),
		BackgroundTransparency = 1,
	}, eg)
	Kit.make("UIListLayout", {
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		Padding = UDim.new(0, small and 4 or 10),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, body)

	local function abort()
		gui.Enabled = true
		Kit.setChatVisible(true)
		GuiService.TouchControlsEnabled = true
		eg:Destroy()
	end
	-- t 秒待つ。途中でエンディングが取り消されたら true を返す
	local function waitOrCancel(t)
		local t0 = os.clock()
		while os.clock() - t0 < t do
			if not player:GetAttribute("InEnding") then
				return true
			end
			task.wait(0.1)
		end
		return false
	end

	local order = 0
	local function addLine(textValue, size, color)
		order += 1
		local t = Kit.make("TextLabel", {
			LayoutOrder = order,
			Size = UDim2.new(1, 0, 0, size + 8),
			BackgroundTransparency = 1,
			Font = Kit.FONT,
			TextSize = size,
			TextColor3 = color or Kit.WHITE,
			Text = textValue,
			TextTransparency = 1,
			TextWrapped = true,
		}, body)
		TweenService:Create(t, TweenInfo.new(1), { TextTransparency = 0 }):Play()
		return t
	end

	TweenService:Create(bg, TweenInfo.new(E.FadeTime), { BackgroundTransparency = 0 }):Play()
	if waitOrCancel(E.FadeTime + 0.5) then
		return abort()
	end
	for _, line in ipairs(StoryText.EndingLines) do
		addLine(line, lineSize)
		if waitOrCancel(line == "" and E.LineInterval / 2 or E.LineInterval) then
			return abort()
		end
	end
	if waitOrCancel(E.LineInterval / 2) then
		return abort()
	end
	addLine("", small and 2 or 10) -- 物語と記録のあいだを少しあける
	addLine(
		("Lv %d　　倒した魔物 %d 匹　　所持金 %d G"):format(
			stats.level or 0,
			stats.kills or 0,
			stats.gold or 0
		),
		small and 16 or 22,
		Kit.GOLD
	)
	if waitOrCancel(E.LineInterval) then
		return abort()
	end
	addLine("〜 おしまい 〜", small and 28 or 44)
	addLine("Thank you for playing!", small and 16 or 22, Color3.fromRGB(190, 190, 220))
	if waitOrCancel(E.LineInterval) then
		return abort()
	end

	order += 1
	local btn = Kit.make("TextButton", {
		Name = "Continue",
		LayoutOrder = order,
		Size = UDim2.fromOffset(220, 48),
		BackgroundColor3 = Color3.fromRGB(35, 35, 70),
		Font = Kit.FONT,
		TextSize = 24,
		TextColor3 = Kit.WHITE,
		Text = "続ける",
		AutoButtonColor = true,
	}, body)
	Kit.make("UICorner", { CornerRadius = UDim.new(0, 8) }, btn)
	Kit.make("UIStroke", { Color = Kit.WHITE, Thickness = 2, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, btn)
	eg:SetAttribute("Ready", true) -- 検証用：ボタンまで出た

	local clicked = false
	btn.Activated:Connect(function()
		clicked = true
	end)
	while not clicked do
		if not player:GetAttribute("InEnding") then
			return abort()
		end
		task.wait(0.1)
	end
	btn.Active = false
	for _, d in ipairs(body:GetChildren()) do
		if d:IsA("TextLabel") or d:IsA("TextButton") then
			TweenService:Create(d, TweenInfo.new(0.8), { TextTransparency = 1 }):Play()
		end
	end
	btn.Visible = false
	gui.Enabled = true
	TweenService:Create(bg, TweenInfo.new(1.5), { BackgroundTransparency = 1 }):Play()
	EndingDone:FireServer()
	Kit.setChatVisible(true)
	GuiService.TouchControlsEnabled = true
	fireworks()
	task.wait(1.6)
	eg:Destroy()
	return
end

function Ending.init()
	EndingRemote.OnClientEvent:Connect(function(stats)
		-- 報告の会話を読み終える時間を置いてから始める
		task.delay(Config.Ending.StartDelay, play, stats)
	end)
end

return Ending
