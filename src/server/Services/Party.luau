-- パーティ（仲間）の部品。決まりは docs/PARTY.md
--   顔ぶれ（主人公を除く仲間）をサーバーが持ち、属性 Party（JSON）で画面に伝える。
--   道具袋はパーティで一つ（PlayerData の持ち物）。仲間の装備もそこから付ける
-- 段階1（P1）: 加える・外す・セーブ・画面に伝える。戦闘とフィールドにはまだ出ない
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HttpService = game:GetService("HttpService")

local S = require(script.Parent)
local RPG = ReplicatedStorage:WaitForChild("RPG")
local Config = require(RPG:WaitForChild("Config"))
local Lib = RPG:WaitForChild("Lib")
local PartyCalc = require(Lib:WaitForChild("PartyCalc"))
local Stats = require(Lib:WaitForChild("Stats"))
local Traits = require(Lib:WaitForChild("Traits"))
local DB = require(Lib:WaitForChild("GameDB"))

local Party = {}

local members: { [Player]: { PartyCalc.Member } } = setmetatable({}, { __mode = "k" }) :: any

-- 仲間の数の上限（主人公を除く）
function Party.max()
	return math.max(0, (Config.PartyMax or 4) - 1)
end

-- 加える・読むときの決まり（PartyCalc に渡す）
function Party.context(player)
	return {
		actors = DB.actors,
		leader = DB.leader,
		max = Party.max(),
		find = DB.find,
		inventory = S.PlayerData.inventory(player),
		used = Party.leaderEquips(player),
	}
end

-- 主人公が付けている装備の数
function Party.leaderEquips(player)
	local used = {}
	for _, slot in ipairs({ "Weapon", "Armor" }) do
		local id = player:GetAttribute(slot)
		if typeof(id) == "string" and id ~= "" then
			used[id] = (used[id] or 0) + 1
		end
	end
	return used
end

function Party.list(player)
	local list = members[player]
	if not list then
		list = {}
		members[player] = list
	end
	return list
end

function Party.has(player, id)
	for _, m in ipairs(Party.list(player)) do
		if m.Id == id then
			return true
		end
	end
	return false
end

-- 仲間の能力値（レベルの値 ＋ 装備の特徴）
function Party.stats(m)
	local def = DB.actors[m.Id]
	local base = Stats.forLevel(def, m.Level)
	-- デバッグの最強モード（仲間ごと。セーブしない）
	if m.Boost and S.Debug and S.Debug.boostStats then
		for k, v in pairs(S.Debug.boostStats()) do
			base[k] = v
		end
	end
	local _, weapon = DB.find(m.Weapon)
	local _, armor = DB.find(m.Armor)
	local bonus = Traits.sum({ weapon, armor })
	return {
		MaxHP = base.MaxHP + bonus.MaxHP,
		MaxMP = base.MaxMP + bonus.MaxMP,
		Atk = base.Atk + bonus.Atk,
		Def = base.Def + bonus.Def,
	}
end

-- 画面に伝える（属性 Party。名前・レベル・HP・MP・攻撃・防御・装備）
function Party.sync(player)
	local out = {}
	for _, m in ipairs(Party.list(player)) do
		local def = DB.actors[m.Id]
		local st = Party.stats(m)
		m.HP = math.clamp(m.HP or st.MaxHP, 0, st.MaxHP)
		m.MP = math.clamp(m.MP or st.MaxMP, 0, st.MaxMP)
		table.insert(out, {
			Id = m.Id,
			Name = def.Name or m.Id,
			Level = m.Level,
			Exp = m.Exp,
			NextExp = Stats.expToNext(def, m.Level),
			HP = m.HP,
			MaxHP = st.MaxHP,
			MP = m.MP,
			MaxMP = st.MaxMP,
			Atk = st.Atk,
			Def = st.Def,
			Weapon = m.Weapon,
			Armor = m.Armor,
			Boost = m.Boost == true,
		})
	end
	player:SetAttribute("Party", HttpService:JSONEncode(out))
end

