-- クエストの進み具合の表示。左上の表（HudBar）の下に置く（位置は Layout.placeQuest が決める）
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local U = require(script.Parent)
local Quests = require(ReplicatedStorage:WaitForChild("RPG"):WaitForChild("Data"):WaitForChild("Quests"))
local player = Players.LocalPlayer

local QuestTracker = {}
QuestTracker.frame = nil :: any -- クエスト表示のウィンドウ（init で作る）
local label

function QuestTracker.refresh()
	local win = QuestTracker.frame
	if not win then
		return
	end
	local idx = player:GetAttribute("QuestIndex")
	if idx == nil then
		win.Visible = false
		return
	end
	local q = Quests[idx]
	local state = player:GetAttribute("QuestState")
	if not q then
		label.Text = "クエスト：すべてクリア！"
	elseif state == "none" then
		label.Text = ("%sに話しかけよう"):format(q.Giver or "依頼人")
	elseif state == "active" then
		label.Text = ("クエスト：%s　%d/%d"):format(q.Title, player:GetAttribute("QuestCount") or 0, q.Count)
	else
		label.Text = ("クエスト：%s\n達成！ %sに報告しよう"):format(q.Title, q.Giver or "依頼人")
	end
	-- 戦闘画面が出ている間・メニューを開いている間と、小さい画面でお店を開いている間は隠す
	local battle = U.BattleScreen and U.BattleScreen.frame
	local shop = U.Shop and U.Shop.frame
	local menu = U.MenuScreen and U.MenuScreen.frame
	local talk = U.MessageWindow and U.MessageWindow.frame
	win.Visible = not (battle and battle.Visible)
		and not (U.Screen.compact and talk and talk.Visible) -- 小さい画面では会話窓に重なる
		and not (U.Screen.compact and shop and shop.Visible)
		and not (menu and menu.Visible)
end

function QuestTracker.init()
	local win = U.Kit.window({
		Name = "Quest",
		Size = UDim2.fromOffset(236, 0), -- 左上の表と同じ幅
		AutomaticSize = Enum.AutomaticSize.Y,
		AnchorPoint = Vector2.new(0, 0),
		Position = UDim2.new(0.5, 0, 0, 168),
		ZIndex = 10,
		Visible = false,
	}, U.Screen.gui)
	QuestTracker.frame = win
	-- 左上の表と同じく、景色が透けて見えるように
	win.BackgroundTransparency = 0.35
	win:FindFirstChildOfClass("UIStroke").Thickness = 1.5
	label = U.Kit.text({
		Size = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		TextSize = 15,
		TextWrapped = true,
		Text = "",
	}, win)
	for _, n in ipairs({ "QuestIndex", "QuestState", "QuestCount" }) do
		player:GetAttributeChangedSignal(n):Connect(QuestTracker.refresh)
	end
	QuestTracker.refresh()
end

return QuestTracker
