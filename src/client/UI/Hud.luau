-- HUD（ステータス表示）。左上はチャット、右上はプレイヤー一覧が使うので、上部中央に置く。
-- フィールドでは1行の細いバー（HudBar）にして、正面の遠くの景色（敵やボス）を隠さないようにする。
-- 戦闘中は詳しい HUD（HUD）に切り替える（切り替えは Layout）
local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")

local U = require(script.Parent)
local player = Players.LocalPlayer

local Hud = {}

-- 1行バーの大きさ（Layout がクエスト表示の位置を決めるのに使う）
Hud.BAR_W, Hud.BAR_H = 640, 40

-- 戦闘中は、HUD を属性ではなく「いま表示しているメッセージ時点の数値」で描く。
-- サーバーは結果をすぐ属性に反映するが、メッセージは1行ずつ時間をかけて出すため
local displayStats = nil -- 戦闘中だけテーブル。nil なら属性をそのまま使う

local parts: { [string]: any } = {} -- 画面の部品（init で作る）

-- 属性（または表示用の数値）を読む
function Hud.value(name)
	if displayStats and displayStats[name] ~= nil then
		return displayStats[name]
	end
	return player:GetAttribute(name) or 0
end

-- いま表示している持ち物（Id → 数）。戦闘中はメッセージの行の時点の数
function Hud.inventory()
	local raw = Hud.value("Inventory")
	local ok, inv = pcall(function()
		return HttpService:JSONDecode(raw)
	end)
	return (ok and typeof(inv) == "table") and inv or {}
end

-- 仲間（主人公を除く）。属性 Party（JSON）の中身: { Id, Name, Level, HP, MaxHP, MP, MaxMP, Atk, Def, Weapon, Armor, … } の配列
function Hud.party()
	local raw = player:GetAttribute("Party")
	if typeof(raw) ~= "string" then
		return {}
	end
	local ok, list = pcall(function()
		return HttpService:JSONDecode(raw)
	end)
	return (ok and typeof(list) == "table") and list or {}
end

-- かかっている状態の名前（「　毒」など。無ければ ""）
function Hud.stateText()
	local ok, names = pcall(function()
		return HttpService:JSONDecode(player:GetAttribute("States") or "{}")
	end)
	if not ok or typeof(names) ~= "table" then
		return ""
	end
	local list = {}
	for _, n in pairs(names) do
		table.insert(list, tostring(n))
	end
	table.sort(list)
	return #list > 0 and ("　" .. table.concat(list, "・")) or ""
end

function Hud.refresh()
	if player:GetAttribute("Level") == nil or not parts.title then
		return
	end
	local a = Hud.value
	-- エンディングを見たら名前に ★
	local title = ("%s%s   Lv %d%s"):format(
		player:GetAttribute("Cleared") and "★ " or "",
		player.DisplayName,
		a("Level"),
		Hud.stateText()
	)
	parts.title.Text = title
	parts.hpText.Text = ("HP %d/%d"):format(a("HP"), a("MaxHP"))
	parts.mpText.Text = ("MP %d/%d"):format(a("MP"), a("MaxMP"))
	parts.expText.Text = ("EXP %d/%d"):format(a("Exp"), a("NextExp"))
	local hpRatio = a("HP") / math.max(1, a("MaxHP"))
	local hpColor = Hud.hpColor(hpRatio)
	parts.setHP(hpRatio, hpColor)
	parts.setMP(a("MP") / math.max(1, a("MaxMP")))
	parts.setEXP(a("Exp") / math.max(1, a("NextExp")))
	parts.invText.Text = ("%dG   攻%d 防%d"):format(a("Gold"), a("Atk") + a("EquipAtk"), a("Def") + a("EquipDef"))
	-- フィールド用の1行バー
	parts.barTitle.Text = title
	parts.barHPText.Text = ("HP %d/%d"):format(a("HP"), a("MaxHP"))
	parts.barMPText.Text = ("MP %d/%d"):format(a("MP"), a("MaxMP"))
	parts.setBarHP(hpRatio, hpColor)
	parts.setBarMP(a("MP") / math.max(1, a("MaxMP")))
	parts.setBarEXP(a("Exp") / math.max(1, a("NextExp")))
	parts.barGold.Text = ("%dG"):format(a("Gold"))
end

-- HP のバーの色: ふつうは緑、残りが 1/4 以下で黄、0 で赤（危ないときだけ色で知らせる）
Hud.HP_COLORS = {
	ok = Color3.fromRGB(80, 220, 100),
	low = Color3.fromRGB(240, 200, 50),
	zero = Color3.fromRGB(230, 60, 60),
}
function Hud.hpColor(ratio)
	if ratio <= 0 then
		return Hud.HP_COLORS.zero
	elseif ratio <= 0.25 then
		return Hud.HP_COLORS.low
	end
	return Hud.HP_COLORS.ok
