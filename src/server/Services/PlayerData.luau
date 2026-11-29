-- プレイヤーの状態（属性）を扱う部品。
-- 初期化・お金・持ち物と装備・経験値とレベルアップ・セーブデータの反映・保存と読み込み・参加と退出・自然回復
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HttpService = game:GetService("HttpService")

local S = require(script.Parent)
local RPG = ReplicatedStorage:WaitForChild("RPG")
local Config = require(RPG:WaitForChild("Config"))
local Quests = require(RPG:WaitForChild("Data"):WaitForChild("Quests"))
local Lib = RPG:WaitForChild("Lib")
local Stats = require(Lib:WaitForChild("Stats"))
local SaveData = require(Lib:WaitForChild("SaveData"))
local Inventory = require(Lib:WaitForChild("Inventory"))
local Traits = require(Lib:WaitForChild("Traits"))
local DB = require(Lib:WaitForChild("GameDB"))
local Notice = RPG:WaitForChild("Remotes"):WaitForChild("Notice")

local PlayerData = {}

PlayerData.db = DB -- データベース（ほかの部品からも使う）
local actor = DB.actor

-- 持ち物（Id → 数）。サーバーが持ち、属性 Inventory（JSON）でクライアントに伝える
local inventories: { [Player]: { [string]: number } } = setmetatable({}, { __mode = "k" }) :: any

---------------------------------------------------------------- ステータス
local function syncLeaderstats(player)
	local ls = player:FindFirstChild("leaderstats")
	if ls then
		ls.Lv.Value = player:GetAttribute("Level")
	end
end

-- はじめの状態にする（参加したとき・検証で読み込みなおすとき）
function PlayerData.setup(player)
	local b = actor.Base
	player:SetAttribute("Level", 1)
	player:SetAttribute("Exp", 0)
	player:SetAttribute("NextExp", Stats.expToNext(actor, 1))
	player:SetAttribute("MaxHP", b.MaxHP)
	player:SetAttribute("HP", b.MaxHP)
	player:SetAttribute("MaxMP", b.MaxMP)
	player:SetAttribute("MP", b.MaxMP)
	player:SetAttribute("Atk", b.Atk)
	player:SetAttribute("Def", b.Def)
	player:SetAttribute("InBattle", false)
	player:SetAttribute("Gold", 0)
	player:SetAttribute("Weapon", "") -- 装備中の武器の Id
	player:SetAttribute("Armor", "") -- 装備中の防具の Id
	player:SetAttribute("EquipAtk", 0) -- 装備による攻撃・防御の増減
	player:SetAttribute("EquipDef", 0)
	inventories[player] = {}
	PlayerData.syncInventory(player)
	S.States.clear(player)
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
	player:SetAttribute("Respawn", "") -- 全滅したときに戻る場所（Data/Areas の "Id.地点"。"" ならスポーン地点）
	S.GameState.reset(player)
	S.Events.forget(player)
	S.Party.reset(player)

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

---------------------------------------------------------------- 持ち物と装備
function PlayerData.inventory(player)
	local inv = inventories[player]
	if not inv then
		inv = {}
		inventories[player] = inv
	end
	return inv
end

function PlayerData.syncInventory(player)
	player:SetAttribute("Inventory", HttpService:JSONEncode(PlayerData.inventory(player)))
end

function PlayerData.itemCount(player, id)
	return Inventory.count(PlayerData.inventory(player), id)
end

-- 持ち物に足す（上限まで）。実際に増えた数を返す
function PlayerData.addItem(player, id, n)
	local added = Inventory.add(PlayerData.inventory(player), id, n or 1, DB.maxOf(id))
	if added > 0 then
		PlayerData.syncInventory(player)
	end
	return added
end

-- 持ち物から減らす。足りなければ減らさず false。装備していたものが無くなったら外す
function PlayerData.removeItem(player, id, n)
	if not Inventory.remove(PlayerData.inventory(player), id, n or 1) then
		return false
	end
	for _, slot in ipairs({ "Weapon", "Armor" }) do
		if player:GetAttribute(slot) == id and PlayerData.itemCount(player, id) == 0 then
			player:SetAttribute(slot, "")
		end
	end
	S.Party.onItemRemoved(player, id) -- 足りなくなった装備を仲間から外す
	PlayerData.syncInventory(player)
	PlayerData.recalc(player)
	return true
end

-- 装備する（持っている武器・防具だけ）。"" を渡すと外す（slot は "Weapon" か "Armor"）
function PlayerData.equip(player, slot, id)
	if id ~= "" then
		local kind: string? = DB.find(id)
		local want = if slot == "Weapon" then "weapon" else "armor"
		if kind ~= want then
			return false
		end
		-- 持ち物はパーティで一つ。仲間が付けている分は使えない
		local others = S.Party.equippedCount(player, id) - (player:GetAttribute(slot) == id and 1 or 0)
		if PlayerData.itemCount(player, id) <= others then
			return false
		end
	end
	player:SetAttribute(slot, id)
	PlayerData.recalc(player)
	return true
end

