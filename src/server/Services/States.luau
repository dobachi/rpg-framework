-- 状態（毒・眠りなど）の部品。プレイヤーごと・人（主人公と仲間）ごとに、かかっている状態と残りターン数を持つ。
-- who は人の Id（省くか主人公の Id なら主人公）。
-- 画面には、主人公は属性 States（JSON: Id → 名前）、仲間は属性 Party の States で伝える。セーブはしない（読み込むと治っている）
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HttpService = game:GetService("HttpService")

local S = require(script.Parent)
local Lib = ReplicatedStorage:WaitForChild("RPG"):WaitForChild("Lib")
local DB = require(Lib:WaitForChild("GameDB"))
local StateCalc = require(Lib:WaitForChild("StateCalc"))

local States = {}
-- [player] = { [人の Id] = { [状態の Id] = 残りターン数 } }
local active: { [Player]: { [string]: { [string]: number } } } = setmetatable({}, { __mode = "k" }) :: any
local rng = Random.new()

local function key(who)
	return (who == nil or who == "") and DB.leader or who
end

local function list(player, who)
	local all = active[player]
	if not all then
		all = {}
		active[player] = all
	end
	local k = key(who)
	if not all[k] then
		all[k] = {}
	end
	return all[k]
end

-- その人の名前（文章に使う）
local function nameOf(player, who)
	local k = key(who)
	if k == DB.leader then
		return player.DisplayName
	end
	local def = DB.actors[k]
	return def and def.Name or k
end

-- かかっている状態の名前（Id → 名前）
function States.names(player, who)
	local names = {}
	for id in pairs(list(player, who)) do
		local def = DB.states[id]
		names[id] = def and def.Name or id
	end
	return names
end

local function sync(player, who)
	if key(who) == DB.leader then
		player:SetAttribute("States", HttpService:JSONEncode(States.names(player, who)))
		S.PlayerData.recalc(player) -- 状態の特徴（能力の増減）を入れる
	else
		S.Party.sync(player) -- 仲間の値（状態の特徴を含む）と状態の名前を伝えなおす
	end
end

function States.has(player, id, who)
	return list(player, who)[id] ~= nil
end

-- 能力の増減の計算に使う、かかっている状態の定義
function States.defs(player, who)
	local out = {}
	for id in pairs(list(player, who)) do
		table.insert(out, DB.states[id])
	end
	return out
end

-- かける。かかったら文章を返す（知らない状態・もうかかっているなら nil）
function States.add(player, id, who)
	local def = DB.states[id]
	if not def or States.has(player, id, who) then
		return nil
	end
	list(player, who)[id] = StateCalc.turnsFor(def, rng)
	sync(player, who)
	return (def.AddText or "%sは%sになった！"):format(nameOf(player, who), def.Name)
end

-- 治す。治ったら文章を返す
function States.remove(player, id, who)
	local def = DB.states[id]
	if not States.has(player, id, who) then
		return nil
	end
	list(player, who)[id] = nil
	sync(player, who)
	return (def and def.RemoveText or "%sの%sが治った！"):format(nameOf(player, who), def and def.Name or id)
end

-- すべて治す。who を省くと全員（宿屋・全回復・全滅からの復活・読み込み）
function States.clear(player, who)
	if who == nil then
		active[player] = {}
		sync(player, nil)
		if S.Party then
			S.Party.sync(player)
		end
		return
	end
	list(player, who)
	active[player][key(who)] = {}
	sync(player, who)
end

-- 効果の結果（Lib/Effects の addState / removeState）を、その人に当てて、文章を返す
function States.applyResult(player, r, _place, who)
	if r.kind == "addState" then
		return States.add(player, r.state, who)
	elseif r.kind == "removeState" then
		return States.remove(player, r.state, who)
	end
	return nil
end

-- 戦闘のターンの終わり: その人のダメージと、時間で治った状態の文章を log に足す
function States.endTurn(player, log, who)
	local unit = S.Party.unit(player, key(who))
	if not unit then
		return
	end
	local damages, expired = StateCalc.tick(list(player, who), DB.states, unit.maxHP())
	for _, d in ipairs(damages) do
		local def = DB.states[d.id]
		unit.setHP(unit.hp() - d.amount)
		table.insert(log, {
			text = (def.TurnText or "%sは%sで %d のダメージ！"):format(unit.name, def.Name, d.amount),
			fx = { kind = "hitPlayer", amount = d.amount },
		})
	end
	for _, id in ipairs(expired) do
		local def = DB.states[id]
		table.insert(log, (def.RemoveText or "%sの%sが治った！"):format(unit.name, def.Name))
	end
	if #damages > 0 or #expired > 0 then
		sync(player, who)
	end
end

-- 行動できない状態なら、その文章を返す
function States.blocked(player, who)
	local id = StateCalc.cannotAct(list(player, who), DB.states)
	if id then
		local def = DB.states[id]
		return (def.BlockedText or "%sは%sで動けない！"):format(nameOf(player, who), def.Name)
	end
	return nil
end

-- 戦闘が終わったとき（治るものだけ治す。全員）
function States.endBattle(player)
	for k, a in pairs(active[player] or {}) do
		if #StateCalc.endBattle(a, DB.states) > 0 then
			sync(player, k)
		end
	end
end

return States
