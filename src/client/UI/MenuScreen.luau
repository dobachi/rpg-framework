-- フィールドのメニュー：道具（使う）・呪文（回復）・装備（替える）・強さ。
-- 右上の「メニュー」ボタンか M キーで開く。戦闘・会話・エンディングが始まったら閉じる。
-- 仲間がいるときは、呪文は「唱える人」、道具と回復の呪文は「使う相手」、装備は「だれの装備か」を選ぶ（docs/PARTY.md）
--   ページ: main / item / skill（唱える人）/ skill@Id / target（相手）/ equip（だれの）/ equip@Id / equip:Weapon@Id / status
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
local pending = nil -- 相手を選んで使うもの { cmd, user, back }
local entries = {} -- いま出ている項目 { id, button }

local TITLES = {
	main = "メニュー",
	item = "道具",
	skill = "呪文",
	equip = "装備",
	["equip:Weapon"] = "武器を選ぶ",
	["equip:Armor"] = "防具を選ぶ",
	status = "強さ",
	tactics = "さくせん",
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

-- 主人公と仲間（だれを選ぶかの一覧に使う）。
-- { id, name, level, hp, maxHP, mp, maxMP, atk, def, maxHPBase, weapon, armor, skills }
local function chars()
	local a = function(k)
		return player:GetAttribute(k) or 0
	end
	local out = {
		{
			id = DB.leader,
			name = player.DisplayName,
			level = a("Level"),
			hp = a("HP"),
			maxHP = a("MaxHP"),
			mp = a("MP"),
			maxMP = a("MaxMP"),
			Atk = a("Atk") + a("EquipAtk"),
			Def = a("Def") + a("EquipDef"),
			MaxHP = a("MaxHP"),
			MaxMP = a("MaxMP"),
			weapon = player:GetAttribute("Weapon") or "",
			armor = player:GetAttribute("Armor") or "",
			skills = Stats.skillsAt(DB.actor, a("Level")),
		},
	}
	for _, m in ipairs(U.Hud.party()) do
		local def = DB.actors[m.Id]
		table.insert(out, {
			id = m.Id,
			name = m.Name,
			level = m.Level,
			hp = m.HP,
			maxHP = m.MaxHP,
			mp = m.MP,
			maxMP = m.MaxMP,
			Atk = m.Atk,
			Def = m.Def,
			MaxHP = m.MaxHP,
			MaxMP = m.MaxMP,
			weapon = m.Weapon or "",
			armor = m.Armor or "",
			skills = def and Stats.skillsAt(def, m.Level) or {},
		})
	end
	return out
end

local function charOf(id)
	for _, c in ipairs(chars()) do
		if c.id == id then
			return c
		end
	end
	return nil
end

local function hasParty()
	return #U.Hud.party() > 0
end

-- 頼むときの「だれ」（主人公なら省く）
local function whoArg(id)
	return id ~= DB.leader and id or nil
end

-- 人の一覧（名前・レベル・HP・MP）。押すと onPick(id)
-- aliveOnly なら、戦闘不能の人は押せない
local function charList(prefix, onPick, aliveOnly)
	for i, c in ipairs(chars()) do
		local dead = c.hp <= 0
		local text = dead and ("%s　Lv %d　戦闘不能"):format(c.name, c.level)
			or ("%s　Lv %d　HP %d/%d　MP %d/%d"):format(c.name, c.level, c.hp, c.maxHP, c.mp, c.maxMP)
		entry(i, prefix .. c.id, text, not (aliveOnly and dead), function()
			onPick(c.id)
		end)
	end
end

-- 使う。仲間がいて、敵に向けないものなら、相手を選ぶページへ
local function useOrPickTarget(def, cmd, user, back)
	if hasParty() and def.Target ~= "enemy" then
		pending = { cmd = cmd, user = user, back = back }
		MenuScreen.open("target")
	else
		request({ action = "use", cmd = cmd, user = whoArg(user) })
	end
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
				useOrPickTarget(def, "item:" .. id, DB.leader, "item")
			end
		)
	end
	if #ids == 0 then
		label(1, "（何も持っていない）")
	end
end

