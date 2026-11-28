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
function actions.saveRaw(player, data)
	return S.SaveService.Save(player.UserId, data)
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
		S.Battle.start(player, enemy)
	end
end
function actions.state(player)
	return S.Battle.getState(player)
end
function actions.setEnemyHP(player, hp)
	S.Battle.setEnemyHP(player, hp)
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
	return S.SaveService.Wipe(player.UserId)
end
function actions.saveMode()
	return S.SaveService.Mode
end
function actions.phase(player, phaseId)
	return S.Debug.applyPhase(player, phaseId)
end
function actions.debugAction(player, actionId)
	return S.Debug.applyAction(player, actionId)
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
