-- 戦闘画面。メッセージを1行ずつ出し、その行の演出と数値（HUD）をそろえて見せる。
-- サーバーからの戦闘イベントは順番に処理する（メッセージが追い越さないように）
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local GuiService = game:GetService("GuiService")

local U = require(script.Parent)
local RPG = ReplicatedStorage:WaitForChild("RPG")
local Config = require(RPG:WaitForChild("Config"))
local Lib = RPG:WaitForChild("Lib")
local DB = require(Lib:WaitForChild("GameDB"))
local Stats = require(Lib:WaitForChild("Stats"))
local Database = require(Lib:WaitForChild("Database"))
local Remotes = RPG:WaitForChild("Remotes")
local BattleStart = Remotes:WaitForChild("BattleStart")
local BattleCommand = Remotes:WaitForChild("BattleCommand")
local BattleUpdate = Remotes:WaitForChild("BattleUpdate")
local BattleEnd = Remotes:WaitForChild("BattleEnd")
local player = Players.LocalPlayer

local BattleScreen = {}
BattleScreen.buttons = {} -- 戦闘コマンドのボタン（Layout が大きさを変える）
-- 画面の部品（init で作る。Layout が位置と大きさを変える）
BattleScreen.frame = nil :: any
BattleScreen.enemyWin = nil :: any
BattleScreen.message = nil :: any
BattleScreen.messageText = nil :: any
BattleScreen.commands = nil :: any
BattleScreen.commandList = nil :: any
BattleScreen.subMenu = nil :: any -- 呪文・道具の一覧（コマンド欄と同じ場所に出す）
BattleScreen.maxLines = 4 -- メッセージの窓に残す行数（Layout が決める）
BattleScreen.subMenuHeight = 0 -- 一覧の窓の高さの下限（コマンド欄が低い小さい画面では、上に伸ばす）

local enemyName, setEnemyHP, enemyStroke, msgText, blackout, flashPanel
local runBtn, subList, subTitle
local busy = true
local enemyMaxHP = 1
-- 群れのとき: 敵の窓の行 { name, setHP, maxHP }、敵の様子 { name, hp, maxHP }（サーバーから届いた最新）
local enemyRows = {}
local enemyRowsFrame
local enemyList = {}

-- 生きている敵（相手を選ぶ一覧に使う）。{ index, name }
local function aliveEnemyList()
	local out = {}
	for i, e in ipairs(enemyList) do
		if e.hp > 0 then
			table.insert(out, { index = i, name = e.name })
		end
	end
	return out
end
local skipLine = false -- 押されたら、いま表示している行の待ちを切り上げる
local skipCount = 0 -- 切り上げた回数（検証用）
local currentBattleIsBoss = false
local currentEnemyModel = nil -- 戦っている相手のモデル（ボスの演出で映す）

---------------------------------------------------------------- コマンド
local openSubMenu -- 呪文・道具の一覧を出す（下で中身を入れる）

local function closeSubMenu()
	if BattleScreen.subMenu then
		BattleScreen.subMenu.Visible = false
		BattleScreen.commands.Visible = true
	end
end

---------------------------------------------------------------- 一人ずつコマンドを選ぶ（仲間がいるとき）
local actors = {} -- 戦う人 { id, name }（BattleStart で届く。1 人目が主人公）
local turnIdx = 1 -- いまコマンドを選んでいる人
local chosen = {} -- 選んだコマンド { [人の Id] = コマンド }
local turnLabel -- 「〇〇のコマンド」

-- その人のいまの値（HP・MP・レベル・呪文）。戦闘中はメッセージの行の時点の値
local function unitInfo(id)
	if id == U.Hud.leader then
		return {
			hp = U.Hud.value("HP"),
			mp = U.Hud.value("MP"),
			skills = Stats.skillsAt(DB.actor, U.Hud.value("Level")),
		}
	end
	for _, m in ipairs(U.Hud.party()) do
		if m.Id == id then
			return { hp = m.HP, mp = m.MP, skills = Stats.skillsAt(DB.actors[id] or DB.actor, m.Level) }
		end
	end
	return { hp = 0, mp = 0, skills = {} }
end

local function currentActor()
	return actors[turnIdx] or { id = U.Hud.leader, name = player.DisplayName }
end

-- 次に選ぶ人（倒れている人と、さくせんで自動に動く仲間は飛ばす）。いなければ nil
local function nextAlive(from)
	for i = from, #actors do
		local a = actors[i]
		if unitInfo(a.id).hp > 0 and (a.tactic == nil or a.tactic == "manual") then
			return i
		end
	end
	return nil
