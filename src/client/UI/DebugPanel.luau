-- デバッグ：フェーズを選んで途中から始める・ステータスを操作する（Studio のみ）
-- サーバーが RPG の属性 DebugEnabled を true にしたときだけ、画面右端に「フェーズ」ボタンを出す
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GuiService = game:GetService("GuiService")

local U = require(script.Parent)
local RPG = ReplicatedStorage:WaitForChild("RPG")
local DebugData = require(RPG:WaitForChild("Data"):WaitForChild("Debug"))
local Remotes = RPG:WaitForChild("Remotes")
local DebugJump = Remotes:WaitForChild("DebugJump")
local DebugAction = Remotes:WaitForChild("DebugAction")
local player = Players.LocalPlayer

local DebugPanel = {}
DebugPanel.refresh = function() end -- init で中身が入る（Layout が配置を変えた後に呼ぶ）

-- 一覧は2列：左がフェーズ、右が「強さ」（テスト用のステータス操作）。入りきらない列はスクロールする
local PANEL_W = 560
local ROW = 44
local button, panel, phaseList

local function refreshButtons()
	for _, b in ipairs(phaseList:GetChildren()) do
		if b:IsA("TextButton") then
			local current = player:GetAttribute("DebugPhase") == b.Name
			b.BackgroundColor3 = current and Color3.fromRGB(70, 70, 130) or Color3.fromRGB(35, 35, 70)
		end
	end
end

