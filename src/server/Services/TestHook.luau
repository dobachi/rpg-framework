-- 検証用のフック（Studio のときだけ作る）。tests/scenario の Harness から
-- ServerStorage.RPGTest:Invoke(action, player, arg) で呼ぶ
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local S = require(script.Parent)

local TestHook = {}

local actions = {}
-- イベントを実行して、終わるまで待つ。会話の返事は検証係（ClientAgent）が送る
function actions.talk(player, eventId)
	return S.Events.run(player, eventId)
end
-- イベントを始めて、終わるのを待たずに戻る（会話窓の様子を調べるとき）
function actions.startEvent(player, eventId)
	task.spawn(S.Events.run, player, eventId)
	task.wait(0.2)
end
function actions.currentEvent(player)
	return S.Events.current(player) or ""
end
function actions.abortEvent(player)
	S.Events.abort(player)
end
-- 検証用のイベントを足す・消す。arg = { id, def }
function actions.registerEvent(_, arg)
	S.Events.register(arg.id, arg.def)
end
function actions.unregisterEvent(_, eventId)
	S.Events.unregister(eventId)
end
-- 会話の時間切れの秒数を変える（検証のあいだだけ短くする）。前の値を返す
function actions.setReplyTimeout(_, seconds)
	local Config = require(game:GetService("ReplicatedStorage").RPG.Config)
	local old = Config.Event.ReplyTimeout
	Config.Event.ReplyTimeout = seconds
	return old
end
-- 持ち物の数・持ち物を直接決める・装備する・セーブデータをそのまま書く（補正や古い形の読み込みを調べる）
-- 経験値を足して、出た文章の行を返す
function actions.addExp(player, amount)
	local lines = {}
	S.PlayerData.addExp(player, amount, lines)
	return lines
end
function actions.count(player, id)
	return S.PlayerData.itemCount(player, id)
end
function actions.setItem(player, arg)
	local inv = S.PlayerData.inventory(player)
	inv[arg.id] = (arg.n or 0) > 0 and arg.n or nil
	S.PlayerData.syncInventory(player)
end
function actions.equip(player, arg)
	return S.PlayerData.equip(player, arg.slot, arg.id)
end
-- 仲間: 顔ぶれ（セーブに入れる形）・加える・外す・人数の上限を変える（前の値を返す）
function actions.party(player)
	return S.Party.export(player)
end
function actions.addMember(player, id)
	local ok, why = S.Party.add(player, id)
	return { ok = ok, why = why }
end
function actions.removeMember(player, id)
	return S.Party.remove(player, id)
end
-- 仲間の HP を決める（arg = { id, hp }）・様子（{ HP, MaxHP, MP, MaxMP, Weapon, Armor }）
function actions.setMemberHP(player, arg)
	local u = S.Party.unit(player, arg.id)
	if u then
		u.setHP(arg.hp)
	end
end
function actions.member(player, id)
	local u = S.Party.unit(player, id)
	local m = S.Party.find(player, id)
	if not u or not m then
		return nil
	end
	return { HP = u.hp(), MaxHP = u.maxHP(), MP = u.mp(), MaxMP = u.maxMP(), Weapon = m.Weapon, Armor = m.Armor }
end
-- 持ち物を減らす（売る・使うのと同じ道筋。装備が足りなくなったら外れる）。arg = { id, n }
function actions.removeItem(player, arg)
	return S.PlayerData.removeItem(player, arg.id, arg.n or 1)
end
function actions.setPartyMax(_, n)
	local Config = require(game:GetService("ReplicatedStorage").RPG.Config)
	local old = Config.PartyMax
	Config.PartyMax = n
	return old
end
function actions.saveRaw(player, data)
	return S.SaveService.Save(player.UserId, data)
