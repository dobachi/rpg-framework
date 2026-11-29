-- 画面サイズに合わせた配置と、場面ごとのウィンドウの出し分け
--   通常配置: PC・タブレット向け（ウィンドウは元の大きさ）
--   コンパクト配置: 高さ 560 未満または幅 1000 未満の画面（スマホ・小さいウィンドウ）
--     HUD・クエスト・敵・お知らせ・お店を縮小し、戦闘コマンドは指で押せる大きさのまま 3 列に並べる
-- 戦闘中: 上に敵の名前（左）とメッセージ（右）、下に主人公のステータス（左）とコマンド（右）。
--   真ん中は主人公と敵を映すためにあけておく（BattleCamera はこの窓のあいだに二人を映す）
local U = require(script.Parent)

local Layout = {}

local MARGIN = 8
local CMD_W = 320
local CMD_ROW_H = 44
local CMD_H = 16 + CMD_ROW_H * 2 + 4 -- 上下の余白 + 2行 + 行間（小さい画面はコマンドを 3 列 2 行に並べる）
local SUB_H = 16 + CMD_ROW_H * 3 + 4 * 2 -- 呪文・道具の一覧は 3 行ぶん（コマンド欄から上に伸ばす）

local scales = {}
local cmdGrid

-- 戦闘中は詳しい HUD、フィールドでは左上の小さな表。メニューを開いている間と、小さい画面でお店を開いている間は表も隠す
-- （メニューの人の一覧に HP・MP が出る。所持金はお店の見出しに出ている）
function Layout.refreshFieldWindows()
	local battle = U.BattleScreen.frame
	U.Hud.panel.Visible = battle.Visible
	local menu = U.MenuScreen and U.MenuScreen.frame
	local talk = U.MessageWindow and U.MessageWindow.frame
	-- 小さい画面では、会話中も隠す（会話窓に重なる）
	U.Hud.strip.Visible = not battle.Visible
		and not (U.Screen.compact and U.Shop.frame.Visible)
		and not (U.Screen.compact and talk and talk.Visible)
		and not (menu and menu.Visible)
	U.QuestTracker.refresh()
	Layout.placeQuest()
end

-- クエストの表示は、左上の表のすぐ下（表の高さは仲間の数と畳み方で変わる）。
-- 小さい画面は縦が足りないので、表の右に並べる
function Layout.placeQuest()
	local gui = U.Screen.gui
	local strip = U.Hud.strip
	if U.Screen.compact then
		local right = strip.Visible and (strip.AbsolutePosition.X + strip.AbsoluteSize.X - gui.AbsolutePosition.X) or 0
		U.QuestTracker.frame.Position = UDim2.fromOffset(right + MARGIN, MARGIN)
		return
	end
	local bottom = strip.Visible and (strip.AbsolutePosition.Y + strip.AbsoluteSize.Y - gui.AbsolutePosition.Y) or 0
	U.QuestTracker.frame.Position = UDim2.fromOffset(16, math.max(16, bottom + 4))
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
	local compact = size.Y < 560 or size.X < 1000
	-- 戦闘中の HUD（詳しいほう）は左下、コマンドは右下
	hud.AnchorPoint = Vector2.new(0, 1)
	B.commands.AnchorPoint = Vector2.new(1, 1)
	U.Screen.compact = compact
	if compact then
		-- 縮小率: 幅に合わせてなるべく大きく。戦闘中の HUD はコマンド欄と同じ高さに収める
		local s = math.clamp(size.X / 1100, 0.5, 0.8)
		scales[hud].Scale = math.min(s, CMD_H / 144)
		hud.Position = UDim2.new(0, MARGIN, 1, -MARGIN)
		-- 左上の表は元の大きさ（文字がもともと小さい）。クエストは表の下（placeQuest）
		scales[strip].Scale = 1
		strip.Position = UDim2.fromOffset(MARGIN, MARGIN)
		scales[quest].Scale = 1 -- 表と同じ幅・小さめの文字
		scales[B.enemyWin].Scale = s
		B.enemyWin.Position = UDim2.fromOffset(MARGIN, MARGIN)
		scales[U.Notice.frame].Scale = 0.8
		scales[shop].Scale = math.min(0.8, (size.Y - MARGIN * 2) / 300)
		shop.Position = UDim2.new(0.5, 0, 1, -MARGIN)
		B.commandList.Parent = nil
		cmdGrid.Parent = B.commands
		B.commands.Size = UDim2.fromOffset(CMD_W, CMD_H)
		B.commands.Position = UDim2.new(1, -MARGIN, 1, -MARGIN)
		B.turnLabel.Position = UDim2.new(1, -MARGIN, 1, -MARGIN - CMD_H - 2)
		-- メッセージは上（敵の名前の右）。高さの低い画面は 2 行にして、二人を映す真ん中を広く取る
		local left = MARGIN * 2 + 320 * s
		B.maxLines = size.Y < 420 and 2 or 3
		B.message.Size = UDim2.new(1, -(left + MARGIN), 0, 16 + math.ceil(18 * 1.15 * B.maxLines) + 4)
		B.message.Position = UDim2.fromOffset(left, MARGIN)
		B.messageText.TextSize = 18
		B.subMenuHeight = SUB_H
		for _, b in ipairs(B.buttons) do
			b.TextSize = 20
		end
	else
		for _, sc in pairs(scales) do
			sc.Scale = 1
		end
		hud.Position = UDim2.new(0, 16, 1, -16)
		strip.Position = UDim2.fromOffset(16, 16)
		B.enemyWin.Position = UDim2.fromOffset(16, 16)
		shop.Position = UDim2.new(0.5, 0, 1, -16)
		cmdGrid.Parent = nil
		B.commandList.Parent = B.commands
		-- コマンドは縦1列。タブレットでも押しやすいよう1行 40px
		B.commands.Size = UDim2.fromOffset(260, 236)
		B.commands.Position = UDim2.new(1, -16, 1, -16)
		B.turnLabel.Position = UDim2.new(1, -16, 1, -16 - 236 - 2)
		-- メッセージは上（敵の名前の右）に 4 行
		B.maxLines = 4
		B.message.Size = UDim2.new(1, -(16 + 320 + 12 + 16), 0, 16 + math.ceil(24 * 1.15 * 4) + 4)
		B.message.Position = UDim2.fromOffset(16 + 320 + 12, 16)
		B.messageText.TextSize = 24
		B.subMenuHeight = 236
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
		U.DebugPanel.refresh() -- 「デバッグ」ボタンの位置も画面の大きさで変わる
	end
end

function Layout.init()
	local Kit = U.Kit
	cmdGrid = Kit.make("UIGridLayout", {
		CellSize = UDim2.new(1 / 3, -4, 0, CMD_ROW_H),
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
	U.Hud.strip:GetPropertyChangedSignal("AbsoluteSize"):Connect(Layout.placeQuest)
	U.MessageWindow.frame:GetPropertyChangedSignal("Visible"):Connect(Layout.refreshFieldWindows)
	Layout.apply()
end

return Layout
