-- デバッグメニュー（Studio のテストプレイでだけ）。左に分類、右にその分類の操作:
--   フェーズ（途中から始める）・キャラクター（主人公と仲間。選ぶとその人の操作: 主人公は Data/Debug.Actions、
--   仲間は加える／外す・最強・レベルアップ・全回復）・道具（一つずつ・まとめて）・敵（復活・戦わない）・移動（地域と名前を付けた場所）
-- 仲間・道具・移動の一覧はデータベース（Data/Actors・Items・Weapons・Armors・Areas）から作る。
-- サーバーが RPG の属性 DebugEnabled を true にしたときだけ「デバッグ」ボタンを出す
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GuiService = game:GetService("GuiService")

local U = require(script.Parent)
local RPG = ReplicatedStorage:WaitForChild("RPG")
local Data = RPG:WaitForChild("Data")
local DebugData = require(Data:WaitForChild("Debug"))
local AreaDefs = Data:FindFirstChild("Areas") and require(Data.Areas) or {}
local DB = require(RPG:WaitForChild("Lib"):WaitForChild("GameDB"))
local Remotes = RPG:WaitForChild("Remotes")
local DebugJump = Remotes:WaitForChild("DebugJump")
local DebugAction = Remotes:WaitForChild("DebugAction")
local player = Players.LocalPlayer

local DebugPanel = {}
DebugPanel.refresh = function() end -- init で中身が入る（Layout が配置を変えた後に呼ぶ）

local PANEL_W = 600
local ROW = 44
local CATEGORIES = {
	{ id = "phase", name = "フェーズ" },
	{ id = "chars", name = "キャラクター" },
	{ id = "items", name = "道具" },
	{ id = "enemy", name = "敵" },
	{ id = "warp", name = "移動" },
}
local button, panel, catList, actionList, actionTitle
local current = "phase"
local currentChar = nil -- キャラクターの分類で選んでいる人（nil なら一覧）

local function act(id, arg)
	DebugAction:FireServer(id, arg)
end

-- 名前の順に並べた Id の一覧
local function sortedIds(tbl, skip)
	local ids = {}
	for id in pairs(tbl) do
		if id ~= skip then
			table.insert(ids, id)
		end
	end
	table.sort(ids, function(a, b)
		local na, nb = tbl[a].Name or a, tbl[b].Name or b
		if na == nb then
			return a < b
		end
		return na < nb
	end)
	return ids
end

