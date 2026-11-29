-- イベントの部品（RPG ツクール方式）。Data/Events のイベントを、きっかけ（Talk・Touch・Autorun）に応じて実行する。
-- ページの選び方は Lib/EventPages、条件の判定は Lib/Conditions、コマンドの実行は Lib/Interpreter。
-- ここでは実際の操作（会話窓・お金・アイテム…）を用意し、会話の返事を確かめる
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local S = require(script.Parent)
local RPG = ReplicatedStorage:WaitForChild("RPG")
local Config = require(RPG:WaitForChild("Config"))
local Data = RPG:WaitForChild("Data")
local EventDefs = require(Data:WaitForChild("Events"))
local CommonEvents = require(Data:WaitForChild("CommonEvents"))
local Quests = require(Data:WaitForChild("Quests"))
local Lib = RPG:WaitForChild("Lib")
local Conditions = require(Lib:WaitForChild("Conditions"))
local EventPages = require(Lib:WaitForChild("EventPages"))
local Interpreter = require(Lib:WaitForChild("Interpreter"))
local Remotes = RPG:WaitForChild("Remotes")
local EventMessage = Remotes:WaitForChild("EventMessage")
local EventReply = Remotes:WaitForChild("EventReply")

local Events = {}

-- いま使えるイベント（Data/Events ＋ 検証で足したもの）
local defs = table.clone(EventDefs)

-- 実行中のイベント: [player] = { id, seq, choices, reply, aborted }
local running = {}
local seqCounter = 0
-- Touch: 前回範囲の中にいたか [player][id]。Autorun: 前回実行したページの番号 [player][id]
local inside = {}
local autoDone = {}

---------------------------------------------------------------- 状態の読み方
local function questState(player, questId)
	return S.Quests.stateOf(player, questId)
end

local function itemCount(player, itemId)
	return S.PlayerData.itemCount(player, itemId)
end

local function stateFor(player, eventId): Conditions.State
	return {
		flag = function(name)
			return S.GameState.flag(player, name)
		end,
		var = function(name)
			return S.GameState.var(player, name)
		end,
		selfFlag = function(letter)
			return S.GameState.selfFlag(player, eventId, letter)
		end,
		itemCount = function(id)
			return itemCount(player, id)
		end,
		gold = function()
			return player:GetAttribute("Gold")
		end,
		level = function()
			return player:GetAttribute("Level")
		end,
		questState = function(id)
			return questState(player, id)
		end,
		result = function()
			return nil
		end,
		inParty = function(id)
			return S.Party.has(player, id)
		end,
		anyDead = function()
			return #S.Party.deadList(player) > 0
		end,
		full = function()
			return S.Party.allFull(player) -- 主人公と仲間が満タン
		end,
	}
end

-- いま有効なページと番号（なければ nil）
function Events.activePage(player, eventId)
	local def = defs[eventId]
	if not def then
		return nil, nil
	end
	local state = stateFor(player, eventId)
	return EventPages.active(def.Pages or {}, function(conds)
		return Conditions.evaluate(conds, state)
	end)
end

---------------------------------------------------------------- 文章の差し込み
-- {name} 名前 / {gold} お金 / {var:名前} 変数 / {progress:クエストId}「題名　2/3」/ {reviveCost} 教会で生き返らせる代金
local function expand(player, text)
	text = text:gsub("{reviveCost}", function()
		return tostring(S.Party.reviveCost(player))
	end)
	text = text:gsub("{name}", function()
		return player.DisplayName
	end)
	text = text:gsub("{gold}", function()
		return tostring(player:GetAttribute("Gold"))
	end)
	text = text:gsub("{var:([%w_]+)}", function(name)
		return tostring(S.GameState.var(player, name))
	end)
	text = text:gsub("{progress:([%w_]+)}", function(id)
		local idx = S.Quests.indexOf(id)
		local q = idx and Quests[idx]
		if not q then
			return "?"
		end
		local st = questState(player, id)
		local n = (st == "active") and player:GetAttribute("QuestCount") or (st == "none" and 0 or q.Count)
		return ("%s　%d/%d"):format(q.Title, n, q.Count)
	end)
	return text
end

---------------------------------------------------------------- 会話窓とのやりとり
-- 会話窓に出して、返事（送る・選ぶ）を待つ。返事が無いまま時間切れ・中断なら nil
local function ask(player, msg, choices)
	local r = running[player]
	if not r or r.aborted then
		return nil
	end
	seqCounter += 1
	r.seq = seqCounter
	r.choices = choices
	r.reply = nil
	msg.seq = r.seq
	EventMessage:FireClient(player, msg)
	local t0 = os.clock()
	while r.reply == nil do
		if r.aborted or not player.Parent then
			return nil
		end
		if os.clock() - t0 > Config.Event.ReplyTimeout then
			r.aborted = true
			return nil
		end
		task.wait(0.05)
	end
	return r.reply
