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
local MenuAction = RPG:WaitForChild("Remotes"):WaitForChild("MenuAction")
local player = Players.LocalPlayer

local MenuScreen = {}
MenuScreen.frame = nil :: any -- メニューのウィンドウ
MenuScreen.button = nil :: any -- 右上の「メニュー」ボタン

local title, backBtn, list, status
local page = "main"
local entries = {} -- いま出ている項目 { id, button }

local TITLES = { main = "メニュー", item = "道具", skill = "呪文", equip = "装備", status = "強さ" }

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

local function entry(order, id, text, active, onPress)
	local Kit = U.Kit
	local b = Kit.make("TextButton", {
		Name = id,
		LayoutOrder = order,
		Size = UDim2.new(1, -8, 0, 44),
		BackgroundTransparency = 1,
		Font = Kit.FONT,
		TextSize = 22,
		TextColor3 = active and Kit.WHITE or Color3.fromRGB(130, 130, 130),
		Text = "  " .. text,
		TextXAlignment = Enum.TextXAlignment.Left,
		AutoButtonColor = active,
		Active = active,
	}, list)
	if active then
		b.Activated:Connect(onPress)
	end
	table.insert(entries, { id = id, button = b, press = active and onPress or nil })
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

local function equipPage()
	local inv = U.Hud.inventory()
	local order = 0
	for _, slot in ipairs({ { "Weapon", "武器", DB.weapons }, { "Armor", "防具", DB.armors } }) do
		local key, name, tbl = slot[1], slot[2], slot[3]
		order += 1
		label(order, name, U.Kit.GOLD)
		local ids = {}
		for id in pairs(tbl) do
			if (inv[id] or 0) > 0 then
				table.insert(ids, id)
			end
		end
		table.sort(ids)
		local current = player:GetAttribute(key) or ""
		for _, id in ipairs(ids) do
			order += 1
			local def = tbl[id]
			local mark = (id == current) and "E " or "   "
			entry(order, id, ("%s%s　%s"):format(mark, def.Name, def.Desc or ""), id ~= current, function()
				request({ action = "equip", slot = key, id = id })
			end)
		end
		order += 1
		entry(order, "Remove" .. key, ("（%sを外す）"):format(name), current ~= "", function()
			request({ action = "equip", slot = key, id = "" })
		end)
	end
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
		table.insert(out.entries, { id = e.id, text = e.button.Text, active = e.press ~= nil })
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