-- その人の呪文（MP もその人）
local function skillPage(id)
	local c = charOf(id)
	if not c then
		MenuScreen.open(hasParty() and "skill" or "main")
		return
	end
	for i, sid in ipairs(c.skills) do
		local def = DB.skills[sid]
		if def then
			local usable = Database.usableIn(def, "field") and def.Target ~= "enemy" and c.mp >= (def.MpCost or 0)
			entry(i, sid, ("%s　MP%d　%s"):format(def.Name, def.MpCost or 0, def.Desc or ""), usable, function()
				useOrPickTarget(def, "skill:" .. sid, id, "skill@" .. id)
			end)
		end
	end
	if #c.skills == 0 then
		label(1, "（覚えていない）")
	end
end

-- 相手を選んで使う
local function targetPage()
	if not pending then
		MenuScreen.open("main")
		return
	end
	charList("target:", function(id)
		request({ action = "use", cmd = pending.cmd, user = whoArg(pending.user), target = whoArg(id) })
	end, true)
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

-- その人のいまの能力の合計（装備・状態の分を含む）
local function total(c, param)
	return c[param] or 0
end

-- 替えたらどう変わるか（「攻撃 18 → 23（+5）」。上がるは緑・下がるは赤）。変わらなければ「変化なし」
local function diffText(c, current, candidate)
	local parts = {}
	for _, param in ipairs(PARAM_ORDER) do
		local delta = bonusOf(candidate, param) - bonusOf(current, param)
		if delta ~= 0 or bonusOf(candidate, param) ~= 0 then
			local now = total(c, param)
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

-- 装備欄: その人の武器・防具の欄（絵・名前・強さ）。押すとその種類の候補
local function equipPage(id)
	local c = charOf(id)
	if not c then
		MenuScreen.open("equip")
		return
	end
	local suffix = id == DB.leader and not hasParty() and "" or ("@" .. id)
	for i, slot in ipairs(SLOTS) do
		local eq = slot.key == "Weapon" and c.weapon or c.armor
		local def = slot.tbl()[eq]
		local text = def and ("%s　%s\n%s"):format(slot.name, def.Name, def.Desc or "")
			or ("%s　（なし）"):format(slot.name)
		entry(i, slot.key, text, true, function()
			MenuScreen.open("equip:" .. slot.key .. suffix)
		end, { height = 64, look = def and def.Look or false })
	end
end

-- その種類の候補（持っていて、ほかの人が付けていないもの）と「外す」。替えたらどう変わるかを出す
local function slotPage(slotKey, id)
	local c = charOf(id)
	if not c then
		MenuScreen.open("equip")
		return
	end
	local slot = slotKey == "Weapon" and SLOTS[1] or SLOTS[2]
	local tbl = slot.tbl()
	local inv = U.Hud.inventory()
	local field = slot.key == "Weapon" and "weapon" or "armor"
	local currentId = c[field]
	local current = tbl[currentId]
	-- ほかの人が付けている数
	local used = {}
	for _, o in ipairs(chars()) do
		if o.id ~= id then
			for _, eq in ipairs({ o.weapon, o.armor }) do
				if eq ~= "" then
					used[eq] = (used[eq] or 0) + 1
				end
			end
		end
	end
	local ids = {}
	for itemId in pairs(tbl) do
		if (inv[itemId] or 0) > (used[itemId] or 0) or itemId == currentId then
			table.insert(ids, itemId)
		end
	end
	table.sort(ids)
	for i, itemId in ipairs(ids) do
		local def = tbl[itemId]
		local isCurrent = itemId == currentId
		local text = isCurrent and ("%s　（装備中）"):format(def.Name)
			or ("%s\n%s"):format(def.Name, diffText(c, current, def))
		entry(i, itemId, text, not isCurrent, function()
			request({ action = "equip", slot = slot.key, id = itemId, who = whoArg(id) })
		end, { height = 56, look = def.Look, rich = true })
	end
	entry(
		#ids + 1,
		"Remove" .. slot.key,
		("%sを外す\n%s"):format(slot.name, diffText(c, current, nil)),
		currentId ~= "",
		function()
			request({ action = "equip", slot = slot.key, id = "", who = whoArg(id) })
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
				("%s　Lv %d%s"):format(m.Name, m.Level, U.Hud.namesText(m.States)),
				m.HP <= 0 and "戦闘不能" or ("HP %d/%d　MP %d/%d"):format(m.HP, m.MaxHP, m.MP, m.MaxMP),
				("攻撃 %d　防御 %d"):format(m.Atk, m.Def),
				("武器 %s　防具 %s"):format(nameOf(m.Weapon), nameOf(m.Armor)),
			}, "\n")
		)
	end