end

local function showTurn()
	local multi = #actors > 1
	local a = currentActor()
	if turnLabel then
		turnLabel.Visible = multi and not busy
		turnLabel.Text = ("%sのコマンド"):format(a.name)
	end
	U.Hud.setTurn((multi and not busy) and a.id or nil)
	-- 「逃げる」は主人公だけ
	if runBtn then
		runBtn.Active = a.id == U.Hud.leader
	end
end

local function setCommandsEnabled(on)
	busy = not on
	for _, b in ipairs(BattleScreen.buttons) do
		b.TextTransparency = on and 0 or 0.6
	end
	if not on then
		closeSubMenu()
	else
		-- 新しいターン: 最初の生きている人から選ぶ
		chosen = {}
		local first = nextAlive(1)
		turnIdx = first or 1
		if #actors > 1 and not first then
			-- 自分で選ぶ人がいない（主人公が戦闘不能で、仲間はみなさくせん）: そのまま進める
			busy = true
			BattleCommand:FireServer({})
		end
	end
	showTurn()
end

-- その人のコマンドを決める。仲間がいなければすぐ送る。全員決まったら送る（「逃げる」はすぐ送る）
local function send(cmd)
	if busy then
		return
	end
	if #actors <= 1 then
		setCommandsEnabled(false)
		BattleCommand:FireServer(cmd)
		return
	end
	chosen[currentActor().id] = cmd
	local nxt = nextAlive(turnIdx + 1)
	if cmd == "run" or not nxt then
		local out = chosen
		setCommandsEnabled(false)
		BattleCommand:FireServer(out)
		return
	end
	turnIdx = nxt
	closeSubMenu()
	showTurn()
end
BattleScreen.choose = function(cmd)
	send(cmd)
end
-- コマンドのボタンを押したのと同じ（検証用）。"attack" なら、敵が 2 体以上のときは相手を選ぶ一覧が出る
function BattleScreen.press(cmd)
	if cmd == "attack" and #aliveEnemyList() > 1 then
		BattleScreen.openEnemyTargets("attack")
	else
		send(cmd)
	end
end
-- いま選んでいる人（検証用）
function BattleScreen.turnState()
	return {
		actor = currentActor().id,
		label = turnLabel and turnLabel.Visible and turnLabel.Text or "",
		count = #actors,
		leaderHP = unitInfo(U.Hud.leader).hp, -- 画面に出している主人公の HP
	}
end

local function addCommand(order, label, cmd)
	local Kit = U.Kit
	local b = Kit.make("TextButton", {
		LayoutOrder = order,
		Size = UDim2.new(1, 0, 0, 34),
		BackgroundTransparency = 1,
		Font = Kit.FONT,
		TextSize = 24,
		TextColor3 = Kit.WHITE,
		Text = "  " .. label,
		TextXAlignment = Enum.TextXAlignment.Left,
		AutoButtonColor = false,
	}, BattleScreen.commands)
	b:SetAttribute("Label", label)
	local function lbl()
		return b:GetAttribute("Label")
	end
	b.MouseEnter:Connect(function()
		if not busy then
			b.Text = "▶ " .. lbl()
		end
	end)
	b.MouseLeave:Connect(function()
		b.Text = "  " .. lbl()
	end)
	b.Activated:Connect(function()
		if busy then
			return
		end
		b.Text = "  " .. lbl()
		if cmd == "run" and currentActor().id ~= U.Hud.leader then
			return -- 「逃げる」は主人公だけ
		end
		if cmd == "skill" or cmd == "item" then
			openSubMenu(cmd) -- 一覧を出す（ターンはまだ使わない）
		elseif cmd == "attack" and #aliveEnemyList() > 1 then
			BattleScreen.openEnemyTargets("attack") -- 敵が 2 体以上なら、どの敵か選ぶ
		else
			send(cmd)
		end
	end)
	table.insert(BattleScreen.buttons, b)
	return b
end

