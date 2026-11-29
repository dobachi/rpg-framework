-- シナリオ検証のクライアント側の係（Studio のテストプレイでだけ、Harness がプレイヤーに配る）。
-- サーバーから TestBridge（RemoteFunction）で頼まれたことをして、結果を返す。
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GuiService = game:GetService("GuiService")

local player = Players.LocalPlayer
local bridge = ReplicatedStorage:WaitForChild("TestBridge")
local Remotes = ReplicatedStorage:WaitForChild("RPG"):WaitForChild("Remotes")
local gui = player:WaitForChild("PlayerGui"):WaitForChild("RPG")

local actions = {}

---------------------------------------------------------------- 会話窓の自動の送り
-- オンの間、会話窓の文章を送り、選択肢は choices の順に選ぶ（無くなったら1番目）。見た文章を記録する
local UI = require(player:WaitForChild("PlayerScripts"):WaitForChild("UI"))
local autoDialog, autoChoices, dialogLog = true, {}, {}
task.spawn(function()
	local lastSeq = 0
	while true do
		task.wait(0.1)
		local MW = UI.MessageWindow
		if MW and MW.frame then
			local st = MW.state()
			if st.waiting and st.seq ~= lastSeq then
				lastSeq = st.seq
				table.insert(dialogLog, { kind = st.kind, speaker = st.speaker, text = st.text, choices = st.choices })
			end
			if autoDialog and st.waiting then
				if st.kind == "choice" then
					MW.reply(autoChoices[1] or 1)
					if not MW.state().waiting or MW.state().seq ~= st.seq then
						table.remove(autoChoices, 1)
					end
				else
					MW.reply(nil)
				end
			end
		end
	end
end)
-- 自動の送りを切り替える。choices を渡すと、選択肢でその順に選ぶ
function actions.dialogAuto(on, choices)
	autoDialog = on
	autoChoices = choices or {}
	return true
end
function actions.dialogLogStart()
	dialogLog = {}
	return true
end
function actions.dialogLog()
	return dialogLog
end
function actions.dialogState()
	task.wait(0.3)
	return UI.MessageWindow.state()
end
-- 会話窓を手で送る・選ぶ（自動がオフのとき）
function actions.dialogReply(choice)
	task.wait(0.3)
	return UI.MessageWindow.reply(choice)
end
-- いまの会話の番号に、わざと違う返事を送る（サーバーが無視するか調べる）
function actions.dialogForge(kind)
	local st = UI.MessageWindow.state()
	if kind == "wrongSeq" then
		Remotes.EventReply:FireServer(st.seq + 1000, nil)
	elseif kind == "badChoice" then
		Remotes.EventReply:FireServer(st.seq, 99)
	elseif kind == "fraction" then
		Remotes.EventReply:FireServer(st.seq, 1.5)
	elseif kind == "string" then
		Remotes.EventReply:FireServer("x", "y")
	end
	task.wait(0.3)
	return true
end

---------------------------------------------------------------- 戦闘コマンドの自動送信
-- サーバーが属性 TestCmd に入れたコマンドを、戦闘中 0.6 秒ごとに送る
local driverOn = false
function actions.driver(on)
	driverOn = on
	if on then
		task.spawn(function()
			while driverOn do
				task.wait(0.6)
				local c = player:GetAttribute("TestCmd")
				if player:GetAttribute("InBattle") and c and c ~= "" then
					Remotes.BattleCommand:FireServer(c)
				end
			end
		end)
	end
	return true
end

function actions.fire(cmd)
	Remotes.BattleCommand:FireServer(cmd)
	return true
end

-- 戦闘の呪文・道具の一覧を開く／閉じる／中身を見る
function actions.subMenu(kind)
	task.wait(0.2)
	if kind then
		UI.BattleScreen.openSubMenu(kind)
	else
		UI.BattleScreen.closeSubMenu()
	end
	task.wait(0.2)
	local st = UI.BattleScreen.subMenuState()
	st.commandsVisible = gui.Battle.Commands.Visible
	return st