-- 戦闘中は隠す。一覧の高さは画面に収まるようにする（入りきらなければスクロール）
local function refresh()
	local gui = U.Screen.gui
	local battle = U.BattleScreen.frame
	local enabled = RPG:GetAttribute("DebugEnabled") == true
	-- ボタンの位置：小さい画面では右上（1行バーの下、「メニュー」ボタンの左）。お知らせは画面下から伸びるので重ならない。
	-- それ以外の画面では右端の中ほど
	if U.Screen.compact then
		local barScale = U.Hud.strip:FindFirstChildOfClass("UIScale")
		local y = 8 + U.Hud.BAR_H * (barScale and barScale.Scale or 1) + 4
		button.AnchorPoint = Vector2.new(1, 0)
		button.Position = UDim2.new(1, -8 - 96 - 6, 0, y) -- 「メニュー」ボタンの左（同じ高さ。下に置くと長いお知らせに重なる）
	else
		button.AnchorPoint = Vector2.new(1, 0.5)
		button.Position = UDim2.new(1, -8, 0.5, 0)
	end
	-- 会話中も隠す（小さい画面では会話窓と重なる。会話中に飛ぶ必要もない）
	button.Visible = enabled
		and not battle.Visible
		and not panel.Visible
		and not U.MessageWindow.frame.Visible
		and not U.MenuScreen.frame.Visible
		and not (U.Screen.compact and U.Shop.frame.Visible) -- 小さい画面ではお店の画面と重なる
	if not enabled or battle.Visible then
		panel.Visible = false
	end
	local listH = math.max(#DebugData.Phases, #DebugData.Actions) * ROW
	local maxH = math.max(120, gui.AbsoluteSize.Y - 16)
	local maxW = math.max(300, gui.AbsoluteSize.X - 16)
	panel.Size = UDim2.fromOffset(math.min(PANEL_W, maxW), math.min(16 + 44 + listH, maxH))
	-- スマホのスティックとジャンプボタンが一覧に重なるので、開いている間は隠す
	if not battle.Visible and gui.Enabled then -- 戦闘中とエンディング中は、それぞれの処理に任せる
		GuiService.TouchControlsEnabled = not panel.Visible
	end
end

function DebugPanel.init()
	local Kit = U.Kit
	local gui = U.Screen.gui
	button = Kit.make("TextButton", {
		Name = "DebugButton",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -8, 0.5, 0),
		Size = UDim2.fromOffset(96, 40),
		BackgroundColor3 = Color3.fromRGB(90, 40, 40),
		Font = Kit.FONT,
		TextSize = 18,
		TextColor3 = Kit.WHITE,
		Text = "フェーズ",
		Visible = false,
		ZIndex = 30,
	}, gui)
	Kit.make("UICorner", { CornerRadius = UDim.new(0, 8) }, button)
	Kit.make("UIStroke", { Color = Kit.WHITE, Thickness = 2, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, button)

	panel = Kit.window({
		Name = "DebugPanel",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -8, 0.5, 0),
		Size = UDim2.fromOffset(PANEL_W, 200),
		Visible = false,
		ZIndex = 40,
	}, gui)
	local closeBtn = Kit.make("TextButton", {
		Name = "Close",
		Size = UDim2.fromOffset(40, 40),
		Position = UDim2.new(1, -40, 0, 0),
		BackgroundTransparency = 1,
		Font = Kit.FONT,
		TextSize = 26,
		TextColor3 = Kit.WHITE,
		Text = "×",
		ZIndex = 40,
	}, panel)

	local function column(name, title, x, width)
		Kit.text({
			Name = name .. "Title",
			Size = UDim2.new(width, -48 * x, 0, 40),
			Position = UDim2.fromScale(x, 0),
			Text = title,
			TextSize = 18,
			TextColor3 = Kit.GOLD,
			ZIndex = 40,
		}, panel)
		local list = Kit.make("ScrollingFrame", {
			Name = name,
			Size = UDim2.new(width, -6, 1, -44),
			Position = UDim2.new(x, x > 0 and 6 or 0, 0, 44),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ScrollBarThickness = 6,
			CanvasSize = UDim2.new(),
			AutomaticCanvasSize = Enum.AutomaticSize.Y,
			ZIndex = 40,
		}, panel)
		Kit.make("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, list)
		return list
	end
	phaseList = column("List", "どこから始める？", 0, 0.6)
	local actionList = column("Actions", "強さ", 0.6, 0.4)

	local function listButton(parent, order, name, label, color)
		local b = Kit.make("TextButton", {
			Name = name,
			LayoutOrder = order,
			Size = UDim2.new(1, -8, 0, ROW - 4),
			BackgroundColor3 = color,
			Font = Kit.FONT,
			TextSize = 18,
			TextColor3 = Kit.WHITE,
			Text = "  " .. label,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
			AutoButtonColor = true,
			ZIndex = 40,
		}, parent)
		Kit.make("UICorner", { CornerRadius = UDim.new(0, 6) }, b)
		return b
	end
	for i, ph in ipairs(DebugData.Phases) do
		listButton(phaseList, i, ph.Id, ph.Name, Color3.fromRGB(35, 35, 70)).Activated:Connect(function()
			panel.Visible = false
			DebugJump:FireServer(ph.Id)
		end)
	end
	for i, act in ipairs(DebugData.Actions) do
		local b = listButton(actionList, i, act.Id, act.Name, Color3.fromRGB(70, 50, 30))
		b.Activated:Connect(function()
			DebugAction:FireServer(act.Id) -- 続けて押せるよう、一覧は閉じない
		end)
		if act.Id == "boost" then
			-- 最強モードの間は「最強をやめる」と出す
			local function relabel()
				b.Text = "  " .. (player:GetAttribute("DebugBoost") and "最強をやめる" or act.Name)
			end
			player:GetAttributeChangedSignal("DebugBoost"):Connect(relabel)
			relabel()
		end
	end
	player:GetAttributeChangedSignal("DebugPhase"):Connect(refreshButtons)

	button.Activated:Connect(function()
		refreshButtons()
		panel.Visible = true
		refresh()
	end)
	closeBtn.Activated:Connect(function()
		panel.Visible = false
		refresh()
	end)
	RPG:GetAttributeChangedSignal("DebugEnabled"):Connect(refresh)
	U.BattleScreen.frame:GetPropertyChangedSignal("Visible"):Connect(refresh)
	panel:GetPropertyChangedSignal("Visible"):Connect(refresh)
	U.MessageWindow.frame:GetPropertyChangedSignal("Visible"):Connect(refresh)
	U.Shop.frame:GetPropertyChangedSignal("Visible"):Connect(refresh)
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(refresh)
	DebugPanel.refresh = refresh
	refresh()
end

return DebugPanel