-- 呪文・道具の一覧を出す（コマンド欄の代わりに）。戦闘で使えないもの（フィールド専用）は出さない。
-- MP が足りない呪文は薄く出して押せず、下に並べる
openSubMenu = function(kind)
	if busy then
		return
	end
	local Kit = U.Kit
	for _, c in ipairs(subList:GetChildren()) do
		if c:IsA("TextButton") then
			c:Destroy()
		end
	end
	local entries = {}
	if kind == "skill" then
		local info = unitInfo(currentActor().id)
		subTitle.Text = #actors > 1 and ("%sの呪文"):format(currentActor().name) or "呪文"
		local mp = info.mp
		for _, id in ipairs(info.skills) do
			local def = DB.skills[id]
			if def then
				local ok = mp >= (def.MpCost or 0)
				local label = ("%s　MP%d"):format(def.Name, def.MpCost or 0)
				table.insert(entries, { id = id, def = def, label = label, ok = ok })
			end
		end
		entries = Database.menuEntries(entries, "battle")
	else
		subTitle.Text = "道具"
		local inv = U.Hud.inventory()
		for id, def in pairs(DB.items) do
			local n = inv[id] or 0
			if n > 0 then
				table.insert(entries, { id = id, def = def, label = ("%s ×%d"):format(def.Name, n), ok = true })
			end
		end
		table.sort(entries, function(a, b)
			return a.id < b.id
		end)
		entries = Database.menuEntries(entries, "battle")
	end
	if #entries == 0 then
		table.insert(
			entries,
			{ label = kind == "skill" and "（覚えていない）" or "（何も持っていない）", ok = false }
		)
	end
	for i, e in ipairs(entries) do
		local b = Kit.make("TextButton", {
			Name = e.id or "Empty",
			LayoutOrder = i,
			Size = UDim2.new(1, -8, 0, 44),
			BackgroundTransparency = 1,
			Font = Kit.FONT,
			TextSize = 22,
			TextColor3 = e.ok and Kit.WHITE or Color3.fromRGB(130, 130, 130),
			Text = "  " .. e.label,
			TextXAlignment = Enum.TextXAlignment.Left,
			AutoButtonColor = e.ok,
			Active = e.ok,
		}, subList)
		if e.ok then
			b.Activated:Connect(function()
				local cmd = kind .. ":" .. e.id
				-- 仲間がいて、敵に向けないもの（回復など）は相手を選ぶ。敵に向けるもので敵が 2 体以上なら、どの敵か選ぶ
				if #actors > 1 and e.def and e.def.Target ~= "enemy" then
					BattleScreen.openTargets(cmd)
				elseif e.def and e.def.Target == "enemy" and #aliveEnemyList() > 1 then
					BattleScreen.openEnemyTargets(cmd)
				else
					send(cmd)
				end
			end)
		end
	end
	local cmd = BattleScreen.commands
	local sub = BattleScreen.subMenu
	sub.Size = UDim2.fromOffset(cmd.Size.X.Offset, math.max(cmd.Size.Y.Offset, BattleScreen.subMenuHeight))
	sub.Position = cmd.Position
	sub.AnchorPoint = cmd.AnchorPoint
	cmd.Visible = false
	sub.Visible = true
end

-- 敵を選ぶ一覧（生きている敵が 2 体以上のとき）。押すと「コマンド>E番号」で決める
function BattleScreen.openEnemyTargets(cmd)
	local Kit = U.Kit
	for _, c in ipairs(subList:GetChildren()) do
		if c:IsA("TextButton") then
			c:Destroy()
		end
	end
	subTitle.Text = "どの敵？"
	for i, e in ipairs(aliveEnemyList()) do
		local b = Kit.make("TextButton", {
			Name = "enemy:E" .. e.index,
			LayoutOrder = i,
			Size = UDim2.new(1, -8, 0, 44),
			BackgroundTransparency = 1,
			Font = Kit.FONT,
			TextSize = 22,
			TextColor3 = Kit.WHITE,
			Text = "  " .. e.name,
			TextXAlignment = Enum.TextXAlignment.Left,
		}, subList)
		b.Activated:Connect(function()
			send(cmd .. ">E" .. e.index)
		end)
	end
	local cmdWin = BattleScreen.commands
	local sub = BattleScreen.subMenu
	sub.Size = UDim2.fromOffset(cmdWin.Size.X.Offset, math.max(cmdWin.Size.Y.Offset, BattleScreen.subMenuHeight))
	sub.Position = cmdWin.Position
	sub.AnchorPoint = cmdWin.AnchorPoint
	cmdWin.Visible = false
	sub.Visible = true
end

-- 相手を選ぶ一覧（生きている味方）。押すと「コマンド>相手の Id」で決める
function BattleScreen.openTargets(cmd)
	local Kit = U.Kit
	for _, c in ipairs(subList:GetChildren()) do
		if c:IsA("TextButton") then
			c:Destroy()
		end
	end
	subTitle.Text = "だれに？"
	for i, a in ipairs(actors) do
		local info = unitInfo(a.id)
		if info.hp > 0 then
			local b = Kit.make("TextButton", {
				Name = "target:" .. a.id,
				LayoutOrder = i,
				Size = UDim2.new(1, -8, 0, 44),
				BackgroundTransparency = 1,
				Font = Kit.FONT,
				TextSize = 22,
				TextColor3 = Kit.WHITE,
				Text = ("  %s　HP %d"):format(a.name, info.hp),
				TextXAlignment = Enum.TextXAlignment.Left,
			}, subList)
			b.Activated:Connect(function()
				send(cmd .. ">" .. a.id)
			end)
		end
	end