end
-- 状態の検証用のデータ（毒・眠り・弱り・毒の牙・毒消し）を一時的に足す／消す。arg = { on, enemy }
-- 敵 arg.enemy は、足している間だけ毒の牙を必ず使う
local savedSkills = nil
function actions.testStates(_, arg)
	local db = S.PlayerData.db
	local enemyDefs = require(game:GetService("ReplicatedStorage").RPG.Data.Enemies)
	local enemy = enemyDefs[arg.enemy]
	if arg.on then
		db.states.TestPoison = { Name = "テスト毒", TurnDamageRate = 0.1 }
		db.states.TestSleep = { Name = "テスト眠り", CannotAct = true, Turns = { 1, 1 } }
		db.states.TestNap = { Name = "テスト仮眠", CannotAct = true, Turns = { 9, 9 }, RemoveAtBattleEnd = true }
		db.states.TestWeak = { Name = "テスト弱り", Traits = { { Param = "Atk", Value = -5 } } }
		db.skills.TestBite = {
			Name = "テストの牙",
			Target = "enemy",
			Effects = { { Damage = "physical", Rate = 1 }, { AddState = "TestPoison" } },
		}
		db.items.TestAntidote =
			{ Name = "テスト毒消し", Occasion = "always", Effects = { { RemoveState = "TestPoison" } } }
		if enemy then
			savedSkills = enemy.Skills
			enemy.Skills = { { Skill = "TestBite", Rate = 1 } }
		end
	else
		for _, id in ipairs({ "TestPoison", "TestSleep", "TestNap", "TestWeak" }) do
			db.states[id] = nil
		end
		db.skills.TestBite = nil
		db.items.TestAntidote = nil
		if enemy then
			enemy.Skills = savedSkills
		end
	end
end
-- 敵の能力値を一時的に変える（検証の実行環境とゲームでは表が別なので、ここで変える）。前の値を返す
function actions.setEnemyStat(_, arg)
	local enemyDefs = require(game:GetService("ReplicatedStorage").RPG.Data.Enemies)
	local def = enemyDefs[arg.enemy]
	local old = def[arg.key]
	def[arg.key] = arg.value
	return old
end
-- 状態があるか・かける。arg は状態の Id か { id = 状態, who = 人の Id }（省くと主人公）
function actions.hasState(player, a)
	if typeof(a) == "table" then
		return S.States.has(player, a.id, a.who)
	end
	return S.States.has(player, a)
end
function actions.addState(player, a)
	if typeof(a) == "table" then
		return S.States.add(player, a.id, a.who)
	end
	return S.States.add(player, a)
end
function actions.flag(player, name)
	return S.GameState.flag(player, name)
end
function actions.setFlag(player, arg)
	S.GameState.setFlag(player, arg.name, arg.value)
end
function actions.var(player, name)
	return S.GameState.var(player, name)
end
function actions.selfFlag(player, arg)
	return S.GameState.selfFlag(player, arg.id, arg.letter)
end
function actions.battle(player, enemyName)
	-- 条件（距離・クールダウン）を飛ばして、すぐ戦闘を始める
	local enemy = S.Enemies.find(enemyName)
	if enemy and not S.Battle.isInBattle(player) then
		S.Battle.setCooldown(player, 0)
		enemy:SetAttribute("Busy", false)
		enemy:SetAttribute("Defeated", false)
		S.Battle.start(player, enemy, {}) -- 検証の戦闘は群れなし（群れは battleTroop）
	end
end
-- 群れで戦闘を始める。arg = { enemy = フィールドの敵の名前, troop = { 群れの仲間の種類… } }
function actions.battleTroop(player, arg)
	local enemy = S.Enemies.find(arg.enemy)
	if enemy and not S.Battle.isInBattle(player) then
		S.Battle.setCooldown(player, 0)
		enemy:SetAttribute("Busy", false)
		enemy:SetAttribute("Defeated", false)
		S.Battle.start(player, enemy, arg.troop or {})
	end
end
function actions.state(player)
	return S.Battle.getState(player)
end
-- 敵が狙う人を決める（nil で元に戻す）
function actions.forceTarget(player, id)
	S.Battle.forceTarget(player, id)
end
-- 敵の HP を決める。arg は数（1 体目）か { hp, key = "E2" }
function actions.setEnemyHP(player, arg)
	if typeof(arg) == "table" then
		S.Battle.setEnemyHP(player, arg.hp, arg.key)
	else
		S.Battle.setEnemyHP(player, arg)
	end