-- 分類ごとの操作の一覧: { name（ボタンの名前）, label, color, press }
local function entries(cat)
	local out = {}
	local BLUE, BROWN, GREEN = Color3.fromRGB(35, 35, 70), Color3.fromRGB(70, 50, 30), Color3.fromRGB(30, 70, 45)
	if cat == "phase" then
		for _, ph in ipairs(DebugData.Phases) do
			local cur = player:GetAttribute("DebugPhase") == ph.Id
			table.insert(out, {
				name = ph.Id,
				label = ph.Name,
				color = cur and Color3.fromRGB(70, 70, 130) or BLUE,
				press = function()
					panel.Visible = false
					DebugJump:FireServer(ph.Id)
				end,
			})
		end
	elseif cat == "chars" and currentChar == nil then
		-- キャラクターの一覧（主人公と、仲間になれる人）。押すとその人の操作
		local inParty = {}
		for _, m in ipairs(U.Hud.party()) do
			inParty[m.Id] = m
		end
		local function pick(id)
			return function()
				currentChar = id
				DebugPanel.rebuild()
			end
		end
		table.insert(out, {
			name = "char:" .. DB.leader,
			label = ("%s（主人公）　Lv %d%s"):format(
				player.DisplayName,
				player:GetAttribute("Level") or 1,
				player:GetAttribute("DebugBoost") and "　最強" or ""
			),
			color = BLUE,
			press = pick(DB.leader),
		})
		for _, id in ipairs(sortedIds(DB.actors, DB.leader)) do
			local m = inParty[id]
			local name = DB.actors[id].Name or id
			table.insert(out, {
				name = "char:" .. id,
				label = m and ("%s　Lv %d%s"):format(name, m.Level, m.Boost and "　最強" or "")
					or ("%s（仲間にいない）"):format(name),
				color = m and GREEN or Color3.fromRGB(50, 50, 50),
				press = pick(id),
			})
		end
		table.insert(out, {
			name = "partyClear",
			label = "仲間を全員外す",
			color = BROWN,
			press = function()
				act("partyClear")
			end,
		})
	elseif cat == "chars" then
		-- 選んだ人の操作。上に「戻る」
		local id = currentChar
		table.insert(out, {
			name = "back",
			label = "← キャラクターの一覧へ",
			color = Color3.fromRGB(45, 45, 60),
			press = function()
				currentChar = nil
				DebugPanel.rebuild()
			end,
		})
		-- 戦闘不能にする／生き返らせる（主人公も仲間も）
		local function deathEntry(hp)
			table.insert(out, {
				name = (hp <= 0 and "revive:" or "kill:") .. id,
				label = hp <= 0 and "生き返らせる（いま戦闘不能）" or "戦闘不能にする",
				color = Color3.fromRGB(90, 40, 40),
				press = function()
					act(hp <= 0 and "revive" or "kill", id)
				end,
			})
		end
		if id == DB.leader then
			deathEntry(player:GetAttribute("HP") or 1)
			for _, a in ipairs(DebugData.Actions) do
				local label = a.Name
				if a.Id == "boost" and player:GetAttribute("DebugBoost") then
					label = "最強をやめる"
				end
				table.insert(out, {
					name = a.Id,
					label = label,
					color = BROWN,
					press = function()
						act(a.Id)
					end,
				})
			end
		else
			local m = nil
			for _, x in ipairs(U.Hud.party()) do
				if x.Id == id then
					m = x
				end
			end
			table.insert(out, {
				name = "member:" .. id,
				label = m and "仲間から外す" or "仲間に加える",
				color = m and BROWN or GREEN,
				press = function()
					act("member", id)
				end,
			})
			if m then
				deathEntry(m.HP)
				table.insert(out, {
					name = "memberBoost:" .. id,
					label = m.Boost and "最強をやめる" or "最強にする",
					color = BROWN,
					press = function()
						act("memberBoost", id)
					end,
				})
				table.insert(out, {
					name = "memberLevelUp:" .. id,
					label = ("レベルアップ（いま Lv %d）"):format(m.Level),
					color = BROWN,
					press = function()
						act("memberLevelUp", id)
					end,
				})
				table.insert(out, {
					name = "memberHeal:" .. id,
					label = ("全回復（HP %d/%d　MP %d/%d）"):format(m.HP, m.MaxHP, m.MP, m.MaxMP),
					color = BROWN,
					press = function()
						act("memberHeal", id)
					end,
				})
			end
		end
	elseif cat == "items" then
		table.insert(out, {
			name = "rich",
			label = "お金と道具をまとめてもらう",
			color = BROWN,
			press = function()
				act("rich")
			end,
		})
		local inv = U.Hud.inventory()
		for _, group in ipairs({ { DB.items, "道具" }, { DB.weapons, "武器" }, { DB.armors, "防具" } }) do
			for _, id in ipairs(sortedIds(group[1])) do
				table.insert(out, {
					name = "give:" .. id,
					label = ("%s：%s をもらう（%d）"):format(group[2], group[1][id].Name or id, inv[id] or 0),
					color = GREEN,
					press = function()
						act("give", id)
					end,
				})
			end
		end
	elseif cat == "enemy" then
		table.insert(out, {
			name = "reviveEnemies",
			label = "倒された敵をすべて復活",
			color = BROWN,
			press = function()
				act("reviveEnemies")
			end,
		})
		local off = player:GetAttribute("DebugNoEncounter") == true
		table.insert(out, {
			name = "noEncounter",
			label = off and "敵と戦わない：オン（押すと戻す）" or "敵と戦わない：オフ",
			color = off and Color3.fromRGB(70, 70, 130) or BLUE,
			press = function()
				act("noEncounter")
			end,
		})
	elseif cat == "warp" then
		for _, area in ipairs(AreaDefs) do
			table.insert(out, {
				name = "warp:" .. area.Id,
				label = area.Name or area.Id,
				color = BLUE,
				press = function()
					panel.Visible = false
					act("warp", area.Id)
				end,
			})
			local points = {}
			for p in pairs(area.Points or {}) do
				table.insert(points, p)
			end
			table.sort(points)
			for _, p in ipairs(points) do
				table.insert(out, {
					name = "warp:" .. area.Id .. "." .. p,
					label = ("　%s・%s"):format(area.Name or area.Id, p),
					color = BLUE,
					press = function()
						panel.Visible = false
						act("warp", area.Id .. "." .. p)
					end,
				})
			end
		end
	end
	return out
end

local function listButton(parent, order, name, label, color)
	local Kit = U.Kit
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

-- 右の一覧を作りなおす（分類を変えたとき・状態が変わったとき）
function DebugPanel.rebuild()
	if not actionList then
		return
	end
	for _, c in ipairs(actionList:GetChildren()) do
		if c:IsA("TextButton") then
			c:Destroy()
		end
	end
	for _, c in ipairs(catList:GetChildren()) do
		if c:IsA("TextButton") then
			c.BackgroundColor3 = c.Name == current and Color3.fromRGB(110, 60, 60) or Color3.fromRGB(45, 45, 60)
		end
	end
	for _, c in ipairs(CATEGORIES) do
		if c.id == current then
			actionTitle.Text = c.name
		end
	end
	if current == "chars" and currentChar then
		local def = DB.actors[currentChar]
		actionTitle.Text = currentChar == DB.leader and player.DisplayName or (def and def.Name or currentChar)
	end
	for i, e in ipairs(entries(current)) do
		listButton(actionList, i, e.name, e.label, e.color).Activated:Connect(e.press)
	end