end

-- フィールドのメニュー: 開く（page）・様子・項目を押す・閉じる・サーバーに直接頼む（偽の頼みを調べる）
function actions.menuOpen(page)
	UI.MenuScreen.open(page)
	task.wait(0.3)
	return UI.MenuScreen.state()
end
function actions.menuPress(id)
	local ok = UI.MenuScreen.press(id)
	task.wait(0.5)
	local st = UI.MenuScreen.state()
	st.pressed = ok
	return st
end
function actions.menuClose()
	UI.MenuScreen.close()
	task.wait(0.2)
	return UI.MenuScreen.state()
end
function actions.menuState()
	task.wait(0.2)
	local st = UI.MenuScreen.state()
	st.buttonVisible = gui.MenuButton.Visible
	return st
end
function actions.menuRaw(req)
	task.wait(0.3) -- サーバーの連打よけの間隔より空ける
	return Remotes.MenuAction:InvokeServer(req)
end

-- 戦闘の画面が、届いたものを全部出し終わるまで待つ（前の検証の残りが次の検証に混ざらないように）
function actions.waitIdle(timeout)
	local t = os.clock()
	while not UI.BattleScreen.idle() and os.clock() - t < (timeout or 30) do
		task.wait(0.2)
	end
	return UI.BattleScreen.idle()
end

-- 戦闘のコマンドを押せるようになるまで待つ（切り替わりの演出と最初のメッセージの後）
function actions.waitBattleReady(timeout)
	local t = os.clock()
	while not UI.BattleScreen.isReady() and os.clock() - t < (timeout or 10) do
		task.wait(0.1)
	end
	return UI.BattleScreen.isReady()
end

-- 戦闘のコマンドを、画面で押したのと同じように一人分決める（仲間がいれば次の人へ）・いま選んでいる人
function actions.battleChoose(cmd)
	UI.BattleScreen.choose(cmd)
	task.wait(0.2)
	return UI.BattleScreen.turnState()
end
function actions.turnState()
	return UI.BattleScreen.turnState()
end
-- 戦闘のコマンドを押して、出てきた一覧（相手を選ぶなど）の中身を返す
function actions.battlePress(cmd)
	UI.BattleScreen.press(cmd)
	task.wait(0.3)
	return UI.BattleScreen.subMenuState()
end
-- 敵の窓の行（群れのとき）: { { name, transparency } }
function actions.enemyRows()
	local out = {}
	local rows = gui.Battle.EnemyWin:FindFirstChild("Rows")
	for _, f in ipairs(rows and rows:GetChildren() or {}) do
		if f:IsA("Frame") then
			local t = f:FindFirstChildOfClass("TextLabel")
			table.insert(out, { name = t and t.Text, faded = t and t.TextTransparency > 0.5 })
		end
	end
	table.sort(out, function(a, b)
		return a.name < b.name
	end)
	return out
end
-- 戦闘のメッセージを先に進める（画面を押したのと同じ）・進めた回数
function actions.skip()
	UI.BattleScreen.skip()
	return true
end
function actions.skipCount()
	return UI.BattleScreen.skipCount()
end
-- フィールドの表（左上）の様子。collapse を渡すと畳む／戻す
function actions.hud(collapse)
	if collapse ~= nil then
		UI.Hud.setCollapsed(collapse)
	end
	task.wait(0.3)
	return UI.Hud.fieldState()
end
-- HP のバーの色の名前（ok / low / zero）
function actions.hpColors()
	task.wait(0.3)
	return UI.Hud.hpBarColors()
end

-- 戦闘のカメラの様子（カメラの種類・敵の方を向いているか・ぼかし）
function actions.battleView()
	return UI.BattleCamera.state()
end
-- 戦闘の場所を試しに作って、できたか（部品の数）を返し、片づける
function actions.tryStage(id)
	local st = UI.BattleStage.enter(id, nil)
	local n = 0
	if st then
		for _, d in ipairs(st.model:GetDescendants()) do
			if d:IsA("BasePart") then
				n += 1
			end
		end
	end
	UI.BattleStage.leave()
	return { built = st ~= nil, parts = n, gone = workspace:FindFirstChild("BattleStage") == nil }