end

-- 敵の窓を作りなおす（群れなら一体一行、1 体なら今までの窓）
function BattleScreen.setEnemies(list)
	local Kit = U.Kit
	enemyList = list
	for _, r in ipairs(enemyRows) do
		r.frame:Destroy()
	end
	enemyRows = {}
	local group = #list > 1
	enemyName.Visible = not group
	setEnemyHP(1)
	enemyRowsFrame.Visible = group
	for _, d in ipairs(BattleScreen.enemyWin:GetChildren()) do
		if d:IsA("Frame") and d ~= enemyRowsFrame and d.Name ~= "Rows" then
			d.Visible = not group -- 1 体のときの HP のバー
		end
	end
	BattleScreen.enemyWin.Size = group and UDim2.fromOffset(320, 16 + #list * 26) or UDim2.fromOffset(320, 76)
	if not group then
		return
	end
	for i, e in ipairs(list) do
		local f = Kit.make("Frame", {
			Name = "E" .. i,
			LayoutOrder = i,
			Size = UDim2.new(1, 0, 0, 24),
			BackgroundTransparency = 1,
		}, enemyRowsFrame)
		local name = Kit.text({ Size = UDim2.fromScale(0.55, 1), TextSize = 18, Text = e.name }, f)
		local setHP, fill = Kit.bar(
			Color3.fromRGB(230, 70, 70),
			{ Size = UDim2.new(0.42, 0, 0, 8), Position = UDim2.new(0.58, 0, 0.5, -4) },
			f
		)
		setHP(e.hp / math.max(1, e.maxHP))
		enemyRows[i] = { frame = f, name = name, setHP = setHP, bar = fill.Parent, maxHP = e.maxHP }
	end
end

-- コマンドを押せる状態か（切り替わりの演出や、メッセージの表示が終わった）
function BattleScreen.isReady()
	return BattleScreen.frame.Visible and not busy
end

-- 一覧の操作（検証係からも使う）
function BattleScreen.openSubMenu(kind)
	openSubMenu(kind)
end
function BattleScreen.closeSubMenu()
	closeSubMenu()
end
-- いま出ている一覧の中身: { visible, title, entries = { { id, text, active } } }
function BattleScreen.subMenuState()
	local out = { visible = BattleScreen.subMenu.Visible, title = subTitle.Text, entries = {} }
	for _, b in ipairs(subList:GetChildren()) do
		if b:IsA("TextButton") then
			table.insert(out.entries, { id = b.Name, text = b.Text, active = b.Active, order = b.LayoutOrder })
		end
	end
	table.sort(out.entries, function(a, b)
		return a.order < b.order
	end)
	return out
end

---------------------------------------------------------------- 演出
local function flash(color, alpha, duration)
	flashPanel.BackgroundColor3 = color
	flashPanel.BackgroundTransparency = alpha
	TweenService:Create(flashPanel, TweenInfo.new(duration), { BackgroundTransparency = 1 }):Play()
end

-- 部品を小刻みにゆらして元の位置に戻す
local shaking = {}
local function shake(objs, strength, duration)
	for _, o in ipairs(objs) do
		if not shaking[o] then
			shaking[o] = true
			task.spawn(function()
				local base = o.Position
				local t = os.clock()
				while os.clock() - t < duration do
					local k = math.floor(strength * (1 - (os.clock() - t) / duration))
					o.Position = base + UDim2.fromOffset(math.random(-k, k), math.random(-k, k))
					task.wait(0.03)
				end
				o.Position = base
				shaking[o] = nil
			end)
		end
	end
end

-- 数字をふわっと浮かせて消す。anchor の中心あたりに出す
local function popNumber(textValue, color, anchor)
	local gui = U.Screen.gui
	local pos = anchor.AbsolutePosition + anchor.AbsoluteSize / 2 - gui.AbsolutePosition
	local label = U.Kit.make("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(pos.X, pos.Y),
		Size = UDim2.fromOffset(160, 50),
		BackgroundTransparency = 1,
		Font = U.Kit.FONT,
		TextSize = 44,
		Text = textValue,
		TextColor3 = color,
		TextStrokeTransparency = 0,
		ZIndex = 60,
	}, gui)
	TweenService:Create(label, TweenInfo.new(0.9, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Position = UDim2.fromOffset(pos.X, pos.Y - 60),
		TextTransparency = 1,
		TextStrokeTransparency = 1,
	}):Play()
	task.delay(1, function()
		label:Destroy()
	end)