end

-- 返事を受け取る。いまの会話の番号と、選択肢の範囲を確かめる。合わないもの・2回目以降は無視する
local function onReply(player, seq, choice)
	local r = running[player]
	if not r or r.reply ~= nil or typeof(seq) ~= "number" or seq ~= r.seq then
		return
	end
	if r.choices > 0 then
		if typeof(choice) ~= "number" or choice % 1 ~= 0 or choice < 1 or choice > r.choices then
			return
		end
		r.reply = choice
	else
		r.reply = 0
	end
	r.seq = -1 -- 同じ番号の返事が続けて来ても受け付けない
end

---------------------------------------------------------------- アイテム
-- 持ち物に入れる（武器・防具は、何も装備していなければ装備する）
local function giveItem(player, itemId, count)
	local kind = S.PlayerData.db.find(itemId)
	if not kind then
		warn(("[Events] 知らないアイテム %s"):format(tostring(itemId)))
		return
	end
	S.PlayerData.addItem(player, itemId, count)
	local slot = (kind == "weapon" and "Weapon") or (kind == "armor" and "Armor") or nil
	if slot and player:GetAttribute(slot) == "" then
		S.PlayerData.equip(player, slot, itemId)
	end
end

---------------------------------------------------------------- 実行
local function makeCtx(player, eventId, def): Interpreter.Ctx
	local function say(speaker, text)
		if speaker == nil then
			speaker = def.Speaker
		end
		ask(player, { kind = "text", speaker = (speaker ~= "" and speaker or nil), text = expand(player, text) }, 0)
	end
	return {
		state = stateFor(player, eventId),
		text = say,
		choice = function(options)
			return ask(player, { kind = "choice", choices = options }, #options) or 0
		end,
		setFlag = function(name, value)
			S.GameState.setFlag(player, name, value)
		end,
		setVar = function(name, value)
			S.GameState.setVar(player, name, value)
		end,
		setSelfFlag = function(letter, value)
			S.GameState.setSelfFlag(player, eventId, letter, value)
		end,
		giveGold = function(amount)
			S.PlayerData.setGold(player, player:GetAttribute("Gold") + amount)
		end,
		takeGold = function(amount)
			local gold = player:GetAttribute("Gold")
			if gold < amount then
				return false
			end
			S.PlayerData.setGold(player, gold - amount)
			return true
		end,
		giveItem = function(id, count)
			giveItem(player, id, count)
		end,
		takeItem = function(id, count)
			return S.PlayerData.removeItem(player, id, count)
		end,
		giveExp = function(amount)
			local lines = {}
			S.PlayerData.addExp(player, amount, lines)
			if #lines > 0 then
				say("", table.concat(lines, "\n"))
			end
		end,
		heal = function()
			S.States.clear(player) -- 全回復は状態も治す（宿屋など）
			S.Party.healAll(player) -- 主人公と仲間
		end,
		startQuest = function(id)
			local q = S.Quests.start(player, id)
			if q then
				say("", ("クエスト「%s」を受けた！"):format(q.Title))
			end
		end,
		completeQuest = function(id)
			local lines = S.Quests.complete(player, id)
			if lines and #lines > 0 then
				say("", table.concat(lines, "\n"))
			end
		end,
		openShop = function(id)
			S.Town.openShop(player, id)
		end,
		commonEvent = function(id)
			return CommonEvents[id]
		end,
		warp = function(target)
			S.Areas.warp(player, target)
		end,
		setRespawn = function(target)
			S.Areas.setRespawn(player, target)
		end,
		addMember = function(id)
			return (S.Party.add(player, id))
		end,
		removeMember = function(id)
			return S.Party.remove(player, id)
		end,
		revive = function()
			return S.Party.churchRevive(player)
		end,
		ending = function()
			if not player:GetAttribute("Cleared") then
				S.Story.startEnding(player)
			end
		end,
		wait = function(seconds)
			task.wait(math.clamp(tonumber(seconds) or 0, 0, 10))
		end,
		warn = function(message)
			warn(("[Events] %s: %s"):format(eventId, message))
		end,
		aborted = function()
			local r = running[player]
			return r == nil or r.aborted or not player.Parent
		end,
	}
end

-- イベントを始められる状態か（戦闘中・エンディング中・全滅の復活待ち・別のイベント中は始めない）
function Events.canStart(player)
	return running[player] == nil
		and player:GetAttribute("DataLoaded") == true
		and not S.Battle.isInBattle(player)
		and not player:GetAttribute("InEnding")
		and not player:GetAttribute("Downed")
end

-- イベントを実行し、終わるまで待つ。実行したら true
function Events.run(player, eventId)
	if not Events.canStart(player) then
		return false
	end
	local page = Events.activePage(player, eventId)
	if not page or not page.Commands or #page.Commands == 0 then
		return false
	end
	running[player] = { id = eventId, seq = -1, choices = 0, reply = nil, aborted = false }
	player:SetAttribute("InEvent", true)
	S.PlayerData.setFrozen(player, true)
	local ok, err = pcall(Interpreter.run, page.Commands, makeCtx(player, eventId, defs[eventId]))
	if not ok then
		warn(("[Events] %s の実行中にエラー: %s"):format(eventId, tostring(err)))
	end
	running[player] = nil
	if player.Parent then
		EventMessage:FireClient(player, { kind = "close" })
		player:SetAttribute("InEvent", false)
		if not player:GetAttribute("InEnding") then
			S.PlayerData.setFrozen(player, false)
		end
	end
	return true
end

-- 実行中のイベントを中断する（デバッグでフェーズを切り替えたときなど）
function Events.abort(player)
	local r = running[player]
	if r then
		r.aborted = true
	end
end

-- いま実行中のイベントの Id（検証用）
function Events.current(player)
	local r = running[player]
	return r and r.id
end

-- 状態をはじめに戻したとき、Touch と Autorun の記録も消す
function Events.forget(player)
	inside[player] = nil
	autoDone[player] = nil
end

---------------------------------------------------------------- きっかけ
-- "Village.Elder" のような道筋から、workspace の中の物を探す
local function findTarget(path)
	local node = workspace
	for _, name in ipairs(string.split(path, ".")) do
		node = node:WaitForChild(name, 10)
		if not node then
			return nil
		end
	end
	return node
end

-- Talk: 相手に ProximityPrompt を付け（あればそれを使い）、押されたらイベントを実行する
local function attachTalk(eventId, def)
	task.spawn(function()
		local target = findTarget(def.Target)
		if not target then
			warn(("[Events] %s の相手 %s が見つからない"):format(eventId, tostring(def.Target)))
			return
		end
		local holder = target:IsA("Model") and target.PrimaryPart or target
		local prompt = holder:FindFirstChild("Prompt")
		if not prompt then
			prompt = Instance.new("ProximityPrompt")
			prompt.Name = "Prompt"
			prompt.MaxActivationDistance = 12
			prompt.HoldDuration = 0
			prompt.RequiresLineOfSight = false
			prompt.ActionText = "話す"
			prompt.Parent = holder
		end
		if def.Prompt then
			prompt.ActionText = def.Prompt.Action or prompt.ActionText
			prompt.ObjectText = def.Prompt.Object or prompt.ObjectText
		end
		prompt.Triggered:Connect(function(player)
			if defs[eventId] == def then
				Events.run(player, eventId)
			end
		end)
	end)
end

local function inRegion(pos, region)
	local d = pos - region.Center
	local h = region.Size / 2
	return math.abs(d.X) <= h.X and math.abs(d.Y) <= h.Y and math.abs(d.Z) <= h.Z
end

-- Touch（範囲に入った瞬間）と Autorun（有効なページが変わったら1回）を調べる
local function checkPlayer(player)
	if not player:GetAttribute("DataLoaded") then
		return
	end
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	inside[player] = inside[player] or {}
	autoDone[player] = autoDone[player] or {}
	for id, def in pairs(defs) do
		if def.Trigger == "Touch" and def.Region and root then
			local now = inRegion(root.Position, def.Region)
			if now and not inside[player][id] and Events.canStart(player) then
				task.spawn(Events.run, player, id)
			end
			inside[player][id] = now
		elseif def.Trigger == "Autorun" then
			local page, index = Events.activePage(player, id)
			if not page then
				autoDone[player][id] = nil
			elseif autoDone[player][id] ~= index and Events.canStart(player) then
				autoDone[player][id] = index
				task.spawn(Events.run, player, id)
			end
		end
	end
end

-- 検証用：イベントを足す・消す（Studio の検証からだけ使う）
function Events.register(eventId, def)
	defs[eventId] = def
	if def.Trigger == "Talk" and def.Target then
		attachTalk(eventId, def)
	end
end
function Events.unregister(eventId)
	defs[eventId] = EventDefs[eventId]
end

function Events.init()
	for id, def in pairs(defs) do
		if def.Trigger == "Talk" then
			attachTalk(id, def)
		end
	end
	EventReply.OnServerEvent:Connect(onReply)
	Players.PlayerRemoving:Connect(function(player)
		Events.abort(player)
		inside[player] = nil
		autoDone[player] = nil
	end)
	task.spawn(function()
		while true do
			task.wait(Config.Event.CheckInterval)
			for _, p in ipairs(Players:GetPlayers()) do
				checkPlayer(p)
			end
		end
	end)
end

return Events