end

function actions.shopVisible()
	task.wait(0.3)
	return gui.Shop.Visible
end
-- 画面の後片づけ（検証の前に RunAll が呼ぶ）: メニュー・お店・一覧を閉じ、会話窓は自動送りに戻し、
-- 戦闘の画面が出し終わるのを待つ。戦闘が終わっているのにカメラや戦闘の場所が残っていたら戻す
function actions.resetUI()
	autoDialog, autoChoices = true, {}
	if UI.MenuScreen.frame.Visible then
		UI.MenuScreen.close()
	end
	UI.Shop.close()
	UI.BattleScreen.closeSubMenu()
	local t = os.clock()
	while not UI.BattleScreen.idle() and os.clock() - t < 40 do
		task.wait(0.2)
	end
	t = os.clock()
	while (gui.Battle.Visible or gui.Blackout.Visible) and os.clock() - t < 20 do
		task.wait(0.2)
	end
	if not gui.Battle.Visible then
		UI.BattleStage.leave()
		UI.BattleCamera.stop()
	end
	return true
end
function actions.closeShop()
	UI.Shop.close()
	return true
end

function actions.buy(itemId)
	Remotes.ShopBuy:FireServer(itemId)
	task.wait(0.3)
	return true
end

-- デバッグの一覧のボタンの文字（右の「強さ」の列）
function actions.debugButtonText(actionId)
	UI.DebugPanel.open("chars", require(ReplicatedStorage.RPG.Lib.GameDB).leader) -- 主人公の操作
	task.wait(0.2)
	local b = gui.DebugPanel.Actions:FindFirstChild(actionId)
	local text = b and b.Text
	gui.DebugPanel.Visible = false
	return text
end
-- デバッグメニューの分類を開いて、右の一覧を返す（close = true なら閉じる）
function actions.debugOpen(category, char)
	if category == nil then
		gui.DebugPanel.Visible = false
		task.wait(0.2)
		return UI.DebugPanel.state()
	end
	UI.DebugPanel.open(category, char)
	task.wait(0.3)
	return UI.DebugPanel.state()
end

function actions.endingDone()
	Remotes.EndingDone:FireServer()
	return true
end

function actions.fx(kind)
	return gui:GetAttribute("Fx_" .. kind) or 0
end

-- 戦闘画面と暗転が閉じるまで待つ
function actions.waitBattleClosed(timeout)
	local t = os.clock()
	task.wait(0.5)
	while (gui.Battle.Visible or gui.Blackout.Visible) and os.clock() - t < (timeout or 40) do
		task.wait(0.1)
	end
	return not gui.Battle.Visible
end

---------------------------------------------------------------- 戦闘メッセージと HUD のタイミングの記録
local rec, recOn = {}, 0
local function hudText()
	local hp, gold, exp, lv
	for _, d in ipairs(gui.HUD:GetChildren()) do
		if d:IsA("TextLabel") then
			if d.Text:find("^HP ") then
				hp = d.Text
			end
			if d.Text:find("^EXP ") then
				exp = d.Text
			end
			if d.Text:find("G ") then
				gold = d.Text:match("^(%d+)G")
			end
			if d.Text:find("Lv ") then
				lv = d.Text:match("Lv (%d+)")
			end
		end
	end
	return hp, gold, exp, lv
