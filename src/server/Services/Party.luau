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
local Tactics = require(Lib:WaitForChild("Tactics"))
local DB = require(Lib:WaitForChild("GameDB"))

local Party = {}

local members: { [Player]: { PartyCalc.Member } } = setmetatable({}, { __mode = "k" }) :: any

-- HP・MP を満タンにする（sync で最大になる）。戦闘不能（HP 0）の人はそのまま（生き返るのは教会）
local function fill(m)
	if m.HP ~= 0 then
		m.HP, m.MP = nil, nil
	end
end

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

-- 仲間の能力値（レベルの値 ＋ 装備の特徴 ＋ 状態の特徴。player を渡すと状態も入れる）
function Party.stats(m, player)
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
	local defs = { weapon, armor }
	if player and S.States then
		for _, d in ipairs(S.States.defs(player, m.Id)) do
			table.insert(defs, d) -- 状態の特徴（弱りで攻撃が下がるなど）
		end
	end
	local bonus = Traits.sum(defs)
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
		local st = Party.stats(m, player)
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
			Tactic = m.Tactic or "manual", -- さくせん
			States = S.States and S.States.names(player, m.Id) or {}, -- かかっている状態（Id → 名前）
		})
	end
	player:SetAttribute("Party", HttpService:JSONEncode(out))
	if S.Followers then
		S.Followers.refresh(player) -- フィールドの姿を顔ぶれに合わせる
	end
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

-- 仲間に経験値を足す。レベルが上がったら値が上がって全回復し、上がった行と覚えた呪文の行を log に足す
function Party.addExp(player, id, amount, log)
	local m = Party.find(player, id)
	if not m then
		return
	end
	local def = DB.actors[m.Id]
	local name = def.Name or m.Id
	local before = Stats.skillsAt(def, m.Level)
	m.Exp += amount
	while m.Exp >= Stats.expToNext(def, m.Level) do
		m.Exp -= Stats.expToNext(def, m.Level)
		m.Level += 1
		fill(m) -- 全回復
		Party.sync(player)
		table.insert(log, ("%sのレベルが %d に上がった！"):format(name, m.Level))
		local known = {}
		for _, sid in ipairs(before) do
			known[sid] = true
		end
		for _, sid in ipairs(Stats.skillsAt(def, m.Level)) do
			local sk = DB.skills[sid]
			if not known[sid] and sk then
				table.insert(log, ("%sは%sを覚えた！"):format(name, sk.Name))
			end
		end
		before = Stats.skillsAt(def, m.Level)
	end
	Party.sync(player)
end

-- 仲間のレベルを 1 上げる（デバッグ用。経験値は 0 から。HP・MP は満タン）。新しいレベルを返す（いなければ nil）
function Party.levelUp(player, id)
	for _, m in ipairs(Party.list(player)) do
		if m.Id == id then
			m.Level += 1
			m.Exp = 0
			fill(m)
			Party.sync(player)
			return m.Level
		end
	end
	return nil
end

