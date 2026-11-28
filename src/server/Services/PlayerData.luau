-- プレイヤーの状態（属性）を扱う部品。
-- 初期化・お金・経験値とレベルアップ・セーブデータの反映・保存と読み込み・参加と退出・自然回復
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local S = require(script.Parent)
local RPG = ReplicatedStorage:WaitForChild("RPG")
local Config = require(RPG:WaitForChild("Config"))
local Items = require(RPG:WaitForChild("Data"):WaitForChild("Items"))
local Quests = require(RPG.Data:WaitForChild("Quests"))
local Stats = require(RPG:WaitForChild("Lib"):WaitForChild("Stats"))
local SaveData = require(RPG.Lib:WaitForChild("SaveData"))
local Notice = RPG:WaitForChild("Remotes"):WaitForChild("Notice")

local PlayerData = {}

-- アイテムを Id で引く表
PlayerData.itemsById = {}
for _, item in ipairs(Items) do
	PlayerData.itemsById[item.Id] = item
end

---------------------------------------------------------------- ステータス
local function syncLeaderstats(player)
	local ls = player:FindFirstChild("leaderstats")
	if ls then
		ls.Lv.Value = player:GetAttribute("Level")
	end
end

-- はじめの状態にする（参加したとき・検証で読み込みなおすとき）
function PlayerData.setup(player)
	local b = Config.Base
	player:SetAttribute("Level", 1)
	player:SetAttribute("Exp", 0)
	player:SetAttribute("NextExp", Stats.expToNext(1))
	player:SetAttribute("MaxHP", b.MaxHP)
	player:SetAttribute("HP", b.MaxHP)
	player:SetAttribute("MaxMP", b.MaxMP)
	player:SetAttribute("MP", b.MaxMP)
	player:SetAttribute("Atk", b.Atk)
	player:SetAttribute("Def", b.Def)
	player:SetAttribute("InBattle", false)
	player:SetAttribute("Gold", 0)
	player:SetAttribute("Herbs", 0)
	player:SetAttribute("Weapon", "") -- 装備中のアイテムId
	player:SetAttribute("Shield", "")
	player:SetAttribute("EquipAtk", 0)
	player:SetAttribute("EquipDef", 0)
	player:SetAttribute("QuestIndex", 1) -- いま取り組んでいるクエスト（#Quests+1 なら全部完了）
	player:SetAttribute("QuestState", "none") -- none: 未受注 / active: 進行中 / ready: 報告待ち
	player:SetAttribute("QuestCount", 0)
	player:SetAttribute("Kills", 0) -- 倒した敵の数（エンディングで表示）
	player:SetAttribute("Cleared", false) -- エンディングを見たか
	player:SetAttribute("InEnding", false)
	player:SetAttribute("Downed", false) -- 全滅して復活を待っている間 true
	player:SetAttribute("DebugSession", false) -- デバッグ用のフェーズに飛んだら true（保存しない）
	player:SetAttribute("DebugBoost", false) -- デバッグの最強モード（フェーズを切り替えても続く）
	player:SetAttribute("InEvent", false) -- イベント（会話など）の最中は true
	S.GameState.reset(player)
	S.Events.forget(player)

	local old = player:FindFirstChild("leaderstats")
	if old then
		old:Destroy()
	end
	local ls = Instance.new("Folder")
	ls.Name = "leaderstats"
	local lv = Instance.new("IntValue")
	lv.Name = "Lv"
	lv.Value = 1
	lv.Parent = ls
	local gold = Instance.new("IntValue")
	gold.Name = "G"
	gold.Parent = ls
	ls.Parent = player
end

function PlayerData.setGold(player, amount)
	player:SetAttribute("Gold", amount)
	local ls = player:FindFirstChild("leaderstats")
	if ls then
		ls.G.Value = amount
	end
end

function PlayerData.totalAtk(player)
	return player:GetAttribute("Atk") + player:GetAttribute("EquipAtk")
end

function PlayerData.totalDef(player)
	return player:GetAttribute("Def") + player:GetAttribute("EquipDef")
end

-- 動けなくする／動けるようにする（戦闘中・エンディング中・全滅の復活待ち）
function PlayerData.setFrozen(player, frozen)
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if root then
		root.Anchored = frozen
	end
end

-- 経験値を足し、レベルが上がったら能力値を上げて全回復する。上がった行を log に足す
function PlayerData.addExp(player, amount, log: { any })
	local exp = player:GetAttribute("Exp") + amount
	local level = player:GetAttribute("Level")
	while exp >= Stats.expToNext(level) do
		exp -= Stats.expToNext(level)
		level += 1
		for stat, inc in pairs(Config.Growth) do
			player:SetAttribute(stat, player:GetAttribute(stat) + inc)
		end
		player:SetAttribute("HP", player:GetAttribute("MaxHP"))
		player:SetAttribute("MP", player:GetAttribute("MaxMP"))
		table.insert(log, ("レベルが %d に上がった！"):format(level))
	end
	player:SetAttribute("Level", level)
	player:SetAttribute("Exp", exp)
	player:SetAttribute("NextExp", Stats.expToNext(level))
	syncLeaderstats(player)
end

-- 戦闘メッセージの行に付ける「いまの数値」
function PlayerData.snapshot(player)
	local st = {}
	for _, k in ipairs({ "HP", "MaxHP", "MP", "MaxMP", "Exp", "NextExp", "Level", "Gold", "Herbs" }) do
		st[k] = player:GetAttribute(k)
	end
	return st
