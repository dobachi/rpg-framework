-- 会話窓（イベントの文章と選択肢）。サーバーの EventMessage を出し、送る・選ぶを EventReply で返す。
--   送る: 会話窓をタップ・クリック、または E・Enter
--   選ぶ: 選択肢のボタン、または ↑↓ で選んで E・Enter（数字キー 1〜9 でも選べる）
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local ProximityPromptService = game:GetService("ProximityPromptService")
local TweenService = game:GetService("TweenService")

local U = require(script.Parent)
local RPG = ReplicatedStorage:WaitForChild("RPG")
local Config = require(RPG:WaitForChild("Config"))
local Remotes = RPG:WaitForChild("Remotes")
local EventMessage = Remotes:WaitForChild("EventMessage")
local EventReply = Remotes:WaitForChild("EventReply")

local MessageWindow = {}
MessageWindow.frame = nil :: any -- 会話窓（init で作る）

local nameLabel, body, footer, arrow, choiceRow
local current = nil -- 返事を待っているメッセージ { seq, kind, choices }
local shownAt = 0
local selected = 1
local buttons = {}

local SELECTED = Color3.fromRGB(70, 70, 140)
local NORMAL = Color3.fromRGB(35, 35, 70)

local function highlight()
	for i, b in ipairs(buttons) do
		b.BackgroundColor3 = (i == selected) and SELECTED or NORMAL
	end
end

local function clearChoices()
	for _, b in ipairs(buttons) do
		b:Destroy()
	end
	buttons = {}
	choiceRow.Visible = false
end