end

-- さくせん: 仲間の一覧（いまのさくせん）。押すとその人のさくせんを選ぶ
local function tacticsPage(id)
	local Tactics = require(Lib:WaitForChild("Tactics"))
	if id == nil then
		for i, m in ipairs(U.Hud.party()) do
			entry(
				i,
				"char:" .. m.Id,
				("%s　%s"):format(m.Name, Tactics.NAMES[m.Tactic or "manual"] or ""),
				true,
				function()
					MenuScreen.open("tactics@" .. m.Id)
				end
			)
		end
		if #U.Hud.party() == 0 then
			label(1, "（仲間がいない）")
		end
		return
	end
	local current = "manual"
	for _, m in ipairs(U.Hud.party()) do
		if m.Id == id then
			current = m.Tactic or "manual"
		end
	end
	for i, t in ipairs(Tactics.LIST) do
		local name = Tactics.NAMES[t] .. (t == current and "　（いま）" or "")
		entry(i, t, name, t ~= current, function()
			request({ action = "tactic", who = id, tactic = t })
		end)
	end
end

local function mainPage()
	local pages = { "item", "skill", "equip", "status" }
	if hasParty() then
		table.insert(pages, 4, "tactics") -- 仲間がいるときだけ
	end
	for i, p in ipairs(pages) do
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
	-- ページの名前: "skill@Id"・"equip@Id"・"equip:Weapon@Id" は、その人のページ
	local base, who = page:match("^(.-)@(.+)$")
	base = base or page
	who = who or DB.leader
	local c = charOf(who)
	title.Text = (TITLES[base] or "") .. ((page:find("@", 1, true) and c) and ("（%s）"):format(c.name) or "")
	if base == "target" then
		title.Text = "だれに使う？"
	end
	backBtn.Text = page == "main" and "閉じる" or "戻る"
	if base == "item" then
		itemPage()
	elseif base == "skill" and page == "skill" and hasParty() then
		charList("char:", function(id)
			MenuScreen.open("skill@" .. id)
		end, true)
	elseif base == "skill" then
		skillPage(who)
	elseif base == "target" then
		targetPage()
	elseif page == "equip" and hasParty() then
		charList("char:", function(id)
			MenuScreen.open("equip@" .. id)
		end)
	elseif base == "equip" then
		equipPage(who)
	elseif base == "equip:Weapon" or base == "equip:Armor" then
		slotPage(base:sub(7), who)
	elseif base == "tactics" then
		tacticsPage(page:find("@", 1, true) and who or nil)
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
	-- ボタンは右上、メニューのウィンドウは上の端から（開いている間は左上の表を隠す）
	local y = 8
	MenuScreen.button.Position = UDim2.new(1, -8, 0, y)
	MenuScreen.frame.Position = UDim2.new(0.5, 0, 0, y)
	MenuScreen.frame.Size = UDim2.new(1, -32, 1, -(y + 8))
	if U.Layout and U.Layout.refreshFieldWindows then
		U.Layout.refreshFieldWindows()
	end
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
		local who = page:match("@(.+)$")
		if page == "main" then
			MenuScreen.close()
		elseif page == "target" then
			MenuScreen.open(pending and pending.back or "main") -- 道具の一覧か、その人の呪文へ
		elseif page:sub(1, 6) == "equip:" then
			MenuScreen.open(who and ("equip@" .. who) or "equip") -- 候補から装備欄へ戻る
		elseif who then
			MenuScreen.open(page:match("^(%a+)")) -- その人のページから、人の一覧へ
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
	for _, attr in ipairs({ "Inventory", "MP", "HP", "Level", "Weapon", "Armor", "Gold", "Party" }) do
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
