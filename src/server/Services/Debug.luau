-- デバッグの部品（Studio のテストプレイでだけ使える）：シナリオのフェーズに飛ぶ・ステータスを操作する
-- 公開したゲームではサーバーが要求を無視し、ボタンも出ない。使った後は保存しない
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local S = require(script.Parent)
local RPG = ReplicatedStorage:WaitForChild("RPG")
local Config = require(RPG:WaitForChild("Config"))
local DebugData = require(RPG:WaitForChild("Data"):WaitForChild("Debug"))
local Remotes = RPG:WaitForChild("Remotes")
local Notice = Remotes:WaitForChild("Notice")
local DebugJump = Remotes:WaitForChild("DebugJump")
local DebugAction = Remotes:WaitForChild("DebugAction")

local Debug = {}

local enabled = RunService:IsStudio() and Config.Debug ~= nil and Config.Debug.Enabled == true
local phasesById = {}
for _, ph in ipairs(DebugData.Phases) do
	phasesById[ph.Id] = ph
end

-- 最強モードの能力値（PlayerData.recalc がレベルの値の代わりに使う）
function Debug.boostStats()
	return DebugData.Boost
end

-- 最強の値にする（HP・MP は全回復）
local function applyBoost(player)
	S.PlayerData.recalc(player)
	player:SetAttribute("HP", player:GetAttribute("MaxHP"))
	player:SetAttribute("MP", player:GetAttribute("MaxMP"))
end

-- フェーズの状態にして、その位置へ移す。戦闘中・エンディング中・全滅の復活待ちでも安全に飛べる
function Debug.applyPhase(player, phaseId)
	local ph = phasesById[phaseId]
	if not ph then
		return false
	end
	if S.Battle.isInBattle(player) then
		S.Battle.finish(player, "run", { "（デバッグ）フェーズを切り替えた。" })
	end
	S.Events.abort(player) -- 会話の途中でも切り替えられるように
	player:SetAttribute("InEnding", false)
	player:SetAttribute("Downed", false)
	-- 持ち物：フェーズの Items に、装備する武器・防具も入れる
	local inventory = table.clone(ph.Items or {})
	for _, id in ipairs({ ph.Weapon, ph.Armor }) do
		if id then
			inventory[id] = 1
		end
	end
	S.PlayerData.apply(player, {
		Level = ph.Level,
		Exp = 0,
		Gold = ph.Gold,
		Inventory = inventory,
		Weapon = ph.Weapon,
		Armor = ph.Armor,
		QuestIndex = ph.Quest and S.Quests.indexOf(ph.Quest) or math.huge, -- nil なら全クエスト完了
		QuestState = ph.QuestState or "none",
		QuestCount = ph.QuestCount or 0,
		Kills = ph.Kills or 0,
		Cleared = ph.Cleared == true,
	})
	player:SetAttribute("DebugSession", true)
	player:SetAttribute("DebugPhase", ph.Id)
	-- 最強モードはフェーズを切り替えても続ける（フェーズの値で上書きされた能力値を、最強に戻す）
	if player:GetAttribute("DebugBoost") then
		applyBoost(player)
	end
	for _, enemyName in ipairs(ph.ReviveEnemies or {}) do
		local enemy = S.Enemies.find(enemyName)
		if enemy then
			S.Enemies.revive(enemy)
		end
	end
	S.Battle.setCooldown(player, Config.BattleCooldown) -- 飛んだ先ですぐ戦闘にならないように
	local char = player.Character or player.CharacterAdded:Wait()
	local root = char:WaitForChild("HumanoidRootPart", 5)
	if root then
		root.Anchored = false
		char:PivotTo(CFrame.new(ph.Position))
	end
	Notice:FireClient(
		player,
		("（デバッグ）\n「%s」から始めます。\nこの間はセーブされません。"):format(ph.Name)
	)
	return true
end

