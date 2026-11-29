-- HUD（ステータス表示）。
-- フィールドでは左上の小さな表（HudBar）: 主人公と仲間を一人一行（名前・レベル・HP の細いバーと数字・MP の細いバー）。
-- 景色をなるべく隠さないよう、文字は小さく背景は半透明。押すと主人公の一行だけに畳む（もう一度押すと戻る）。
-- お金と経験値はメニューの「強さ」で見る。戦闘中は詳しい HUD（HUD）に切り替える（切り替えは Layout）
local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")

local U = require(script.Parent)
local player = Players.LocalPlayer

local Hud = {}
Hud.leader =
	require(game:GetService("ReplicatedStorage"):WaitForChild("RPG"):WaitForChild("Lib"):WaitForChild("GameDB")).leader -- 主人公の Id
Hud.turnId = nil -- 戦闘でいまコマンドを選んでいる人
Hud.panel = nil :: any -- 戦闘中の詳しい HUD（init で作る）
Hud.strip = nil :: any -- フィールドの表（init で作る）

-- フィールドの表の幅と、一行の高さ
Hud.BAR_W, Hud.ROW_H = 236, 22
Hud.collapsed = false -- 主人公の一行だけに畳んでいるか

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
	local raw = Hud.value("Party") -- 戦闘中はメッセージの行の時点の値
	if typeof(raw) ~= "string" then
		return {}
	end
	local ok, list = pcall(function()
		return HttpService:JSONDecode(raw)
	end)
	return (ok and typeof(list) == "table") and list or {}
end

-- かかっている状態の名前（「　毒」など。無ければ ""）
-- 状態の名前の表（Id → 名前）を「　毒・眠り」の形に（無ければ ""）
function Hud.namesText(names)
	if typeof(names) ~= "table" then
		return ""
	end
	local list = {}
	for _, n in pairs(names) do
		table.insert(list, tostring(n))
	end
	table.sort(list)
	return #list > 0 and ("　" .. table.concat(list, "・")) or ""