end
function actions.recordStart()
	rec = {}
	recOn += 1
	local my = recOn
	task.spawn(function()
		local msg = gui.Battle.Message:FindFirstChildOfClass("TextLabel")
		local lastMsg, lastPos = msg.Text, nil
		while recOn == my do
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			local pos = root and root.Position
			local jumped = lastPos and pos and (pos - lastPos).Magnitude > 10
			if msg.Text ~= lastMsg or jumped then
				lastMsg = msg.Text
				local lines = string.split(msg.Text, "\n")
				local hp, gold, exp, lv = hudText()
				table.insert(rec, {
					line = lines[#lines],
					hp = hp,
					gold = gold,
					exp = exp,
					lv = lv,
					jumped = jumped == true,
					black = gui.Blackout.Visible and gui.Blackout.BackgroundTransparency or 1,
				})
			end
			lastPos = pos
			task.wait()
		end
	end)
	return true
end
function actions.recordStop()
	recOn += 1
	return rec
end

---------------------------------------------------------------- 画面配置の判定
-- 見えているウィンドウ同士の重なり・画面外へのはみ出し・ボタンの高さ・文字のはみ出し・タッチ操作・画面の向き
function actions.layout(scene, phone)
	local area = gui.AbsoluteSize
	local out = {}
	local function check(id, cond, info)
		table.insert(
			out,
			{ ok = cond and true or false, text = ("[%s] %s%s"):format(scene, id, info and (" " .. info) or "") }
		)
	end
	local wins = {}
	for _, n in ipairs({
		"HUD",
		"HudBar",
		"Quest",
		"Notice",
		"Shop",
		"Talk",
		"MenuButton",
		"Menu",
		"DebugButton",
		"DebugPanel",
	}) do
		local w = gui:FindFirstChild(n)
		if w and w.Visible then
			table.insert(wins, w)
		end
	end
	local battle = gui:FindFirstChild("Battle")
	if battle and battle.Visible then
		for _, n in ipairs({ "EnemyWin", "Message", "Commands", "SubMenu" }) do
			if battle[n].Visible then
				table.insert(wins, battle[n])
			end
		end
	end
	local function rect(o)
		return o.AbsolutePosition - gui.AbsolutePosition, o.AbsoluteSize
	end
	for _, w in ipairs(wins) do
		local p, s = rect(w)
		check("M1 inside " .. w.Name, p.X >= -1 and p.Y >= -1 and p.X + s.X <= area.X + 1 and p.Y + s.Y <= area.Y + 1)
	end
	-- お知らせはお店の上に重ねて出すことがあるので、その組は許す。フェーズの一覧（デバッグ用）も重なってよい
	for i = 1, #wins do
		for j = i + 1, #wins do
			local a, b = wins[i], wins[j]
			local allowed = (a.Name == "Notice" and b.Name == "Shop")
				or (a.Name == "Shop" and b.Name == "Notice")
				or a.Name == "DebugPanel"
				or b.Name == "DebugPanel"
			if not allowed then
				local pa, sa = rect(a)
				local pb, sb = rect(b)
				local overlap = pa.X < pb.X + sb.X - 1
					and pb.X < pa.X + sa.X - 1
					and pa.Y < pb.Y + sb.Y - 1
					and pb.Y < pa.Y + sa.Y - 1
				check(("M1 no overlap %s-%s"):format(a.Name, b.Name), not overlap)
			end
		end
	end
	if battle and battle.Visible and phone then
		local minH = math.huge
		for _, b in ipairs(battle.Commands:GetChildren()) do
			if b:IsA("TextButton") then
				minH = math.min(minH, b.AbsoluteSize.Y)
			end
		end
		check("M2 command button height >= 40", minH >= 40, tostring(minH))
	end
	if battle and battle.Visible and battle.SubMenu.Visible then
		local minH = math.huge
		for _, b in ipairs(battle.SubMenu.List:GetChildren()) do
			if b:IsA("TextButton") then
				minH = math.min(minH, b.AbsoluteSize.Y)
			end
		end
		check("M2 menu entry height >= 40", minH >= 40, tostring(minH))
	end
	local talk = gui:FindFirstChild("Talk")
	if talk and talk.Visible then
		local minH = math.huge
		for _, b in ipairs(talk:GetDescendants()) do
			if b:IsA("TextButton") and b.Name:find("^Choice") then
				minH = math.min(minH, b.AbsoluteSize.Y)
			end
		end
		if minH < math.huge then
			check("M2 choice button height >= 40", minH >= 40, tostring(minH))
		end
	end
	local bad = {}
	for _, w in ipairs(wins) do
		for _, d in ipairs(w:GetDescendants()) do
			if
				(d:IsA("TextLabel") or d:IsA("TextButton"))
				and d.Visible
				and d.Text ~= ""
				and not d.TextScaled
				and not d.TextFits
			then
				table.insert(bad, w.Name .. "." .. d.Text:sub(1, 24))
			end
		end
	end
	check("M3 text fits", #bad == 0, table.concat(bad, " / "))
	if battle then
		-- 戦闘中とデバッグメニューを開いている間は、スティックとジャンプボタンを隠す
		local debugOpen = gui:FindFirstChild("DebugPanel") ~= nil and gui.DebugPanel.Visible
		check("M4 touch controls", GuiService.TouchControlsEnabled == not (battle.Visible or debugOpen))
	end
	check("M5 landscape", player.PlayerGui.ScreenOrientation == Enum.ScreenOrientation.LandscapeSensor)
	return out, ("%dx%d"):format(area.X, area.Y)
end

---------------------------------------------------------------- エンディング画面の判定
function actions.endingCheck()
	local pg = player.PlayerGui
	local out = {}
	local function check(id, cond, info)
		table.insert(out, { ok = cond and true or false, text = id .. (info and (" " .. info) or "") })
	end
	local t = os.clock()
	local eg
	while os.clock() - t < 45 do
		eg = pg:FindFirstChild("Ending")
		if eg and eg:GetAttribute("Ready") then
			break
		end
		task.wait(0.2)
	end
	check("E4 ending reached button", eg ~= nil and eg:GetAttribute("Ready") == true)
	if not eg then
		return out
	end
	task.wait(1.2)
	local origin, area = eg.AbsolutePosition, eg.AbsoluteSize
	local texts, bad, outside = {}, {}, {}
	for _, d in ipairs(eg.Body:GetChildren()) do
		if d:IsA("TextLabel") or d:IsA("TextButton") then
			table.insert(texts, d.Text)
			if d.Text ~= "" then
				if not d.TextFits then
					table.insert(bad, d.Text)
				end
				local p, s = d.AbsolutePosition - origin, d.AbsoluteSize
				if p.Y < 0 or p.Y + s.Y > area.Y or p.X < 0 or p.X + s.X > area.X then
					table.insert(outside, d.Text)
				end
			end
		end
	end
	local joined = table.concat(texts, "|")
	check(
		"E4 order: story → stats → おしまい → button",
		joined:find("倒れ", 1, true) ~= nil
			and joined:find("倒した魔物", 1, true) ~= nil
			and joined:find("おしまい", 1, true) ~= nil
			and texts[#texts] == "続ける"
	)
	check("E5 text fits", #bad == 0, table.concat(bad, " / "))
	check("E5 inside screen", #outside == 0, table.concat(outside, " / "))
	check("E5 button >= 44px", eg.Body.Continue.AbsoluteSize.Y >= 44)
	check(
		"E4 main gui hidden, touch off",
		pg.RPG.Enabled == false and GuiService.TouchControlsEnabled == false,
		("rpgEnabled=%s touch=%s"):format(tostring(pg.RPG.Enabled), tostring(GuiService.TouchControlsEnabled))
	)
	return out
end

-- エンディング画面が閉じて、元の画面に戻ったか（戦闘画面が閉じるのを待つこともあるので、5秒まで待つ）
function actions.endingClosed()
	local pg = player.PlayerGui
	local function closed()
		return pg:FindFirstChild("Ending") == nil and pg.RPG.Enabled == true and GuiService.TouchControlsEnabled == true
	end
	local t = os.clock()
	while not closed() and os.clock() - t < 5 do
		task.wait(0.1)
	end
	return closed()
end

bridge.OnClientInvoke = function(action, ...)
	local fn = actions[action]
	if not fn then
		error("unknown test action: " .. tostring(action))
	end
	return fn(...)
end
bridge:InvokeServer("ready") -- サーバーに「準備できた」を知らせる