end

---------------------------------------------------------------- セーブ・ロード
local saveContext = {
	expToNext = Stats.expToNext,
	maxHerbs = Config.MaxHerbs,
	items = PlayerData.itemsById,
	quests = Quests,
}

-- 保存データをプレイヤーに反映する。おかしな値は SaveData.sanitize が範囲内に直す
function PlayerData.apply(player, data)
	if typeof(data) ~= "table" then
		return
	end
	local d = SaveData.sanitize(data, saveContext)
	player:SetAttribute("Level", d.Level)
	player:SetAttribute("Exp", d.Exp)
	player:SetAttribute("NextExp", Stats.expToNext(d.Level))
	-- ステータスはレベルから計算しなおす（保存しない）
	for stat, value in pairs(Stats.forLevel(d.Level)) do
		player:SetAttribute(stat, value)
	end
	player:SetAttribute("HP", player:GetAttribute("MaxHP"))
	player:SetAttribute("MP", player:GetAttribute("MaxMP"))
	PlayerData.setGold(player, d.Gold)
	player:SetAttribute("Herbs", d.Herbs)
	-- 装備は Id から攻撃力・防御力を復元する
	player:SetAttribute("Weapon", d.Weapon)
	player:SetAttribute("EquipAtk", d.Weapon ~= "" and PlayerData.itemsById[d.Weapon].Atk or 0)
	player:SetAttribute("Shield", d.Shield)
	player:SetAttribute("EquipDef", d.Shield ~= "" and PlayerData.itemsById[d.Shield].Def or 0)
	player:SetAttribute("QuestIndex", d.QuestIndex)
	player:SetAttribute("QuestState", d.QuestState)
	player:SetAttribute("QuestCount", d.QuestCount)
	player:SetAttribute("Kills", d.Kills)
	player:SetAttribute("Cleared", d.Cleared)
	S.GameState.load(player, d)
	S.Events.forget(player)
	syncLeaderstats(player)
end

function PlayerData.load(player)
	local ok, data = S.SaveService.Load(player.UserId)
	if not player.Parent then
		return
	end
	if not ok then
		-- 読めなかったときは保存もしない（空のデータで上書きしないため）
		warn(("[RPG] %s のデータを読めませんでした: %s"):format(player.Name, tostring(data)))
		Notice:FireClient(
			player,
			"セーブデータを読み込めませんでした。\nこのまま遊ぶと記録は残りません。"
		)
		return
	end
	if data then
		PlayerData.apply(player, data)
	end
	player:SetAttribute("DataLoaded", true)
end

function PlayerData.save(player)
	if not player:GetAttribute("DataLoaded") then
		return false
	end
	if player:GetAttribute("DebugSession") then
		return false -- デバッグ中の状態でセーブデータを上書きしない
	end
	local data = S.SaveService.Snapshot(player)
	for k, v in pairs(S.GameState.export(player)) do
		data[k] = v -- フラグ・変数・セルフフラグ
	end
	local ok, err = S.SaveService.Save(player.UserId, data)
	if ok then
		player:SetAttribute("LastSaved", os.time())
	else
		warn(("[RPG] %s のデータを保存できませんでした: %s"):format(player.Name, tostring(err)))
	end
	return ok
end

---------------------------------------------------------------- 参加・退出・自動保存・自然回復
local function onPlayerAdded(player)
	PlayerData.setup(player)
	task.spawn(function()
		PlayerData.load(player)
		S.Debug.onLoaded(player) -- デバッグの開始フェーズ（Config.Debug.StartPhase）
	end)
	player.CharacterAdded:Connect(function()
		S.Battle.onRespawn(player) -- 戦闘中にリセットしたら戦闘は終了扱い
	end)
end

function PlayerData.init()
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, p in ipairs(Players:GetPlayers()) do
		if p:GetAttribute("Level") == nil then
			onPlayerAdded(p)
		end
	end

	Players.PlayerRemoving:Connect(function(player)
		S.Battle.onLeave(player)
		PlayerData.save(player)
	end)

	-- 定期保存
	task.spawn(function()
		while true do
			task.wait(Config.AutoSaveInterval)
			for _, p in ipairs(Players:GetPlayers()) do
				task.spawn(PlayerData.save, p)
			end
		end
	end)

	-- サーバー終了時に全員分を保存する（終わるまで待つ）
	game:BindToClose(function()
		local pending = 0
		for _, p in ipairs(Players:GetPlayers()) do
			pending += 1
			task.spawn(function()
				PlayerData.save(p)
				pending -= 1
			end)
		end
		local t = os.clock()
		while pending > 0 and os.clock() - t < 25 do
			task.wait(0.1)
		end
	end)

	-- 戦闘外の自然回復
	task.spawn(function()
		while true do
			task.wait(Config.RegenInterval)
			for _, p in ipairs(Players:GetPlayers()) do
				if not S.Battle.isInBattle(p) and not p:GetAttribute("Downed") and p:GetAttribute("MaxHP") then
					for _, s in ipairs({ "HP", "MP" }) do
						local max = p:GetAttribute("Max" .. s)
						local cur = p:GetAttribute(s)
						if cur < max then
							p:SetAttribute(s, math.min(max, cur + math.max(1, math.floor(max * Config.RegenRate))))
						end
					end
				end
			end
		end
	end)
end

return PlayerData
