-- デバッグの部品（Studio のテストプレイでだけ使える）：シナリオのフェーズに飛ぶ・ステータスを操作する
-- 公開したゲームではサーバーが要求を無視し、ボタンも出ない。使った後は保存しない
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local S = require(script.Parent)
local RPG = ReplicatedStorage:WaitForChild("RPG")
local Config = require(RPG:WaitForChild("Config"))
local DebugData = require(RPG:WaitForChild("Data"):WaitForChild("Debug"))
local Stats = require(RPG:WaitForChild("Lib"):WaitForChild("Stats"))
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

-- 最強の値にする（HP・MP は全回復）
local function applyBoost(player)
	for k, v in pairs(DebugData.Boost) do
		player:SetAttribute(k, v)
	end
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
	S.PlayerData.apply(player, {
		Level = ph.Level,
		Exp = 0,
		Gold = ph.Gold,
		Herbs = ph.Herbs,
		Weapon = ph.Weapon,
		Shield = ph.Shield,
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
			for stat, value in pairs(Stats.forLevel(player:GetAttribute("Level"))) do
				player:SetAttribute(stat, value)
			end
			player:SetAttribute("HP", math.min(player:GetAttribute("HP"), player:GetAttribute("MaxHP")))
			player:SetAttribute("MP", math.min(player:GetAttribute("MP"), player:GetAttribute("MaxMP")))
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
		S.PlayerData.setGold(player, player:GetAttribute("Gold") + 1000)
		player:SetAttribute("Herbs", Config.MaxHerbs)
		msg = ("お金を1000G、薬草を %d 個もらった！"):format(Config.MaxHerbs)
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
