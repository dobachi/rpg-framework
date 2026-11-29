-- 画面サイズに合わせた配置と、場面ごとのウィンドウの出し分け
--   通常配置: PC・タブレット向け（ウィンドウは元の大きさ）
--   コンパクト配置: 高さ 560 未満または幅 1000 未満の画面（スマホ・小さいウィンドウ）
--     HUD・クエスト・敵・お知らせ・お店を縮小し、戦闘コマンドは指で押せる大きさのまま2列に並べる
local U = require(script.Parent)

local Layout = {}

local MARGIN = 8
local CMD_W = 320
local CMD_ROW_H = 44
local CMD_H = 16 + CMD_ROW_H * 3 + 4 * 2 -- 上下の余白 + 3行 + 行間

local scales = {}
local cmdGrid

-- 戦闘中は詳しい HUD、フィールドでは1行バー。小さい画面でお店を開いている間はバーも隠す（所持金はお店の見出しに出ている）
function Layout.refreshFieldWindows()
	local battle = U.BattleScreen.frame
	U.Hud.panel.Visible = battle.Visible
	U.Hud.strip.Visible = not battle.Visible and not (U.Screen.compact and U.Shop.frame.Visible)
	U.QuestTracker.refresh()
end

function Layout.apply()
	local gui = U.Screen.gui
	local size = gui.AbsoluteSize
	if size.X <= 0 or size.Y <= 0 then
		return
	end
	local hud, strip = U.Hud.panel, U.Hud.strip
	local quest = U.QuestTracker.frame
	local B = U.BattleScreen
	local shop = U.Shop.frame
	local BAR_W, BAR_H = U.Hud.BAR_W, U.Hud.BAR_H
	local compact = size.Y < 560 or size.X < 1000
	-- 戦闘中の HUD（詳しいほう）は右上、敵の名前は左上。真ん中は主人公と敵を映すためにあけておく
	hud.AnchorPoint = Vector2.new(1, 0)
	U.Screen.compact = compact
	if compact then
		-- 縮小率: 戦闘中に HUD（高さ144）がコマンド欄の上に収まり、幅も足りる範囲でなるべく大きく
		local s = math.clamp(math.min((size.Y - CMD_H - MARGIN * 3) / 144, size.X / 1100), 0.5, 0.8)
		scales[hud].Scale = s
		hud.Position = UDim2.new(1, -MARGIN, 0, MARGIN)
		-- 1行バーは画面の幅に収まる範囲で元の大きさ（スマホでも文字を小さくしすぎない）
		local barScale = math.min(1, (size.X - MARGIN * 2) / BAR_W)
		scales[strip].Scale = barScale
		strip.Position = UDim2.new(0.5, 0, 0, MARGIN)
		scales[quest].Scale = s
		quest.Position = UDim2.new(0.5, -BAR_W / 2 * barScale, 0, MARGIN + BAR_H * barScale + 4)
		scales[B.enemyWin].Scale = s
		B.enemyWin.Position = UDim2.fromOffset(MARGIN, MARGIN)
		scales[U.Notice.frame].Scale = 0.8
		scales[shop].Scale = math.min(0.8, (size.Y - MARGIN * 2) / 300)
		shop.Position = UDim2.new(0.5, 0, 1, -MARGIN)
		B.commandList.Parent = nil
		cmdGrid.Parent = B.commands
		B.commands.Size = UDim2.fromOffset(CMD_W, CMD_H)
		B.commands.Position = UDim2.new(1, -MARGIN - CMD_W, 1, -MARGIN - CMD_H)
		B.message.Size = UDim2.new(1, -(MARGIN * 3 + CMD_W), 0, CMD_H)
		B.message.Position = UDim2.new(0, MARGIN, 1, -MARGIN - CMD_H)
		B.messageText.TextSize = 18
		for _, b in ipairs(B.buttons) do
			b.TextSize = 20
		end
	else
		for _, sc in pairs(scales) do
			sc.Scale = 1
		end
		hud.Position = UDim2.new(1, -16, 0, 16)
		strip.Position = UDim2.new(0.5, 0, 0, 16)
		quest.Position = UDim2.new(0.5, -BAR_W / 2, 0, 16 + BAR_H + 6)
		B.enemyWin.Position = UDim2.fromOffset(16, 16)
		shop.Position = UDim2.new(0.5, 0, 1, -16)
		cmdGrid.Parent = nil
		B.commandList.Parent = B.commands
		-- コマンドは縦1列。タブレットでも押しやすいよう1行 40px
		B.commands.Size = UDim2.fromOffset(260, 236)
		B.commands.Position = UDim2.new(1, -276, 1, -252)
		B.message.Size = UDim2.new(1, -300, 0, 236)
		B.message.Position = UDim2.new(0, 16, 1, -252)
		B.messageText.TextSize = 24
		for _, b in ipairs(B.buttons) do
			b.TextSize = 24
			b.Size = UDim2.new(1, 0, 0, 40)
		end
	end
	Layout.refreshFieldWindows()
	if U.MenuScreen and U.MenuScreen.frame then
		U.MenuScreen.refresh() -- 「メニュー」ボタンとメニューの位置も画面の大きさで変わる
	end
	if U.DebugPanel then
		U.DebugPanel.refresh() -- 「フェーズ」ボタンの位置も画面の大きさで変わる
	end
end

function Layout.init()
	local Kit = U.Kit
	cmdGrid = Kit.make("UIGridLayout", {
		CellSize = UDim2.new(0.5, -3, 0, CMD_ROW_H),
		CellPadding = UDim2.fromOffset(6, 4),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, nil)
	for _, w in ipairs({
		U.Hud.panel,
		U.Hud.strip,
		U.QuestTracker.frame,
		U.BattleScreen.enemyWin,
		U.Notice.frame,
		U.Shop.frame,
	}) do
		scales[w] = Kit.make("UIScale", { Scale = 1 }, w)
	end
	U.Shop.frame:GetPropertyChangedSignal("Visible"):Connect(Layout.refreshFieldWindows)
	U.BattleScreen.frame:GetPropertyChangedSignal("Visible"):Connect(Layout.refreshFieldWindows)
	U.Screen.gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(Layout.apply)
	Layout.apply()
end

return Layout
