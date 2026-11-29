-- フィールドのメニュー：道具（使う）・呪文（回復）・装備（替える）・強さ。
-- 右上の「メニュー」ボタンか M キーで開く。戦闘・会話・エンディングが始まったら閉じる
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local U = require(script.Parent)
local RPG = ReplicatedStorage:WaitForChild("RPG")
local Lib = RPG:WaitForChild("Lib")
local DB = require(Lib:WaitForChild("GameDB"))
local Stats = require(Lib:WaitForChild("Stats"))
local Database = require(Lib:WaitForChild("Database"))
local EquipLook = require(Lib:WaitForChild("EquipLook"))
local MenuAction = RPG:WaitForChild("Remotes"):WaitForChild("MenuAction")
local player = Players.LocalPlayer

local MenuScreen = {}
MenuScreen.frame = nil :: any -- メニューのウィンドウ
MenuScreen.button = nil :: any -- 右上の「メニュー」ボタン

local title, backBtn, list, status
local page = "main"
local entries = {} -- いま出ている項目 { id, button }

local TITLES = {
	main = "メニュー",
	item = "道具",
	skill = "呪文",
	equip = "装備",
	["equip:Weapon"] = "武器を選ぶ",
	["equip:Armor"] = "防具を選ぶ",
	status = "強さ",
}
local PARAM_NAMES = { Atk = "攻撃", Def = "防御", MaxHP = "最大HP", MaxMP = "最大MP" }
local PARAM_ORDER = { "Atk", "Def", "MaxHP", "MaxMP" }

local function blocked()
	return player:GetAttribute("InBattle") or player:GetAttribute("InEvent") or player:GetAttribute("InEnding")
end

local function clear()
	for _, c in ipairs(list:GetChildren()) do
		if c:IsA("GuiObject") then
			c:Destroy()
		end
	end
	entries = {}
end