-- 返事を送る（送る: choice は nil、選ぶ: 番号）
function MessageWindow.reply(choice)
	local msg = current
	if not msg or os.clock() - shownAt < Config.Event.MinShowTime then
		return false
	end
	if msg.kind == "choice" and (typeof(choice) ~= "number" or choice < 1 or choice > #msg.choices) then
		return false
	end
	current = nil
	arrow.Visible = false
	clearChoices()
	EventReply:FireServer(msg.seq, msg.kind == "choice" and choice or nil)
	return true
end

-- いまの様子（検証用）
function MessageWindow.state()
	local win = MessageWindow.frame
	return {
		visible = win.Visible,
		speaker = nameLabel.Visible and nameLabel.Text or "",
		text = body.Text,
		kind = current and current.kind or "",
		choices = #buttons,
		waiting = current ~= nil,
		seq = current and current.seq or 0,
	}
end

local function hide()
	current = nil
	clearChoices()
	MessageWindow.frame.Visible = false
	ProximityPromptService.Enabled = true
end

local function show(msg)
	if msg.kind == "close" then
		hide()
		return
	end
	local compact = U.Screen.compact
	body.TextSize = compact and 20 or 24
	nameLabel.TextSize = compact and 18 or 20
	if msg.kind == "text" then
		nameLabel.Text = msg.speaker or ""
		nameLabel.Visible = msg.speaker ~= nil
		body.Text = msg.text or ""
		clearChoices()
		arrow.Visible = true
	elseif msg.kind == "choice" then
		-- 直前の文章はそのまま残し、下に選択肢のボタンを並べる
		clearChoices()
		arrow.Visible = false
		choiceRow.Visible = true
		for i, label in ipairs(msg.choices) do
			local b = U.Kit.make("TextButton", {
				Name = "Choice" .. i,
				LayoutOrder = i,
				Size = UDim2.fromOffset(compact and 130 or 160, 44),
				BackgroundColor3 = NORMAL,
				Font = U.Kit.FONT,
				TextSize = compact and 18 or 22,
				TextColor3 = U.Kit.WHITE,
				Text = label,
				AutoButtonColor = true,
				ZIndex = 48,
			}, choiceRow)
			U.Kit.make("UICorner", { CornerRadius = UDim.new(0, 6) }, b)
			U.Kit.make(
				"UIStroke",
				{ Color = U.Kit.WHITE, Thickness = 2, ApplyStrokeMode = Enum.ApplyStrokeMode.Border },
				b
			)
			b.Activated:Connect(function()
				MessageWindow.reply(i)
			end)
			table.insert(buttons, b)
		end
		selected = 1
		highlight()
	end
	current = msg
	shownAt = os.clock()
	-- お知らせは会話窓と同じ場所に出るので隠す。話しかける表示（E）も会話中は消す
	U.Notice.frame.Visible = false
	ProximityPromptService.Enabled = false
	MessageWindow.frame.Visible = true
end

function MessageWindow.init()
	local Kit = U.Kit
	local win = Kit.window({
		Name = "Talk",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -16),
		Size = UDim2.new(1, -32, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		Visible = false,
		ZIndex = 46,
	}, U.Screen.gui)
	MessageWindow.frame = win
	Kit.make("UISizeConstraint", { MaxSize = Vector2.new(720, math.huge) }, win)
	-- 会話窓のどこを押しても送れるように、透明なボタンを敷く（選択肢のボタンはその上）
	local advance = Kit.make("TextButton", {
		Name = "Advance",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = "",
		ZIndex = 46,
	}, win)
	advance.Activated:Connect(function()
		if current and current.kind == "text" then
			MessageWindow.reply(nil)
		end
	end)
	local content = Kit.make("Frame", {
		Name = "Content",
		Size = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		ZIndex = 47,
	}, win)
	Kit.make("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, content)
	nameLabel = Kit.text({
		Name = "Speaker",
		LayoutOrder = 1,
		Size = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		TextSize = 20,
		TextColor3 = Kit.GOLD,
		Text = "",
		ZIndex = 47,
	}, content)
	-- 日本語は単語の途中で折り返されるので、長いセリフは Data 側で改行を入れる（1行 25 文字まで）
	body = Kit.text({
		Name = "Body",
		LayoutOrder = 2,
		Size = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		TextSize = 24,
		LineHeight = 1.2,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		Text = "",
		ZIndex = 47,
	}, content)
	footer = Kit.make("Frame", {
		Name = "Footer",
		LayoutOrder = 3,
		Size = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		ZIndex = 47,
	}, content)
	arrow = Kit.text({
		Name = "Arrow",
		Size = UDim2.new(1, 0, 0, 18),
		TextSize = 18,
		TextXAlignment = Enum.TextXAlignment.Right,
		Text = "▼",
		ZIndex = 47,
	}, footer)
	-- 送れることがわかるように、▼ を点滅させる
	TweenService:Create(
		arrow,
		TweenInfo.new(0.5, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
		{ TextTransparency = 0.8 }
	):Play()
	choiceRow = Kit.make("Frame", {
		Name = "Choices",
		Size = UDim2.new(1, 0, 0, 44),
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 48,
	}, footer)
	Kit.make("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
		Padding = UDim.new(0, 8),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, choiceRow)

	EventMessage.OnClientEvent:Connect(show)
	UserInputService.InputBegan:Connect(function(input, processed)
		if not current or processed then
			return
		end
		local key = input.KeyCode
		if current.kind == "text" then
			if key == Enum.KeyCode.E or key == Enum.KeyCode.Return or key == Enum.KeyCode.ButtonA then
				MessageWindow.reply(nil)
			end
		elseif current.kind == "choice" then
			if key == Enum.KeyCode.Up or key == Enum.KeyCode.Left then
				selected = math.max(1, selected - 1)
				highlight()
			elseif key == Enum.KeyCode.Down or key == Enum.KeyCode.Right then
				selected = math.min(#buttons, selected + 1)
				highlight()
			elseif key == Enum.KeyCode.E or key == Enum.KeyCode.Return or key == Enum.KeyCode.ButtonA then
				MessageWindow.reply(selected)
			elseif key.Value >= Enum.KeyCode.One.Value and key.Value <= Enum.KeyCode.Nine.Value then
				MessageWindow.reply(key.Value - Enum.KeyCode.Zero.Value)
			end
		end
	end)
end

return MessageWindow