end

-- いまの HP のバーの色（検証用）: { panel = 戦闘の HUD, strip = フィールドの1行バー }。色の名前（ok/low/zero）で返す
function Hud.hpBarColors()
	local function name(c)
		for k, v in pairs(Hud.HP_COLORS) do
			if v == c then
				return k
			end
		end
		return "?"
	end
	return { panel = name(parts.hpFill.BackgroundColor3), strip = name(parts.barHPFill.BackgroundColor3) }
end

-- 戦闘中に表示する数値を決める（nil で属性の値に戻す）
function Hud.setDisplayStats(st)
	displayStats = st
	Hud.refresh()
end

function Hud.init()
	local Kit = U.Kit
	local gui = U.Screen.gui
	local text, bar = Kit.text, Kit.bar

	-- 詳しい HUD（戦闘中）
	local panel = Kit.window({
		Name = "HUD",
		Size = UDim2.fromOffset(300, 144),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 16),
		ZIndex = 10,
		Visible = false,
	}, gui)
	Hud.panel = panel
	parts.title = text({ Size = UDim2.new(1, 0, 0, 24), Text = "" }, panel)
	parts.hpText = text({ Size = UDim2.new(1, 0, 0, 20), Position = UDim2.fromOffset(0, 28), TextSize = 18 }, panel)
	parts.setHP, parts.hpFill = bar(
		Color3.fromRGB(80, 220, 100),
		{ Size = UDim2.new(0.55, 0, 0, 10), Position = UDim2.new(0.45, 0, 0, 34) },
		panel
	)
	parts.mpText = text({ Size = UDim2.new(1, 0, 0, 20), Position = UDim2.fromOffset(0, 52), TextSize = 18 }, panel)
	parts.setMP = bar(
		Color3.fromRGB(80, 150, 255),
		{ Size = UDim2.new(0.55, 0, 0, 10), Position = UDim2.new(0.45, 0, 0, 58) },
		panel
	)
	parts.expText = text({ Size = UDim2.new(1, 0, 0, 20), Position = UDim2.fromOffset(0, 76), TextSize = 18 }, panel)
	parts.setEXP = bar(
		Color3.fromRGB(240, 200, 60),
		{ Size = UDim2.new(0.55, 0, 0, 10), Position = UDim2.new(0.45, 0, 0, 82) },
		panel
	)
	parts.invText = text({
		Size = UDim2.new(1, 0, 0, 20),
		Position = UDim2.fromOffset(0, 102),
		TextSize = 18,
		TextColor3 = Kit.GOLD,
	}, panel)

	-- フィールド用の1行バー：名前 Lv ｜ HP ▬ ｜ MP ▬ ｜ EXP ▬ ｜ お金
	local strip = Kit.window({
		Name = "HudBar",
		Size = UDim2.fromOffset(Hud.BAR_W, Hud.BAR_H),
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 16),
		ZIndex = 10,
	}, gui)
	Hud.strip = strip
	Kit.make("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		Padding = UDim.new(0, 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, strip)
	local function barText(order, width, props)
		local t = text({
			LayoutOrder = order,
			Size = UDim2.new(0, width, 1, 0),
			TextSize = 16,
			TextTruncate = Enum.TextTruncate.AtEnd,
		}, strip)
		for k, v in pairs(props or {}) do
			t[k] = v
		end
		return t
	end
	parts.barTitle = barText(1, 176)
	parts.barHPText = barText(2, 76)
	parts.setBarHP, parts.barHPFill =
		bar(Color3.fromRGB(80, 220, 100), { LayoutOrder = 3, Size = UDim2.fromOffset(60, 8) }, strip)
	parts.barMPText = barText(4, 68)
	parts.setBarMP = bar(Color3.fromRGB(80, 150, 255), { LayoutOrder = 5, Size = UDim2.fromOffset(44, 8) }, strip)
	barText(6, 30, { Text = "EXP" })
	parts.setBarEXP = bar(Color3.fromRGB(240, 200, 60), { LayoutOrder = 7, Size = UDim2.fromOffset(44, 8) }, strip)
	parts.barGold = barText(8, 52, { TextXAlignment = Enum.TextXAlignment.Right, TextColor3 = Kit.GOLD })

	player.AttributeChanged:Connect(Hud.refresh)
	Hud.refresh()
end

return Hud