-- 主人公か仲間一人を、同じ形で扱うための窓口（道具・呪文を使う・使われるとき）。
-- id が nil か主人公の Id なら主人公。仲間にいなければ nil
--   { id, name, isLeader, hp(), maxHP(), mp(), maxMP(), setHP(v), setMP(v), level(), atk(), def(), skills() }
function Party.unit(player, id)
	if id == nil or id == DB.leader then
		local a = function(k)
			return player:GetAttribute(k) or 0
		end
		return {
			id = DB.leader,
			name = player.DisplayName,
			isLeader = true,
			hp = function()
				return a("HP")
			end,
			maxHP = function()
				return a("MaxHP")
			end,
			mp = function()
				return a("MP")
			end,
			maxMP = function()
				return a("MaxMP")
			end,
			setHP = function(v)
				player:SetAttribute("HP", math.clamp(v, 0, a("MaxHP")))
			end,
			setMP = function(v)
				player:SetAttribute("MP", math.clamp(v, 0, a("MaxMP")))
			end,
			level = function()
				return a("Level")
			end,
			atk = function()
				return S.PlayerData.totalAtk(player)
			end,
			def = function()
				return S.PlayerData.totalDef(player)
			end,
			skills = function()
				return S.PlayerData.skills(player)
			end,
		}
	end
	local m = Party.find(player, id)
	if not m then
		return nil
	end
	local def = DB.actors[m.Id]
	local function st()
		return Party.stats(m, player)
	end
	return {
		id = m.Id,
		name = def.Name or m.Id,
		isLeader = false,
		hp = function()
			return m.HP or st().MaxHP
		end,
		maxHP = function()
			return st().MaxHP
		end,
		mp = function()
			return m.MP or st().MaxMP
		end,
		maxMP = function()
			return st().MaxMP
		end,
		setHP = function(v)
			m.HP = math.clamp(v, 0, st().MaxHP)
			Party.sync(player)
		end,
		setMP = function(v)
			m.MP = math.clamp(v, 0, st().MaxMP)
			Party.sync(player)
		end,
		level = function()
			return m.Level
		end,
		atk = function()
			return st().Atk
		end,
		def = function()
			return st().Def
		end,
		skills = function()
			return Stats.skillsAt(def, m.Level)
		end,
	}
end

-- 仲間の装備を替える（"" で外す）。持ち物はパーティで一つなので、ほかの人が付けている分は使えない
function Party.equip(player, id, slot, itemId)
	local m = Party.find(player, id)
	if not m or (slot ~= "Weapon" and slot ~= "Armor") then
		return false
	end
	if itemId ~= "" then
		if DB.find(itemId) ~= string.lower(slot) then
			return false
		end
		local others = Party.equippedCount(player, itemId) - (m[slot] == itemId and 1 or 0)
		if S.PlayerData.itemCount(player, itemId) <= others then
			return false
		end
	end
	m[slot] = itemId
	Party.sync(player)
	return true
end

-- 戦闘の外の自然回復（仲間の分。主人公は PlayerData）
function Party.regen(player, rate)
	local list = Party.list(player)
	if #list == 0 then
		return
	end
	for _, m in ipairs(list) do
		local st = Party.stats(m, player)
		local hp, mp = m.HP or st.MaxHP, m.MP or st.MaxMP
		if hp <= 0 then
			continue -- 戦闘不能の人は回復しない
		end
		if hp < st.MaxHP then
			m.HP = math.min(st.MaxHP, hp + math.max(1, math.floor(st.MaxHP * rate)))
		end
		if mp < st.MaxMP then
			m.MP = math.min(st.MaxMP, mp + math.max(1, math.floor(st.MaxMP * rate)))
		end
	end
	Party.sync(player)
end

-- さくせんを決める（Lib/Tactics の名前）。決められなければ false
function Party.setTactic(player, id, tactic)
	local m = Party.find(player, id)
	if not m or not Tactics.valid(tactic) then
		return false
	end
	m.Tactic = tactic
	Party.sync(player)
	return true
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
	fill(m)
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
	fill(m)
	Party.sync(player)
	return m.Boost
end

-- 主人公と仲間の HP・MP がみな満タンで、だれも状態にかかっていないか（宿屋の「疲れていなければ無料」など。条件 Full）
function Party.allFull(player)
	if
		player:GetAttribute("HP") < player:GetAttribute("MaxHP")
		or player:GetAttribute("MP") < player:GetAttribute("MaxMP")
	then
		return false
	end
	-- 状態（毒など）にかかっている人がいても「満タン」ではない
	if S.States and next(S.States.names(player, nil)) ~= nil then
		return false
	end
	for _, m in ipairs(Party.list(player)) do
		local st = Party.stats(m, player)
		if (m.HP or st.MaxHP) < st.MaxHP or (m.MP or st.MaxMP) < st.MaxMP then
			return false
		end
		if S.States and next(S.States.names(player, m.Id)) ~= nil then
			return false
		end
	end
	return true