local function label(order, text, color)
	return U.Kit.text({
		LayoutOrder = order,
		Size = UDim2.new(1, -8, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		TextSize = 20,
		TextWrapped = true,
		TextColor3 = color or U.Kit.WHITE,
		Text = text,
	}, list)
end

-- 項目のボタン。opts = { height, look（絵にする見た目）, rich（文字に色を付ける） }
local function entry(order, id, text, active, onPress, opts)
	local Kit = U.Kit
	opts = opts or {}
	local h = opts.height or 44
	local b = Kit.make("TextButton", {
		Name = id,
		LayoutOrder = order,
		Size = UDim2.new(1, -8, 0, h),
		BackgroundTransparency = 1,
		Font = Kit.FONT,
		TextSize = 22,
		TextColor3 = active and Kit.WHITE or Color3.fromRGB(130, 130, 130),
		Text = "  " .. text,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextWrapped = true,
		RichText = opts.rich == true,
		AutoButtonColor = active,
		Active = active,
	}, list)
	local textLabel = nil
	if opts.look ~= nil then
		-- 左に絵（装備の形を映す）、その右に文字。ボタン自身の文字は空にする
		local icon = EquipLook.viewport(opts.look, UDim2.fromOffset(h - 8, h - 8))
		icon.Position = UDim2.fromOffset(4, 4)
		icon.Parent = b
		textLabel = Kit.text({
			Name = "Label",
			Position = UDim2.fromOffset(h + 4, 0),
			Size = UDim2.new(1, -(h + 8), 1, 0),
			TextSize = 20,
			TextWrapped = true,
			RichText = opts.rich == true,
			TextColor3 = b.TextColor3,
			Text = text,
		}, b)
		b.Text = ""
	end
	if active then
		b.Activated:Connect(onPress)
	end
	table.insert(entries, { id = id, button = b, label = textLabel, press = active and onPress or nil })
	return b
end

local render

-- サーバーに頼んで、結果を下の行に出す
local function request(req)
	local ok, result = pcall(function()
		return MenuAction:InvokeServer(req)
	end)
	if ok and typeof(result) == "table" and result.text and result.text ~= "" then
		status.Text = result.text
	end
	render()
end

local function itemPage()
	local inv = U.Hud.inventory()
	local ids = {}
	for id in pairs(DB.items) do
		if (inv[id] or 0) > 0 then
			table.insert(ids, id)
		end
	end
	table.sort(ids)
	for i, id in ipairs(ids) do
		local def = DB.items[id]
		entry(
			i,
			id,
			("%s ×%d　%s"):format(def.Name, inv[id], def.Desc or ""),
			Database.usableIn(def, "field"),
			function()
				request({ action = "use", cmd = "item:" .. id })
			end
		)
	end
	if #ids == 0 then
		label(1, "（何も持っていない）")
	end
end

local function skillPage()
	local known = Stats.skillsAt(DB.actor, player:GetAttribute("Level") or 1)
	local mp = player:GetAttribute("MP") or 0
	for i, id in ipairs(known) do
		local def = DB.skills[id]
		if def then
			local usable = Database.usableIn(def, "field") and def.Target ~= "enemy" and mp >= (def.MpCost or 0)
			entry(i, id, ("%s　MP%d　%s"):format(def.Name, def.MpCost or 0, def.Desc or ""), usable, function()
				request({ action = "use", cmd = "skill:" .. id })
			end)
		end
	end
	if #known == 0 then
		label(1, "（覚えていない）")
	end
end

-- 装備の特徴の、その能力の値（無ければ 0）
local function bonusOf(def, param)
	local v = 0
	for _, tr in ipairs(def and def.Traits or {}) do
		if tr.Param == param then
			v += tr.Value
		end
	end
	return v
end

-- いまの能力の合計（装備・状態の分を含む）
local function total(param)
	local a = function(k)
		return player:GetAttribute(k) or 0
	end
	if param == "Atk" then
		return a("Atk") + a("EquipAtk")
	elseif param == "Def" then
		return a("Def") + a("EquipDef")
	end
	return a(param)
end

-- 替えたらどう変わるか（「攻撃 18 → 23（+5）」。上がるは緑・下がるは赤）。変わらなければ「変化なし」
local function diffText(current, candidate)
	local parts = {}
	for _, param in ipairs(PARAM_ORDER) do
		local delta = bonusOf(candidate, param) - bonusOf(current, param)
		if delta ~= 0 or bonusOf(candidate, param) ~= 0 then
			local now = total(param)
			local color = delta > 0 and "#7CFC7C" or (delta < 0 and "#FF7C7C" or "#BBBBBB")
			table.insert(
				parts,
				('%s %d → <font color="%s">%d（%s%d）</font>'):format(
					PARAM_NAMES[param],
					now,
					color,
					now + delta,
					delta >= 0 and "+" or "",
					delta
				)
			)
		end
	end
	return #parts > 0 and table.concat(parts, "　") or "変化なし"
end

local SLOTS = {
	{
		key = "Weapon",
		name = "武器",
		tbl = function()
			return DB.weapons
		end,
	},
	{
		key = "Armor",
		name = "防具",
		tbl = function()
			return DB.armors
		end,
	},
}

-- 装備欄: 武器・防具の欄（絵・名前・強さ）。押すとその種類の候補
local function equipPage()
	for i, slot in ipairs(SLOTS) do
		local id = player:GetAttribute(slot.key) or ""
		local def = slot.tbl()[id]
		local text = def and ("%s　%s\n%s"):format(slot.name, def.Name, def.Desc or "")
			or ("%s　（なし）"):format(slot.name)
		entry(i, slot.key, text, true, function()
			MenuScreen.open("equip:" .. slot.key)
		end, { height = 64, look = def and def.Look or false })
	end
end

-- その種類の候補（持っているもの）と「外す」。替えたらどう変わるかを出す
local function slotPage(slotKey)
	local slot = slotKey == "Weapon" and SLOTS[1] or SLOTS[2]
	local tbl = slot.tbl()
	local inv = U.Hud.inventory()
	local currentId = player:GetAttribute(slot.key) or ""
	local current = tbl[currentId]
	local ids = {}
	for id in pairs(tbl) do
		if (inv[id] or 0) > 0 then
			table.insert(ids, id)
		end
	end
	table.sort(ids)
	for i, id in ipairs(ids) do
		local def = tbl[id]
		local isCurrent = id == currentId
		local text = isCurrent and ("%s　（装備中）"):format(def.Name)
			or ("%s\n%s"):format(def.Name, diffText(current, def))
		entry(i, id, text, not isCurrent, function()
			request({ action = "equip", slot = slot.key, id = id })
		end, { height = 56, look = def.Look, rich = true })
	end
	entry(
		#ids + 1,
		"Remove" .. slot.key,
		("%sを外す\n%s"):format(slot.name, diffText(current, nil)),
		currentId ~= "",
		function()
			request({ action = "equip", slot = slot.key, id = "" })
		end,
		{ height = 56, rich = true, look = false } -- 絵の枠は空（ほかの行と文字の位置をそろえる）
	)
end

local function statusPage()
	local a = function(k)
		return player:GetAttribute(k) or 0
	end
	local function nameOf(id)
		local _, def = DB.find(id or "")
		return def and def.Name or "なし"
	end
	label(
		1,
		table.concat({
			("%s　Lv %d"):format(player.DisplayName, a("Level")),
			("HP %d/%d　MP %d/%d"):format(a("HP"), a("MaxHP"), a("MP"), a("MaxMP")),
			("攻撃 %d（装備 +%d）　防御 %d（装備 +%d）"):format(
				a("Atk") + a("EquipAtk"),
				a("EquipAtk"),
				a("Def") + a("EquipDef"),
				a("EquipDef")
			),
			("経験値 %d　次のレベルまで %d"):format(a("Exp"), math.max(0, a("NextExp") - a("Exp"))),
			("武器 %s　防具 %s"):format(
				nameOf(player:GetAttribute("Weapon")),
				nameOf(player:GetAttribute("Armor"))
			),
			("お金 %d G"):format(a("Gold")),
		}, "\n")
	)
	-- 仲間（属性 Party）
	for i, m in ipairs(U.Hud.party()) do
		label(i * 2, "")
		label(
			i * 2 + 1,
			table.concat({
				("%s　Lv %d"):format(m.Name, m.Level),
				("HP %d/%d　MP %d/%d"):format(m.HP, m.MaxHP, m.MP, m.MaxMP),
				("攻撃 %d　防御 %d"):format(m.Atk, m.Def),
				("武器 %s　防具 %s"):format(nameOf(m.Weapon), nameOf(m.Armor)),
			}, "\n")
		)
	end
end

local function mainPage()
	for i, p in ipairs({ "item", "skill", "equip", "status" }) do
		entry(i, p, TITLES[p], true, function()
			MenuScreen.open(p)
		end)
	end
end

render = function()
	if not MenuScreen.frame.Visible then
		return
	end
	clear()
	title.Text = TITLES[page]
	backBtn.Text = page == "main" and "閉じる" or "戻る"
	if page == "item" then
		itemPage()
	elseif page == "skill" then
		skillPage()
	elseif page == "equip" then
		equipPage()
	elseif page == "equip:Weapon" or page == "equip:Armor" then
		slotPage(page:sub(7))
	elseif page == "status" then
		statusPage()
	else
		mainPage()
	end
end

-- 開く（page を省くと最初の一覧）
function MenuScreen.open(p)
	if blocked() then
		return
	end
	if page ~= (p or "main") then
		status.Text = ""
	end
	page = p or "main"
	U.Notice.frame.Visible = false -- お知らせはメニューに重なるので隠す
	MenuScreen.frame.Visible = true
	render()
end

function MenuScreen.close()
	MenuScreen.frame.Visible = false
	page = "main"
	status.Text = ""
end

-- いまの様子（検証用）
function MenuScreen.state()
	local out = { visible = MenuScreen.frame.Visible, page = page, status = status.Text, entries = {}, text = "" }
	for _, e in ipairs(entries) do
		local icon = e.button:FindFirstChild("Icon")
		table.insert(out.entries, {
			id = e.id,
			text = e.label and e.label.Text or e.button.Text,
			active = e.press ~= nil,
			icon = icon ~= nil and icon:FindFirstChildOfClass("Model") ~= nil, -- 絵に装備の形が映っているか
		})
	end
	for _, c in ipairs(list:GetChildren()) do
		if c:IsA("TextLabel") then
			out.text ..= c.Text .. "\n"
		end
	end
	return out
end

-- 項目を押す（検証用。押せない項目なら false）
function MenuScreen.press(id)
	for _, e in ipairs(entries) do
		if e.id == id and e.press then
			e.press()
			return true
		end
	end
	return false
end

-- ボタンとウィンドウの位置（1行バーの下）。Layout が画面の大きさを変えたときにも呼ぶ
function MenuScreen.refresh()
	local barScale = U.Hud.strip:FindFirstChildOfClass("UIScale")
	local y = 8 + U.Hud.BAR_H * (barScale and barScale.Scale or 1) + 4
	MenuScreen.button.Position = UDim2.new(1, -8, 0, y)
	MenuScreen.frame.Position = UDim2.new(0.5, 0, 0, y)
	MenuScreen.frame.Size = UDim2.new(1, -32, 1, -(y + 8))
	local battle = U.BattleScreen.frame
	MenuScreen.button.Visible = not MenuScreen.frame.Visible
		and not battle.Visible
		and not U.MessageWindow.frame.Visible
		and not player:GetAttribute("InEnding")
	if U.QuestTracker then
		U.QuestTracker.refresh()
	end
	if U.DebugPanel and U.DebugPanel.refresh then
		U.DebugPanel.refresh()
	end
end

function MenuScreen.init()
	local Kit = U.Kit
	local gui = U.Screen.gui
	local btn = Kit.make("TextButton", {
		Name = "MenuButton",
		AnchorPoint = Vector2.new(1, 0),
		Size = UDim2.fromOffset(96, 40),
		BackgroundColor3 = Color3.fromRGB(35, 35, 70),
		Font = Kit.FONT,
		TextSize = 20,
		TextColor3 = Kit.WHITE,
		Text = "メニュー",
		ZIndex = 30,
	}, gui)
	Kit.make("UICorner", { CornerRadius = UDim.new(0, 8) }, btn)
	Kit.make("UIStroke", { Color = Kit.WHITE, Thickness = 2, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, btn)
	MenuScreen.button = btn
	btn.Activated:Connect(function()
		MenuScreen.open()
	end)

	local win = Kit.window({
		Name = "Menu",
		AnchorPoint = Vector2.new(0.5, 0),
		Visible = false,
		ZIndex = 35,
	}, gui)
	MenuScreen.frame = win
	Kit.make("UISizeConstraint", { MaxSize = Vector2.new(560, 420) }, win)
	title = Kit.text({ Size = UDim2.new(1, -96, 0, 36), TextSize = 24, TextColor3 = Kit.GOLD, Text = "" }, win)
	backBtn = Kit.make("TextButton", {
		Name = "Back",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, -2),
		Size = UDim2.fromOffset(84, 40),
		BackgroundColor3 = Color3.fromRGB(35, 35, 70),
		Font = Kit.FONT,
		TextSize = 20,
		TextColor3 = Kit.WHITE,
		Text = "閉じる",
	}, win)
	Kit.make("UICorner", { CornerRadius = UDim.new(0, 6) }, backBtn)
	backBtn.Activated:Connect(function()
		if page == "main" then
			MenuScreen.close()
		elseif page:sub(1, 6) == "equip:" then
			MenuScreen.open("equip") -- 候補から装備欄へ戻る
		else
			MenuScreen.open("main")
		end
	end)
	list = Kit.make("ScrollingFrame", {
		Name = "List",
		Position = UDim2.fromOffset(0, 42),
		Size = UDim2.new(1, 0, 1, -70),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 6,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
	}, win)
	Kit.make("UIListLayout", { Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.LayoutOrder }, list)
	status = Kit.text({
		Name = "Status",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.new(1, 0, 0, 24),
		TextSize = 18,
		TextColor3 = Kit.GOLD,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Text = "",
	}, win)

	-- 中身が変わったら描きなおす。戦闘・会話・エンディングが始まったら閉じる
	for _, attr in ipairs({ "Inventory", "MP", "HP", "Level", "Weapon", "Armor", "Gold" }) do
		player:GetAttributeChangedSignal(attr):Connect(render)
	end
	for _, attr in ipairs({ "InBattle", "InEvent", "InEnding" }) do
		player:GetAttributeChangedSignal(attr):Connect(function()
			if blocked() then
				MenuScreen.close()
			end
			MenuScreen.refresh()
		end)
	end
	win:GetPropertyChangedSignal("Visible"):Connect(MenuScreen.refresh)
	U.BattleScreen.frame:GetPropertyChangedSignal("Visible"):Connect(MenuScreen.refresh)
	U.MessageWindow.frame:GetPropertyChangedSignal("Visible"):Connect(MenuScreen.refresh)
	UserInputService.InputBegan:Connect(function(input, processed)
		if not processed and input.KeyCode == Enum.KeyCode.M then
			if win.Visible then
				MenuScreen.close()
			else
				MenuScreen.open()
			end
		end
	end)
	MenuScreen.refresh()
end

return MenuScreen