end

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
	-- 戦闘中の HUD: 仲間がいれば一人一行（名前・HP・MP）。いま選んでいる人の行を光らせる
	local members = Hud.party()
	local partyMode = #members > 0
	for _, k in ipairs({ "title", "hpText", "mpText", "expText", "invText", "hpBar", "mpBar", "expBar" }) do
		if parts[k] then
			parts[k].Visible = not partyMode
		end
	end
	parts.battleRows.Visible = partyMode
	Hud.panel.Size = partyMode and UDim2.fromOffset(300, 16 + (#members + 1) * 26) or UDim2.fromOffset(300, 144)
	if partyMode then
		local people = {
			{
				id = Hud.leader,
				name = player.DisplayName,
				hp = a("HP"),
				maxHP = a("MaxHP"),
				mp = a("MP"),
				maxMP = a("MaxMP"),
			},
		}
		for _, m in ipairs(members) do
			table.insert(people, {
				id = m.Id,
				name = m.Name .. Hud.namesText(m.States),
				hp = m.HP,
				maxHP = m.MaxHP,
				mp = m.MP,
				maxMP = m.MaxMP,
			})
		end
		people[1].name ..= Hud.stateText()
		parts.ensureBattleRows(#people)
		for i, row in ipairs(parts.battleRowsList) do
			local c = people[i]
			row.frame.Visible = c ~= nil
			if c then
				local ratio = c.hp / math.max(1, c.maxHP)
				row.name.Text = c.name
				row.name.TextColor3 = c.hp <= 0 and Color3.fromRGB(230, 80, 80)
					or (c.id == Hud.turnId and U.Kit.GOLD or U.Kit.WHITE)
				row.frame.BackgroundTransparency = c.id == Hud.turnId and 0.6 or 1
				row.hp.Text = ("HP %d"):format(c.hp)
				row.setHP(ratio, Hud.hpColor(ratio))
				row.mp.Text = ("MP %d"):format(c.mp)
			end
		end
	end
	-- フィールドの表: 主人公と仲間
	local people = {
		{
			name = (player:GetAttribute("Cleared") and "★" or "") .. player.DisplayName,
			level = a("Level"),
			hp = a("HP"),
			maxHP = a("MaxHP"),
			mp = a("MP"),
			maxMP = a("MaxMP"),
		},
	}
	if not Hud.collapsed then
		for _, m in ipairs(Hud.party()) do
			table.insert(people, {
				name = m.Name,
				level = m.Level,
				hp = m.HP,
				maxHP = m.MaxHP,
				mp = m.MP,
				maxMP = m.MaxMP,
			})
		end
	end
	parts.ensureRows(#people)
	for i, row in ipairs(parts.rows) do
		local c = people[i]
		row.frame.Visible = c ~= nil
		if c then
			local ratio = c.hp / math.max(1, c.maxHP)
			row.name.Text = ("%s　Lv%d"):format(c.name, c.level)
			row.name.TextColor3 = c.hp <= 0 and Color3.fromRGB(230, 80, 80) or U.Kit.WHITE -- 戦闘不能は赤
			row.hp.Text = ("%d"):format(c.hp)
			row.setHP(ratio, Hud.hpColor(ratio))
			row.setMP(c.maxMP > 0 and c.mp / c.maxMP or 0)
		end
	end
	parts.fold.Text = Hud.collapsed and "＋" or "－"
	parts.barHPFill = parts.rows[1].hpFill -- 主人公の HP のバー（検証で色を見る）
end

-- フィールドの表の様子（検証用）: { rows = 見えている行の数, collapsed, names = { 行の文字 } }
function Hud.fieldState()
	local out = { rows = 0, collapsed = Hud.collapsed, names = {} }
	for _, row in ipairs(parts.rows) do
		if row.frame.Visible then
			out.rows += 1
			table.insert(out.names, row.name.Text)
		end
	end
	return out
end

-- 戦闘でいまコマンドを選んでいる人（その行を光らせる。nil なら無し）
function Hud.setTurn(id)
	Hud.turnId = id
	Hud.refresh()
end

-- 畳む（主人公の一行だけ）／戻す
function Hud.setCollapsed(on)
	Hud.collapsed = on
	Hud.refresh()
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
	parts.hpBar = parts.hpFill.Parent
	parts.mpText = text({ Size = UDim2.new(1, 0, 0, 20), Position = UDim2.fromOffset(0, 52), TextSize = 18 }, panel)
	local mpFill
	parts.setMP, mpFill = bar(
		Color3.fromRGB(80, 150, 255),
		{ Size = UDim2.new(0.55, 0, 0, 10), Position = UDim2.new(0.45, 0, 0, 58) },
		panel
	)
	parts.mpBar = mpFill.Parent
	parts.expText = text({ Size = UDim2.new(1, 0, 0, 20), Position = UDim2.fromOffset(0, 76), TextSize = 18 }, panel)
	local expFill
	parts.setEXP, expFill = bar(
		Color3.fromRGB(240, 200, 60),
		{ Size = UDim2.new(0.55, 0, 0, 10), Position = UDim2.new(0.45, 0, 0, 82) },
		panel
	)
	parts.expBar = expFill.Parent
	-- 仲間がいるときの戦闘の HUD（一人一行）
	parts.battleRows = Kit.make("Frame", {
		Name = "PartyRows",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Visible = false,
	}, panel)
	Kit.make("UIListLayout", { Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.LayoutOrder }, parts.battleRows)
	parts.battleRowsList = {}
	function parts.ensureBattleRows(n)
		while #parts.battleRowsList < n do
			local i = #parts.battleRowsList + 1
			local f = Kit.make("Frame", {
				Name = "Row" .. i,
				LayoutOrder = i,
				Size = UDim2.new(1, 0, 0, 24),
				BackgroundColor3 = Color3.fromRGB(80, 80, 140),
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
			}, parts.battleRows)
			local row = { frame = f }
			row.name =
				text({ Size = UDim2.new(0, 100, 1, 0), TextSize = 16, TextTruncate = Enum.TextTruncate.AtEnd }, f)
			row.hp = text({ Size = UDim2.new(0, 64, 1, 0), Position = UDim2.fromOffset(104, 0), TextSize = 16 }, f)
			row.setHP = bar(
				Color3.fromRGB(80, 220, 100),
				{ Size = UDim2.fromOffset(44, 6), Position = UDim2.new(0, 168, 0.5, -3) },
				f
			)
			row.mp = text({ Size = UDim2.new(0, 56, 1, 0), Position = UDim2.fromOffset(218, 0), TextSize = 16 }, f)
			parts.battleRowsList[i] = row
		end
	end
	parts.invText = text({
		Size = UDim2.new(1, 0, 0, 20),
		Position = UDim2.fromOffset(0, 102),
		TextSize = 18,
		TextColor3 = Kit.GOLD,
	}, panel)

	-- フィールドの表（左上）: 一人一行。名前 Lv ｜ HP ▬ 数字 ｜ MP ▬
	local strip = Kit.window({
		Name = "HudBar",
		Size = UDim2.fromOffset(Hud.BAR_W, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		Position = UDim2.fromOffset(8, 8),
		BackgroundTransparency = 0.35,
		ZIndex = 10,
	}, gui)
	Hud.strip = strip
	strip.BackgroundTransparency = 0.35 -- 景色が透けて見えるように（Kit.window は不透明にするので後から）
	strip:FindFirstChildOfClass("UIStroke").Thickness = 1.5
	local pad = strip:FindFirstChildOfClass("UIPadding")
	if pad then
		pad.PaddingTop, pad.PaddingBottom = UDim.new(0, 4), UDim.new(0, 4)
		pad.PaddingLeft, pad.PaddingRight = UDim.new(0, 8), UDim.new(0, 8)
	end
	local rowsFrame = Kit.make("Frame", {
		Name = "Rows",
		Size = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
	}, strip)
	Kit.make("UIListLayout", { Padding = UDim.new(0, 1), SortOrder = Enum.SortOrder.LayoutOrder }, rowsFrame)
	parts.rows = {}
	function parts.ensureRows(n)
		while #parts.rows < n do
			local i = #parts.rows + 1
			local f = Kit.make("Frame", {
				Name = "Row" .. i,
				LayoutOrder = i,
				Size = UDim2.new(1, 0, 0, Hud.ROW_H),
				BackgroundTransparency = 1,
			}, rowsFrame)
			local row = { frame = f }
			row.name = text({
				Size = UDim2.new(0, 112, 1, 0),
				TextSize = 14,
				TextTruncate = Enum.TextTruncate.AtEnd,
			}, f)
			row.setHP, row.hpFill = bar(
				Color3.fromRGB(80, 220, 100),
				{ Size = UDim2.fromOffset(56, 6), Position = UDim2.new(0, 116, 0.5, -5) },
				f
			)
			row.setMP = bar(
				Color3.fromRGB(80, 150, 255),
				{ Size = UDim2.fromOffset(56, 3), Position = UDim2.new(0, 116, 0.5, 3) },
				f
			)
			row.hp = text({
				Size = UDim2.new(0, 30, 1, 0),
				Position = UDim2.fromOffset(176, 0),
				TextSize = 14,
				TextXAlignment = Enum.TextXAlignment.Right,
			}, f)
			parts.rows[i] = row
		end
	end
	parts.ensureRows(1)
	-- 押すと畳む／戻す（表の全体がボタン。右上に印）
	parts.fold = Kit.make("TextButton", {
		Name = "Fold",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 6, 0, 2),
		Size = UDim2.fromOffset(16, 16),
		BackgroundTransparency = 1,
		Font = Kit.FONT,
		TextSize = 14,
		TextColor3 = Color3.fromRGB(200, 200, 200),
		Text = "－",
		ZIndex = 12,
	}, strip)
	local toggle = Kit.make("TextButton", {
		Name = "Toggle",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = "",
		ZIndex = 11,
	}, strip)
	toggle.Size = UDim2.new(1, 16, 1, 8)
	toggle.Position = UDim2.fromOffset(-8, -4)
	local function flip()
		Hud.setCollapsed(not Hud.collapsed)
	end
	toggle.Activated:Connect(flip)
	parts.fold.Activated:Connect(flip)

	player.AttributeChanged:Connect(Hud.refresh)
	Hud.refresh()
end

return Hud