-- 能力値を計算しなおす: レベルの値（最強モードならその値）＋ 装備の特徴。HP・MP は新しい最大を超えない
function PlayerData.recalc(player)
	local base = Stats.forLevel(actor, player:GetAttribute("Level"))
	if player:GetAttribute("DebugBoost") and S.Debug and S.Debug.boostStats then
		for k, v in pairs(S.Debug.boostStats()) do
			base[k] = v
		end
	end
	local _, weapon = DB.find(player:GetAttribute("Weapon") or "")
	local _, armor = DB.find(player:GetAttribute("Armor") or "")
	local defs = { weapon, armor }
	for _, d in ipairs(S.States and S.States.defs(player) or {}) do
		table.insert(defs, d) -- 状態の特徴（能力の増減）
	end
	local bonus = Traits.sum(defs)
	player:SetAttribute("Atk", base.Atk)
	player:SetAttribute("Def", base.Def)
	player:SetAttribute("EquipAtk", bonus.Atk)
	player:SetAttribute("EquipDef", bonus.Def)
	player:SetAttribute("MaxHP", base.MaxHP + bonus.MaxHP)
	player:SetAttribute("MaxMP", base.MaxMP + bonus.MaxMP)
	player:SetAttribute("HP", math.min(player:GetAttribute("HP") or 0, player:GetAttribute("MaxHP")))
	player:SetAttribute("MP", math.min(player:GetAttribute("MP") or 0, player:GetAttribute("MaxMP")))
end

-- いま使える技（覚えている技の Id）
function PlayerData.skills(player)
	return Stats.skillsAt(actor, player:GetAttribute("Level"))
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
	local before = Stats.skillsAt(actor, level)
	while exp >= Stats.expToNext(actor, level) do
		exp -= Stats.expToNext(actor, level)
		level += 1
		player:SetAttribute("Level", level)
		PlayerData.recalc(player)
		player:SetAttribute("HP", player:GetAttribute("MaxHP"))
		player:SetAttribute("MP", player:GetAttribute("MaxMP"))
		table.insert(log, ("レベルが %d に上がった！"):format(level))
		-- 新しく覚えた技
		local known = {}
		for _, id in ipairs(before) do
			known[id] = true
		end
		for _, id in ipairs(Stats.skillsAt(actor, level)) do
			local sk = DB.skills[id]
			if not known[id] and sk then
				table.insert(log, ("%sを覚えた！"):format(sk.Name))
			end
		end
		before = Stats.skillsAt(actor, level)
	end
	player:SetAttribute("Level", level)
	player:SetAttribute("Exp", exp)
	player:SetAttribute("NextExp", Stats.expToNext(actor, level))
	syncLeaderstats(player)
end

-- 戦闘メッセージの行に付ける「いまの数値」
function PlayerData.snapshot(player)
	local st = {}
	for _, k in ipairs({ "HP", "MaxHP", "MP", "MaxMP", "Exp", "NextExp", "Level", "Gold", "Inventory", "Party" }) do
		st[k] = player:GetAttribute(k)
	end
	return st
end

---------------------------------------------------------------- セーブ・ロード
local saveContext = {
	expToNext = function(level)
		return Stats.expToNext(actor, level)
	end,
	find = DB.find,
	maxOf = DB.maxOf,
	quests = Quests,
	legacyHerbs = Config.LegacyHerbsItem, -- 古いセーブの Herbs（数）を、この道具として読む
	actors = DB.actors,
	leader = DB.leader,
	partyMax = math.max(0, (Config.PartyMax or 4) - 1),
}

-- 保存データをプレイヤーに反映する。おかしな値は SaveData.sanitize が範囲内に直す
function PlayerData.apply(player, data)
	if typeof(data) ~= "table" then
		return
	end
	local d = SaveData.sanitize(data, saveContext)
	player:SetAttribute("Level", d.Level)
	player:SetAttribute("Exp", d.Exp)
	player:SetAttribute("NextExp", Stats.expToNext(actor, d.Level))
	PlayerData.setGold(player, d.Gold)
	-- 持ち物と装備。能力値はレベルと装備から計算しなおす（保存しない）
	inventories[player] = d.Inventory
	PlayerData.syncInventory(player)
	S.States.clear(player) -- 状態はセーブしない（読み込むと治っている）
	player:SetAttribute("Weapon", d.Weapon)
	player:SetAttribute("Armor", d.Armor)
	player:SetAttribute("Respawn", d.Respawn)
	PlayerData.recalc(player)
	player:SetAttribute("HP", player:GetAttribute("MaxHP"))
	player:SetAttribute("MP", player:GetAttribute("MaxMP"))
	player:SetAttribute("QuestIndex", d.QuestIndex)
	player:SetAttribute("QuestState", d.QuestState)
	player:SetAttribute("QuestCount", d.QuestCount)
	player:SetAttribute("Kills", d.Kills)
	player:SetAttribute("Cleared", d.Cleared)
	S.GameState.load(player, d)
	S.Events.forget(player)
	S.Party.load(player, d.Party)
	S.Party.applyDead(player, d.Dead) -- 戦闘不能のまま（生き返るのは教会）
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
	data.Inventory = table.clone(PlayerData.inventory(player))
	data.Party = S.Party.export(player)
	data.Dead = S.Party.deadList(player)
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
				-- 戦闘不能（HP 0）の主人公は回復しない（生き返るのは教会）
				if
					not S.Battle.isInBattle(p)
					and not p:GetAttribute("Downed")
					and p:GetAttribute("MaxHP")
					and (p:GetAttribute("HP") or 0) > 0
				then
					for _, s in ipairs({ "HP", "MP" }) do
						local max = p:GetAttribute("Max" .. s)
						local cur = p:GetAttribute(s)
						if cur < max then
							p:SetAttribute(s, math.min(max, cur + math.max(1, math.floor(max * Config.RegenRate))))
						end
					end
					S.Party.regen(p, Config.RegenRate) -- 仲間も回復する
				end
			end
		end
	end)
end

return PlayerData