end

-- 敵ウィンドウの名前を点滅させる
local function blinkEnemy(times)
	task.spawn(function()
		for _ = 1, times do
			enemyName.TextTransparency = 0.8
			task.wait(0.06)
			enemyName.TextTransparency = 0
			task.wait(0.06)
		end
	end)
end

-- その敵の HP のバー（群れなら行、1 体なら今の窓）
local function setEnemyHPAt(idx, hp)
	local row = enemyRows[idx or 1]
	if #enemyRows > 1 and row then
		row.setHP(hp / math.max(1, row.maxHP))
	else
		setEnemyHP(hp / enemyMaxHP)
	end
end

local FX = {}
function FX.hitEnemy(fx)
	blinkEnemy(3)
	shake({ BattleScreen.enemyWin }, 8, 0.25)
	popNumber(tostring(fx.amount), U.Kit.WHITE, BattleScreen.enemyWin)
end
function FX.fire(fx)
	flash(Color3.fromRGB(255, 120, 30), 0.35, 0.5)
	blinkEnemy(4)
	shake({ BattleScreen.enemyWin }, 10, 0.35)
	popNumber(tostring(fx.amount), Color3.fromRGB(255, 170, 60), BattleScreen.enemyWin)
end
function FX.hitPlayer(fx)
	local heavy = fx.heavy
	flash(Color3.fromRGB(200, 0, 0), heavy and 0.3 or 0.6, heavy and 0.5 or 0.3)
	shake(
		{ BattleScreen.message, BattleScreen.commands, BattleScreen.enemyWin, U.Hud.panel },
		heavy and 18 or 8,
		heavy and 0.5 or 0.25
	)
	popNumber(tostring(fx.amount), Color3.fromRGB(255, 90, 90), U.Hud.panel)
end
function FX.heal(fx)
	flash(Color3.fromRGB(80, 255, 120), 0.75, 0.4)
	popNumber("+" .. fx.amount, Color3.fromRGB(120, 255, 140), U.Hud.panel)
end
function FX.charge()
	-- 敵ウィンドウの枠が赤く脈打つ
	task.spawn(function()
		for _ = 1, 3 do
			TweenService
				:Create(enemyStroke, TweenInfo.new(0.15), { Color = Color3.fromRGB(255, 80, 40), Thickness = 6 })
				:Play()
			task.wait(0.15)
			TweenService:Create(enemyStroke, TweenInfo.new(0.15), { Color = U.Kit.WHITE, Thickness = 3 }):Play()
			task.wait(0.15)
		end
	end)
	shake({ BattleScreen.enemyWin }, 4, 0.9)
end
function FX.defeat(fx)
	if fx.boss then
		-- ボス：白く光って大きくゆれ、名前が点滅してからゆっくり消える
		U.Screen.countFx("bossDefeat")
		flash(Color3.new(1, 1, 1), 0.1, 1.2)
		shake({ BattleScreen.message, BattleScreen.commands, BattleScreen.enemyWin, U.Hud.panel }, 20, 0.9)
		task.spawn(function()
			blinkEnemy(8)
			task.wait(1)
			TweenService:Create(enemyName, TweenInfo.new(1.2), { TextTransparency = 1 }):Play()
		end)
		return
	end
	local row = #enemyRows > 1 and enemyRows[fx.e or 1]
	if row then
		-- 群れ: 倒した敵の行を薄くする
		TweenService:Create(row.name, TweenInfo.new(0.6), { TextTransparency = 0.75 }):Play()
		row.bar.Visible = false
		return
	end
	TweenService:Create(enemyName, TweenInfo.new(0.6), { TextTransparency = 1 }):Play()
end

local function playFx(fx)
	local fn = fx and FX[fx.kind]
	if not fn then
		return
	end
	U.Screen.countFx(fx.kind) -- 検証用に、出した演出の回数を記録しておく
	if fx.kind == "hitEnemy" or fx.kind == "fire" then
		U.BattleCamera.punch() -- 攻撃・呪文のときはカメラを少し敵に寄せる
	end
	if fx.hp then
		setEnemyHPAt(fx.e, fx.hp)
	end
	fn(fx)
end