end
function actions.endBattle(player)
	if S.Battle.isInBattle(player) then
		S.Battle.finish(player, "run", { "（テスト）戦闘を終えた。" })
	end
end
function actions.save(player)
	return S.PlayerData.save(player)
end
-- はじめの状態に戻してから読み込みなおす
function actions.reload(player)
	S.PlayerData.setup(player)
	S.PlayerData.setFrozen(player, false) -- エンディング中に呼ばれても動けるように戻す
	S.PlayerData.load(player)
end
function actions.wipe(player)
	S.Town.closeShop(player) -- 前の検証で開いたお店が開いたままにならないように
	return S.SaveService.Wipe(player.UserId)
end
function actions.saveMode()
	return S.SaveService.Mode
end
function actions.phase(player, phaseId)
	return S.Debug.applyPhase(player, phaseId)
end
-- デバッグの操作。arg は "actionId" か { id = actionId, arg = 引数 }
function actions.debugAction(player, a)
	if typeof(a) == "table" then
		return S.Debug.applyAction(player, a.id, a.arg)
	end
	return S.Debug.applyAction(player, a)
end
-- うろつく敵を全部、家（最初の位置）に戻し、ひと休みも解く（前の検証で動かした敵が次の検証に響かないように）
function actions.homeEnemies()
	for _, e in ipairs(workspace:WaitForChild("Enemies"):GetChildren()) do
		local home = e:GetAttribute("Home")
		if home and e.PrimaryPart then
			e.PrimaryPart.CFrame = CFrame.new(home) * e.PrimaryPart.CFrame.Rotation
			e:SetAttribute("RestUntil", nil)
		end
	end
end
-- 検証の前の後片づけ（基本部品の RunAll が毎回呼ぶ）。前の検証の残りが次に響かないように、世界を元に戻す:
-- 戦闘・会話（イベント）・お店を終わらせ、倒された敵をすべて復活させて家に戻し、クールダウンと一時的な属性を消す
function actions.resetWorld(player)
	if S.Battle.isInBattle(player) then
		S.Battle.finish(player, "run", { "（テスト）戦闘を終えた。" })
	end
	if S.Events.current(player) then
		S.Events.abort(player)
		local t = os.clock()
		while S.Events.current(player) and os.clock() - t < 5 do
			task.wait(0.1)
		end
	end
	S.Town.closeShop(player)
	for _, e in ipairs(workspace:WaitForChild("Enemies"):GetChildren()) do
		if e:GetAttribute("Defeated") or e:GetAttribute("Busy") then
			S.Enemies.revive(e)
		end
	end
	actions.homeEnemies()
	S.Battle.setCooldown(player, 0)
	for _, name in ipairs({ "Downed", "Warping", "InEnding", "DebugNoEncounter" }) do
		player:SetAttribute(name, false)
	end
	S.PlayerData.setFrozen(player, false)
	-- スポーン地点へ戻す（前の検証が終わった場所の近くの敵に捕まらないように）
	local spawn = workspace:FindFirstChildOfClass("SpawnLocation")
	if spawn and player.Character then
		player.Character:PivotTo(spawn.CFrame + Vector3.new(0, 4, 0))
	end
	return true
end
-- 倒された敵をすぐ復活させる（検証の順番に左右されないように）
function actions.reviveEnemy(_, enemyName)
	local enemy = S.Enemies.find(enemyName)
	if enemy then
		S.Enemies.revive(enemy)
	end
end

function TestHook.init()
	if not RunService:IsStudio() then
		return
	end
	local hook = Instance.new("BindableFunction")
	hook.Name = "RPGTest"
	hook.OnInvoke = function(action, player, arg)
		local fn = actions[action]
		if not fn then
			error("unknown test action: " .. tostring(action))
		end
		local result = fn(player, arg)
		if result == nil then
			return true
		end
		return result
	end
	hook.Parent = ServerStorage
end

return TestHook