-- デバッグの操作。actionId と arg（仲間・道具の Id、移動先など）。戦闘中は使えない（戦闘画面の表示とずれるため）
--   主人公: boost（最強の切り替え）・heal・levelUp・rich
--   仲間:   member（arg の人を加える／外すの切り替え）・memberLevelUp（レベルを 1 上げる）・memberBoost（最強の切り替え）・
--           memberHeal（全回復）・partyClear。kill / revive（arg の人を戦闘不能にする／生き返らせる。主人公も）
--   道具:   give（arg の道具・武器・防具を 1 つもらう）
--   敵:     reviveEnemies（倒された敵をすべて復活）・noEncounter（敵と戦わないの切り替え）
--   移動:   warp（arg は Data/Areas の "Id" か "Id.地点"）
function Debug.applyAction(player, actionId, arg)
	if S.Battle.isInBattle(player) then
		return false
	end
	local DB = S.PlayerData.db
	local function nameOf(id)
		local a = DB.actors[id]
		if a then
			return a.Name or id
		end
		local _, def = DB.find(id)
		return def and def.Name or id
	end
	local msg
	if actionId == "boost" then
		-- 押すたびに、最強モードのオンとオフを切り替える
		if player:GetAttribute("DebugBoost") then
			player:SetAttribute("DebugBoost", false)
			S.PlayerData.recalc(player)
			msg = "最強モードをやめた。\nレベル本来の強さに戻った。"
		else
			player:SetAttribute("DebugBoost", true)
			applyBoost(player)
			local b = DebugData.Boost
			msg = ("最強になった！（フェーズを変えても続く）\nHP %d・MP %d・攻撃 %d・防御 %d"):format(
				b.MaxHP,
				b.MaxMP,
				b.Atk,
				b.Def
			)
		end
	elseif actionId == "heal" then
		player:SetAttribute("HP", player:GetAttribute("MaxHP"))
		player:SetAttribute("MP", player:GetAttribute("MaxMP"))
		msg = "HPとMPが全回復した！"
	elseif actionId == "levelUp" then
		local lines = {}
		S.PlayerData.addExp(player, player:GetAttribute("NextExp") - player:GetAttribute("Exp"), lines)
		msg = table.concat(lines, "\n")
	elseif actionId == "rich" then
		local rich = DebugData.Rich or { Gold = 1000, Items = {} }
		S.PlayerData.setGold(player, player:GetAttribute("Gold") + (rich.Gold or 0))
		local got = { ("%dG"):format(rich.Gold or 0) }
		for id, n in pairs(rich.Items or {}) do
			S.PlayerData.addItem(player, id, n)
			table.insert(got, ("%s %d 個"):format(nameOf(id), S.PlayerData.itemCount(player, id)))
		end
		msg = ("%s をもらった！"):format(table.concat(got, "・"))
	elseif actionId == "member" and typeof(arg) == "string" then
		if S.Party.has(player, arg) then
			S.Party.remove(player, arg)
			msg = ("%sが仲間から外れた。"):format(nameOf(arg))
		else
			local ok, why = S.Party.add(player, arg)
			if ok then
				msg = ("%sが仲間になった！"):format(nameOf(arg))
			elseif why == "full" then
				msg = "パーティがいっぱいで加えられない。"
			else
				return false
			end
		end
	elseif actionId == "memberLevelUp" and typeof(arg) == "string" then
		local level = S.Party.levelUp(player, arg)
		if not level then
			return false
		end
		msg = ("%sのレベルが %d に上がった！"):format(nameOf(arg), level)
	elseif actionId == "memberBoost" and typeof(arg) == "string" then
		local on = S.Party.toggleBoost(player, arg)
		if on == nil then
			return false
		end
		msg = on and ("%sが最強になった！"):format(nameOf(arg))
			or ("%sの最強をやめた。"):format(nameOf(arg))
	elseif actionId == "memberHeal" and typeof(arg) == "string" then
		if not S.Party.heal(player, arg) then
			return false
		end
		msg = ("%sのHPとMPが全回復した！"):format(nameOf(arg))
	elseif (actionId == "kill" or actionId == "revive") and typeof(arg) == "string" then
		local u = S.Party.unit(player, arg)
		if not u then
			return false
		end
		if actionId == "kill" then
			u.setHP(0)
			msg = ("%sは戦闘不能になった。"):format(u.name)
		else
			S.Party.revive(player, arg)
			msg = ("%sが生き返った！"):format(u.name)
		end
	elseif actionId == "partyClear" then
		local list = S.Party.list(player)
		for i = #list, 1, -1 do
			S.Party.remove(player, list[i].Id)
		end
		msg = "仲間を全員外した。"
	elseif actionId == "give" and typeof(arg) == "string" then
		if not DB.find(arg) then
			return false
		end
		if S.PlayerData.addItem(player, arg, 1) == 0 then
			msg = ("%sはもう持てない。"):format(nameOf(arg))
		else
			msg = ("%sをもらった！（%d 個）"):format(nameOf(arg), S.PlayerData.itemCount(player, arg))
		end
	elseif actionId == "reviveEnemies" then
		local n = 0
		for _, e in ipairs(workspace:WaitForChild("Enemies"):GetChildren()) do
			if e:GetAttribute("Defeated") then
				S.Enemies.revive(e)
				n += 1
			end
		end
		msg = ("倒された敵 %d 体を復活させた。"):format(n)
	elseif actionId == "noEncounter" then
		local on = not player:GetAttribute("DebugNoEncounter")
		player:SetAttribute("DebugNoEncounter", on)
		msg = on
				and "敵と戦わないようにした。\n（追ってこない・触れても戦闘にならない）"
			or "敵と戦うようにもどした。"
	elseif actionId == "warp" and typeof(arg) == "string" then
		if not S.Areas.resolve(arg) then
			return false
		end
		task.spawn(S.Areas.warp, player, arg)
		msg = ("%s へ移動した。"):format(arg)
	else
		return false
	end
	player:SetAttribute("DebugSession", true)
	Notice:FireClient(player, "（デバッグ）\n" .. msg .. "\nこの間はセーブされません。")
	return true
end

-- セーブデータを読み込んだ後。Config.Debug.StartPhase が書いてあれば、そのフェーズから始める
function Debug.onLoaded(player)
	if enabled and Config.Debug.StartPhase and player.Parent then
		Debug.applyPhase(player, Config.Debug.StartPhase)
	end
end

function Debug.init()
	RPG:SetAttribute("DebugEnabled", enabled) -- クライアントはこれを見てボタンを出す
	-- 公開したゲームでは無視する（属性はサーバーしか変えられない）
	DebugJump.OnServerEvent:Connect(function(player, phaseId)
		if RPG:GetAttribute("DebugEnabled") and typeof(phaseId) == "string" then
			Debug.applyPhase(player, phaseId)
		end
	end)
	DebugAction.OnServerEvent:Connect(function(player, actionId, arg)
		if RPG:GetAttribute("DebugEnabled") and typeof(actionId) == "string" then
			if arg ~= nil and (typeof(arg) ~= "string" or #arg > 64) then
				return
			end
			Debug.applyAction(player, actionId, arg)
		end
	end)
end

return Debug