---------------------------------------------------------------- メッセージ
-- メッセージを一行ずつ表示（最新の BattleScreen.maxLines 行を残す。窓の高さに合わせて Layout が決める）。
-- 行は文字列か { text, fx, st }
local lines = {}
local function pushLines(newLines)
	for _, l in ipairs(newLines) do
		local isTable = typeof(l) == "table"
		table.insert(lines, isTable and l.text or l)
		while #lines > BattleScreen.maxLines do
			table.remove(lines, 1)
		end
		msgText.Text = table.concat(lines, "\n")
		-- この行の時点の数値で HUD を描きなおす
		if isTable and l.st then
			U.Hud.setDisplayStats(l.st)
		end
		if isTable then
			playFx(l.fx)
		end
		-- 次の行まで待つ。押されたら切り上げる（演出が見えるよう少しだけ待つ）
		skipLine = false
		local t = 0
		while t < Config.MessageDelay do
			if skipLine then
				skipLine = false
				skipCount += 1
				task.wait(0.12)
				break
			end
			t += task.wait()
		end
	end
end

-- メッセージを先に進める（画面を押した・キーを押したとき。検証係からも使う）
function BattleScreen.skip()
	if BattleScreen.frame.Visible then
		skipLine = true
	end
end
function BattleScreen.skipCount()
	return skipCount
end

-- サーバーからのイベントは順番に処理する（メッセージが追い越さないように）
local queue = {}
local running = false
local function enqueue(fn)
	table.insert(queue, fn)
	if running then
		return
	end
	running = true
	task.spawn(function()
		while #queue > 0 do
			local job = table.remove(queue, 1)
			if job then
				job()
			end
		end
		running = false
	end)
end

-- ボスを倒したあと、崩れ落ちるところをカメラで見せる（HUD は隠す）。約5秒
local function bossCinematic(boss)
	local gui = U.Screen.gui
	local camera = workspace.CurrentCamera
	if not boss or not boss.Parent then
		return
	end
	U.Screen.countFx("bossCinematic")
	local target = boss:GetPivot().Position
	-- ボスの正面（入口側 +Z）の斜め上から見下ろす
	local view = CFrame.lookAt(target + Vector3.new(12, 8, 30), target + Vector3.new(0, 3, 0))
	gui.Enabled = false
	camera.CameraType = Enum.CameraType.Scriptable
	TweenService:Create(camera, TweenInfo.new(0.8, Enum.EasingStyle.Quad), { CFrame = view }):Play()
	task.wait(5)
	camera.CameraType = Enum.CameraType.Custom
	-- その間にエンディングが始まっていたら、元の画面は出さない（エンディング側が戻す）
	if not player:GetAttribute("InEnding") and not player.PlayerGui:FindFirstChild("Ending") then
		gui.Enabled = true
	end
end

-- 戦闘を閉じて、HUD を属性の値に戻す
local function closeBattle()
	BattleScreen.frame.Visible = false
	U.BattleCamera.stop() -- 元のカメラに戻す
	U.BattleStage.leave() -- 戦闘の場所を片づける
	U.Hud.setDisplayStats(nil)
	closeSubMenu()
end

