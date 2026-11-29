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

-- テスト用のステータス操作。戦闘中は使えない（戦闘画面の表示とずれるため）
function Debug.applyAction(player, actionId)
	if S.Battle.isInBattle(player) then
		return false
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
	elseif actionId == "party" then
		-- 押すたびに、仲間を加える（DebugData.Party）／全員外すを切り替える
		local list = S.Party.list(player)
		if #list > 0 then
			for i = #list, 1, -1 do
				S.Party.remove(player, list[i].Id)
			end
			msg = "仲間を全員外した。"
		else
			local names = {}
			for _, id in ipairs(DebugData.Party or {}) do
				if S.Party.add(player, id) then
					local def = S.PlayerData.db.actors[id]
					table.insert(names, def and def.Name or id)
				end
			end
			msg = #names > 0 and (table.concat(names, "・") .. "が仲間になった！")
				or "加えられる仲間がいない。"
		end
	elseif actionId == "rich" then
		local rich = DebugData.Rich or { Gold = 1000, Items = {} }
		S.PlayerData.setGold(player, player:GetAttribute("Gold") + (rich.Gold or 0))
		local got = { ("%dG"):format(rich.Gold or 0) }
		for id, n in pairs(rich.Items or {}) do
			S.PlayerData.addItem(player, id, n)
			local _, def = S.PlayerData.db.find(id)
			table.insert(got, ("%s %d 個"):format(def and def.Name or id, S.PlayerData.itemCount(player, id)))
		end
		msg = ("%s をもらった！"):format(table.concat(got, "・"))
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
	DebugAction.OnServerEvent:Connect(function(player, actionId)
		if RPG:GetAttribute("DebugEnabled") and typeof(actionId) == "string" then
			Debug.applyAction(player, actionId)
		end
	end)
end

return Debug