-- 仲間に加える。加えられなければ false と理由（"unknown" / "already" / "full"）。
-- 加わったときの装備（Data/Actors の Weapon・Armor）は、持ち物に足して装備する
function Party.add(player, id)
	local list = Party.list(player)
	local why = PartyCalc.canAdd(list, id, Party.context(player))
	if why then
		return false, why
	end
	local def = DB.actors[id]
	local m = PartyCalc.newMember(def, id)
	for _, slot in ipairs({ "Weapon", "Armor" }) do
		local eq = def[slot]
		if typeof(eq) == "string" and DB.find(eq) == string.lower(slot) then
			S.PlayerData.addItem(player, eq, 1)
			if S.PlayerData.itemCount(player, eq) > Party.equippedCount(player, eq) then
				m[slot] = eq
			end
		end
	end
	table.insert(list, m)
	Party.sync(player)
	return true
end

-- 仲間のレベルを 1 上げる（デバッグ用。経験値は 0 から。HP・MP は満タン）。新しいレベルを返す（いなければ nil）
function Party.levelUp(player, id)
	for _, m in ipairs(Party.list(player)) do
		if m.Id == id then
			m.Level += 1
			m.Exp = 0
			m.HP, m.MP = nil, nil -- sync で満タンにする
			Party.sync(player)
			return m.Level
		end
	end
	return nil
end

-- 仲間を探す（いなければ nil）
function Party.find(player, id)
	for _, m in ipairs(Party.list(player)) do
		if m.Id == id then
			return m
		end
	end
	return nil
end

-- 仲間一人の HP・MP を満タンにする。いなければ false
function Party.heal(player, id)
	local m = Party.find(player, id)
	if not m then
		return false
	end
	m.HP, m.MP = nil, nil -- sync で満タンにする
	Party.sync(player)
	return true
end

-- デバッグの最強モード（仲間ごと）を切り替える。新しい値（true/false）を返す。いなければ nil
function Party.toggleBoost(player, id)
	local m = Party.find(player, id)
	if not m then
		return nil
	end
	m.Boost = not m.Boost
	m.HP, m.MP = nil, nil -- 満タンにする
	Party.sync(player)
	return m.Boost
end

-- 主人公と仲間の HP・MP を満タンにする（宿屋・イベントの Heal・デバッグの全回復）
function Party.healAll(player)
	player:SetAttribute("HP", player:GetAttribute("MaxHP"))
	player:SetAttribute("MP", player:GetAttribute("MaxMP"))
	for _, m in ipairs(Party.list(player)) do
		m.HP, m.MP = nil, nil -- sync で満タンにする
	end
	Party.sync(player)
end

-- 仲間から外す（装備は持ち物に残る）
function Party.remove(player, id)
	local list = Party.list(player)
	for i, m in ipairs(list) do
		if m.Id == id then
			table.remove(list, i)
			Party.sync(player)
			return true
		end
	end
	return false
end

-- 主人公と仲間が付けているその装備の数
function Party.equippedCount(player, itemId)
	return PartyCalc.equippedCount(Party.list(player), itemId) + (Party.leaderEquips(player)[itemId] or 0)
end

-- 持ち物が減ったとき: 足りなくなった装備を仲間から外す
function Party.onItemRemoved(player, itemId)
	local changed = false
	for _, m in ipairs(Party.list(player)) do
		for _, slot in ipairs({ "Weapon", "Armor" }) do
			if m[slot] == itemId and S.PlayerData.itemCount(player, itemId) < Party.equippedCount(player, itemId) then
				m[slot] = ""
				changed = true
			end
		end
	end
	if changed then
		Party.sync(player)
	end
end

-- はじめの状態（仲間なし）
function Party.reset(player)
	members[player] = {}
	Party.sync(player)
end

-- セーブから読んだ仲間（SaveData で補正済み）を入れる。HP・MP は満タン
function Party.load(player, list)
	members[player] = {}
	for _, m in ipairs(list or {}) do
		table.insert(members[player], table.clone(m))
	end
	Party.sync(player)
end

-- セーブに入れる形
function Party.export(player)
	local out = {}
	for _, m in ipairs(Party.list(player)) do
		table.insert(out, { Id = m.Id, Level = m.Level, Exp = m.Exp, Weapon = m.Weapon, Armor = m.Armor })
	end
	return out
end

return Party