end

-- 主人公と仲間の HP・MP を満タンにする（宿屋・イベントの Heal・デバッグの全回復）
-- 戦闘不能（HP 0）の人は生き返らない（生き返るのは教会と全滅のとき）
function Party.healAll(player)
	if player:GetAttribute("HP") > 0 then
		player:SetAttribute("HP", player:GetAttribute("MaxHP"))
		player:SetAttribute("MP", player:GetAttribute("MaxMP"))
	end
	for _, m in ipairs(Party.list(player)) do
		fill(m)
	end
	Party.sync(player)
end

---------------------------------------------------------------- 戦闘不能と教会（docs/PARTY.md の S19）
-- 戦闘不能か（HP が 0）
function Party.isDead(player, id)
	local u = Party.unit(player, id)
	return u ~= nil and u.hp() <= 0
end

-- 戦闘不能の人の Id（主人公も含む。セーブに入れる）
function Party.deadList(player)
	local out = {}
	if player:GetAttribute("HP") <= 0 then
		table.insert(out, DB.leader)
	end
	for _, m in ipairs(Party.list(player)) do
		if m.HP == 0 then
			table.insert(out, m.Id)
		end
	end
	return out
end

-- 一人を生き返らせる（HP・MP 満タン）
function Party.revive(player, id)
	if id == nil or id == DB.leader then
		player:SetAttribute("HP", player:GetAttribute("MaxHP"))
		player:SetAttribute("MP", player:GetAttribute("MaxMP"))
		return true
	end
	local m = Party.find(player, id)
	if not m then
		return false
	end
	m.HP, m.MP = nil, nil
	Party.sync(player)
	return true
end

-- 全員を生き返らせて全回復する（全滅したときの強制の復活）
function Party.reviveAll(player)
	Party.revive(player, DB.leader)
	for _, m in ipairs(Party.list(player)) do
		m.HP, m.MP = nil, nil
	end
	Party.sync(player)
end

-- 教会の代金: 戦闘不能の人それぞれの レベル × Config.ReviveCostPerLevel の合計（だれもいなければ 0）
function Party.reviveCost(player)
	local per = Config.ReviveCostPerLevel or 10
	local cost = 0
	for _, id in ipairs(Party.deadList(player)) do
		local level = id == DB.leader and player:GetAttribute("Level") or Party.find(player, id).Level
		cost += level * per
	end
	return cost
end

-- 教会で生き返らせる（代金を払って、戦闘不能の人を全員）。だれもいない・お金が足りなければ false
function Party.churchRevive(player)
	local dead = Party.deadList(player)
	local cost = Party.reviveCost(player)
	if #dead == 0 or player:GetAttribute("Gold") < cost then
		return false
	end
	S.PlayerData.setGold(player, player:GetAttribute("Gold") - cost)
	for _, id in ipairs(dead) do
		Party.revive(player, id)
	end
	return true
end

-- セーブから読んだ戦闘不能の人を、HP 0 にする
function Party.applyDead(player, ids)
	for _, id in ipairs(ids or {}) do
		local u = Party.unit(player, id)
		if u then
			u.setHP(0)
		end
	end
end

-- 仲間から外す（装備は持ち物に残る）
function Party.remove(player, id)
	local list = Party.list(player)
	for i, m in ipairs(list) do
		if m.Id == id then
			table.remove(list, i)
			if S.States then
				S.States.clear(player, id) -- 外れたら状態も治る
			end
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
		table.insert(
			out,
			{ Id = m.Id, Level = m.Level, Exp = m.Exp, Weapon = m.Weapon, Armor = m.Armor, Tactic = m.Tactic }
		)
	end
	return out
end

return Party