---------------------------------------------------------------- 画面づくり
function BattleScreen.init()
	local Kit = U.Kit
	local gui = U.Screen.gui
	local battle = Kit.make(
		"Frame",
		{ Name = "Battle", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Visible = false, ZIndex = 5 },
		gui
	)
	BattleScreen.frame = battle
	-- 窓の無い所（主人公と敵が映る所）を押すと、メッセージが先に進む。窓より奥に置く
	local skipArea = Kit.make("TextButton", {
		Name = "SkipArea",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = "",
		AutoButtonColor = false,
		ZIndex = 0,
	}, battle)
	skipArea.Activated:Connect(function()
		BattleScreen.skip()
	end)
	game:GetService("UserInputService").InputBegan:Connect(function(input, processed)
		if processed then
			return
		end
		local k = input.KeyCode
		if k == Enum.KeyCode.Space or k == Enum.KeyCode.Return or k == Enum.KeyCode.ButtonA then
			BattleScreen.skip()
		end
	end)
	-- 全滅したときに画面を真っ暗にする板（いちばん手前）
	blackout = Kit.make("Frame", {
		Name = "Blackout",
		Size = UDim2.new(1, 600, 1, 600),
		Position = UDim2.fromOffset(-300, -300),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = 100,
		Visible = false,
	}, gui)
	-- 少し暗くする背景（安全領域の外まではみ出させて、画面全体を覆う）。景色はぼかすので、暗さは弱め
	Kit.make("Frame", {
		Name = "Dim",
		Size = UDim2.new(1, 600, 1, 600),
		Position = UDim2.fromOffset(-300, -300),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.75,
		BorderSizePixel = 0,
		ZIndex = 0,
	}, battle)

	-- 敵の名前とHP（左上。戦闘中はチャット欄を隠すので空いている）。
	-- 戦闘中の窓の配置: 上に敵の名前とメッセージ、下に主人公のステータス（HUD）とコマンド。
	-- 真ん中は主人公と敵を映すためにあけておく（位置と大きさは Layout が決める）
	local enemyWin =
		Kit.window({ Name = "EnemyWin", Size = UDim2.fromOffset(320, 76), Position = UDim2.fromOffset(16, 16) }, battle)
	BattleScreen.enemyWin = enemyWin
	enemyName = Kit.text(
		{ Size = UDim2.new(1, 0, 0, 30), TextSize = 26, TextXAlignment = Enum.TextXAlignment.Center },
		enemyWin
	)
	setEnemyHP = Kit.bar(
		Color3.fromRGB(230, 70, 70),
		{ Size = UDim2.new(1, 0, 0, 14), Position = UDim2.fromOffset(0, 38) },
		enemyWin
	)
	enemyStroke = enemyWin:FindFirstChildOfClass("UIStroke")
	-- 群れのときの行（名前と HP のバー）
	enemyRowsFrame = Kit.make("Frame", {
		Name = "Rows",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Visible = false,
	}, enemyWin)
	Kit.make("UIListLayout", { Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.LayoutOrder }, enemyRowsFrame)

	-- メッセージウィンドウ（上。敵の名前の右）
	local msgWin = Kit.window(
		{ Name = "Message", Size = UDim2.new(1, -300, 0, 210), Position = UDim2.new(0, 16, 1, -226) },
		battle
	)
	BattleScreen.message = msgWin
	msgText = Kit.text({
		Size = UDim2.fromScale(1, 1),
		TextYAlignment = Enum.TextYAlignment.Top,
		TextWrapped = true,
		TextSize = 24,
		LineHeight = 1.15,
		Text = "",
	}, msgWin)
	BattleScreen.messageText = msgText
	-- メッセージの窓を押しても先に進む
	local msgTap = Kit.make("TextButton", {
		Name = "Tap",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = "",
		AutoButtonColor = false,
	}, msgWin)
	msgTap.Activated:Connect(function()
		BattleScreen.skip()
	end)

	-- コマンドウィンドウ（右下）
	local cmdWin = Kit.window(
		{ Name = "Commands", Size = UDim2.fromOffset(260, 210), Position = UDim2.new(1, -276, 1, -226) },
		battle
	)
	BattleScreen.commands = cmdWin
	-- 仲間がいるとき、コマンド欄の上に「〇〇のコマンド」（位置は Layout が決める）
	turnLabel = Kit.text({
		Name = "TurnLabel",
		AnchorPoint = Vector2.new(1, 1),
		Size = UDim2.fromOffset(260, 26),
		TextSize = 20,
		TextColor3 = Kit.GOLD,
		TextXAlignment = Enum.TextXAlignment.Right,
		TextStrokeTransparency = 0.3,
		Text = "",
		Visible = false,
	}, battle)
	BattleScreen.turnLabel = turnLabel
	BattleScreen.commandList =
		Kit.make("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, cmdWin)
	addCommand(1, "戦う", "attack")
	addCommand(2, "呪文", "skill")
	addCommand(3, "道具", "item")
	addCommand(4, "防御", "defend")
	runBtn = addCommand(5, "逃げる", "run")

	-- 呪文・道具の一覧（開くとコマンド欄と同じ場所・大きさで出る）。上に見出しと「戻る」
	local sub = Kit.window({ Name = "SubMenu", Visible = false }, battle)
	BattleScreen.subMenu = sub
	subTitle = Kit.text({ Size = UDim2.new(1, -90, 0, 30), TextSize = 22, TextColor3 = Kit.GOLD, Text = "" }, sub)
	local back = Kit.make("TextButton", {
		Name = "Back",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, -4),
		Size = UDim2.fromOffset(84, 40),
		BackgroundColor3 = Color3.fromRGB(35, 35, 70),
		Font = Kit.FONT,
		TextSize = 20,
		TextColor3 = Kit.WHITE,
		Text = "戻る",
	}, sub)
	Kit.make("UICorner", { CornerRadius = UDim.new(0, 6) }, back)
	back.Activated:Connect(closeSubMenu)
	subList = Kit.make("ScrollingFrame", {
		Name = "List",
		Position = UDim2.fromOffset(0, 40),
		Size = UDim2.new(1, 0, 1, -40),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 6,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
	}, sub)
	Kit.make("UIListLayout", { Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.LayoutOrder }, subList)

	-- 画面全体を一瞬染める板（戦闘画面のいちばん上）
	flashPanel = Kit.make("Frame", {
		Name = "Flash",
		Size = UDim2.new(1, 600, 1, 600),
		Position = UDim2.fromOffset(-300, -300),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = 50,
	}, battle)

	battle:GetPropertyChangedSignal("Visible"):Connect(U.QuestTracker.refresh)

	BattleStart.OnClientEvent:Connect(function(info)
		enqueue(function()
			lines = {}
			msgText.Text = ""
			enemyName.Text = info.name
			enemyName.TextTransparency = 0
			BattleScreen.setEnemies(info.enemies or { { name = info.name, hp = info.hp, maxHP = info.maxHP } })
			U.Hud.setDisplayStats(info.st)
			enemyMaxHP = info.maxHP
			enemyName.TextColor3 = info.boss and Color3.fromRGB(255, 120, 90) or Kit.WHITE
			currentBattleIsBoss = info.boss == true
			actors = info.actors or { { id = U.Hud.leader, name = player.DisplayName } }
			currentEnemyModel = info.model
			runBtn.TextColor3 = info.noRun and Color3.fromRGB(150, 150, 150) or Kit.WHITE
			setEnemyHP(info.hp / info.maxHP)
			closeSubMenu()
			U.Shop.close()
			setCommandsEnabled(false)
			-- 光ってから幕が閉じ、幕の裏で戦闘の画面とカメラに切り替える
			U.BattleCamera.transition(function()
				battle.Visible = true
				Kit.setChatVisible(false)
				GuiService.TouchControlsEnabled = false -- スティックやジャンプボタンがコマンドに重ならないように
				-- 戦闘の場所を作って二人の写しを置く（作れなければフィールドのまま）
				local members = {}
				for i, a in ipairs(actors) do
					if i > 1 then
						table.insert(members, a.id)
					end
				end
				local types = {}
				for _, e in ipairs(info.enemies or {}) do
					table.insert(types, e.type)
				end
				local stage = U.BattleStage.enter(info.stage, info.model, members, types)
				if stage then
					U.BattleCamera.start(stage.enemy, stage.actor)
				else
					U.BattleCamera.start(info.model)
				end
			end, info.boss == true)
			-- 群れなら「〇〇たちが現れた！」
			local who = (info.enemies and #info.enemies > 1) and (info.enemies[1].name .. "たち") or info.name
			pushLines({ info.boss and (who .. "が立ちはだかった！") or (who .. "が現れた！") })
			setCommandsEnabled(true)
		end)
	end)

	BattleUpdate.OnClientEvent:Connect(function(data)
		enqueue(function()
			pushLines(data.log)
			if data.enemies and #enemyRows > 1 then
				enemyList = data.enemies
				for i, e in ipairs(data.enemies) do
					setEnemyHPAt(i, e.hp)
				end
			else
				if data.enemies then
					enemyList = data.enemies
				end
				setEnemyHP(data.enemyHP / data.enemyMaxHP)
			end
			if #data.log > 0 then
				setCommandsEnabled(true)
			end
		end)
	end)

	BattleEnd.OnClientEvent:Connect(function(data)
		enqueue(function()
			pushLines(data.log)
			task.wait(0.8)
			if data.result == "lose" then
				-- 全滅：画面を暗くして、サーバーが復活させる（全回復・スポーン地点へ）のを待ってから明るくする
				blackout.Visible = true
				TweenService:Create(blackout, TweenInfo.new(0.8), { BackgroundTransparency = 0 }):Play()
				task.wait(0.9)
				local t = os.clock()
				while player:GetAttribute("Downed") and os.clock() - t < 6 do
					task.wait(0.1)
				end
				closeBattle()
				task.wait(0.3)
				local fade = TweenService:Create(blackout, TweenInfo.new(1), { BackgroundTransparency = 1 })
				fade:Play()
				fade.Completed:Connect(function()
					blackout.Visible = false
				end)
			end
			closeBattle()
			Kit.setChatVisible(true)
			GuiService.TouchControlsEnabled = true
			setCommandsEnabled(false)
			if data.result == "win" and currentBattleIsBoss then
				bossCinematic(currentEnemyModel)
			end
		end)
	end)
end

-- 戦闘の画面が、届いたものを全部出し終わったか（検証で、次の検証の前に待つ）
function BattleScreen.idle()
	return not running and #queue == 0
end

return BattleScreen