end

-- 分類を開く（検証からも使う）。キャラクターの分類は char でその人の操作を開く
function DebugPanel.open(category, char)
	current = category or current
	currentChar = char
	panel.Visible = true
	DebugPanel.rebuild()
	DebugPanel.refresh()
end

-- いまの様子（検証用）: { visible, category, buttons = { { name, text } } }
function DebugPanel.state()
	local out = { visible = panel.Visible, category = current, char = currentChar, buttons = {} }
	local list = {}
	for _, c in ipairs(actionList:GetChildren()) do
		if c:IsA("TextButton") then
			table.insert(list, c)
		end
	end
	table.sort(list, function(a, b)
		return a.LayoutOrder < b.LayoutOrder
	end)
	for _, c in ipairs(list) do
		table.insert(out.buttons, { name = c.Name, text = c.Text })
	end
	return out
end

-- 戦闘中は隠す。一覧の高さは画面に収まるようにする（入りきらなければスクロール）
local function refresh()
	local gui = U.Screen.gui
	local battle = U.BattleScreen.frame
	local enabled = RPG:GetAttribute("DebugEnabled") == true
	-- ボタンの位置：小さい画面では右上（1行バーの下、「メニュー」ボタンの左）。それ以外の画面では右端の中ほど
	if U.Screen.compact then
		button.AnchorPoint = Vector2.new(1, 0)
		button.Position = UDim2.new(1, -8 - 96 - 6, 0, 8) -- 右上、「メニュー」ボタンの左
	else
		button.AnchorPoint = Vector2.new(1, 0.5)
		button.Position = UDim2.new(1, -8, 0.5, 0)
	end
	-- 会話中も隠す（小さい画面では会話窓と重なる）
	button.Visible = enabled
		and not battle.Visible
		and not panel.Visible
		and not U.MessageWindow.frame.Visible
		and not U.MenuScreen.frame.Visible
		and not (U.Screen.compact and U.Shop.frame.Visible)
	if not enabled or battle.Visible then
		panel.Visible = false
	end
	local maxH = math.max(120, gui.AbsoluteSize.Y - 16)
	local maxW = math.max(300, gui.AbsoluteSize.X - 16)
	panel.Size = UDim2.fromOffset(math.min(PANEL_W, maxW), math.min(16 + 44 + #CATEGORIES * ROW + 60, maxH))
	-- スマホのスティックとジャンプボタンが一覧に重なるので、開いている間は隠す
	if not battle.Visible and gui.Enabled then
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
		Text = "デバッグ",
		Visible = false,
		ZIndex = 30,
	}, gui)
	Kit.make("UICorner", { CornerRadius = UDim.new(0, 8) }, button)
	Kit.make("UIStroke", { Color = Kit.WHITE, Thickness = 2, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, button)

	panel = Kit.window({
		Name = "DebugPanel",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -8, 0.5, 0),
		Size = UDim2.fromOffset(PANEL_W, 300),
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

	local function column(name, x, width)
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
	Kit.text({
		Name = "Title",
		Size = UDim2.new(0.3, 0, 0, 40),
		Text = "デバッグ",
		TextSize = 18,
		TextColor3 = Kit.GOLD,
		ZIndex = 40,
	}, panel)
	actionTitle = Kit.text({
		Name = "ActionsTitle",
		Size = UDim2.new(0.7, -48, 0, 40),
		Position = UDim2.new(0.3, 6, 0, 0),
		Text = "",
		TextSize = 18,
		TextColor3 = Kit.GOLD,
		ZIndex = 40,
	}, panel)
	catList = column("List", 0, 0.3)
	actionList = column("Actions", 0.3, 0.7)
	for i, c in ipairs(CATEGORIES) do
		listButton(catList, i, c.id, c.name, Color3.fromRGB(45, 45, 60)).Activated:Connect(function()
			current = c.id
			currentChar = nil
			DebugPanel.rebuild()
		end)
	end

	-- 状態が変わったら、右の一覧の文字（加える／外す・持っている数など）を作りなおす
	for _, attr in ipairs({ "Party", "Inventory", "DebugBoost", "DebugNoEncounter", "DebugPhase", "HP" }) do
		player:GetAttributeChangedSignal(attr):Connect(function()
			if panel.Visible then
				DebugPanel.rebuild()
			end
		end)
	end

	button.Activated:Connect(function()
		DebugPanel.open(current)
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
	DebugPanel.rebuild()
	refresh()
end

return DebugPanel
