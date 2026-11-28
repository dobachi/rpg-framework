-- お知らせ（画面下に少しの間出るウィンドウ）。会話やお店の結果などを出す
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local U = require(script.Parent)
local NoticeRemote = ReplicatedStorage:WaitForChild("RPG"):WaitForChild("Remotes"):WaitForChild("Notice")

local Notice = {}
Notice.frame = nil :: any -- お知らせのウィンドウ（init で作る）
local label
local seq = 0

function Notice.show(msg)
	local win = Notice.frame
	seq += 1
	local my = seq
	label.Text = msg
	-- 道具屋の画面が開いているときは、その上に出す（小さい画面では入りきらないので、お店に重ねる）
	local shop = U.Shop and U.Shop.frame
	local compact = U.Screen.compact
	local above = (not compact and shop and shop.Visible) and (shop.AbsoluteSize.Y + 24) or (compact and 8 or 16)
	win.Position = UDim2.new(0.5, 0, 1, -above)
	win.Visible = true
	-- 長い文ほど長く表示する
	task.delay(math.max(3, (utf8.len(msg) or #msg) * 0.12), function()
		if seq == my then
			win.Visible = false
		end
	end)
end

function Notice.init()
	-- バトルと同じ「黒地に白枠」のウィンドウ。文字数に合わせて高さが伸びる
	local win = U.Kit.window({
		Name = "Notice",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -16),
		Size = UDim2.new(1, -32, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		Visible = false,
		ZIndex = 45, -- フェーズの一覧（40）より手前
	}, U.Screen.gui)
	Notice.frame = win
	-- 日本語は空白がなく単語の途中で折り返されるので、長いセリフは Data 側で改行を入れる（1行 25 文字まで）
	U.Kit.make("UISizeConstraint", { MaxSize = Vector2.new(640, math.huge) }, win)
	label = U.Kit.text({
		Size = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		TextSize = 24,
		LineHeight = 1.2,
		TextWrapped = true,
		Text = "",
	}, win)
	NoticeRemote.OnClientEvent:Connect(Notice.show)
end

return Notice
