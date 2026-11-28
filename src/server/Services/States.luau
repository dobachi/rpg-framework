-- 状態（毒・眠りなど）の部品。プレイヤーごとに、かかっている状態と残りターン数を持つ。
-- クライアントには属性 States（JSON: Id → 名前）で伝える。セーブはしない（読み込むと治っている）
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HttpService = game:GetService("HttpService")

local S = require(script.Parent)
local Lib = ReplicatedStorage:WaitForChild("RPG"):WaitForChild("Lib")
local DB = require(Lib:WaitForChild("GameDB"))
local StateCalc = require(Lib:WaitForChild("StateCalc"))

local States = {}
local active: { [Player]: { [string]: number } } = setmetatable({}, { __mode = "k" }) :: any
local rng = Random.new()

local function list(player)
	local a = active[player]
	if not a then
		a = {}
		active[player] = a
	end
	return a
end

local function sync(player)
	local names = {}
	for id in pairs(list(player)) do
		local def = DB.states[id]
		names[id] = def and def.Name or id
	end
	player:SetAttribute("States", HttpService:JSONEncode(names))
	S.PlayerData.recalc(player) -- 状態の特徴（能力の増減）を入れる
end

function States.has(player, id)
	return list(player)[id] ~= nil
end

-- 能力の増減の計算に使う、かかっている状態の定義
function States.defs(player)
	local out = {}
	for id in pairs(list(player)) do
		table.insert(out, DB.states[id])
	end
	return out
end

-- かける。かかったら文章を返す（知らない状態・もうかかっているなら nil）
function States.add(player, id)
	local def = DB.states[id]
	if not def or States.has(player, id) then
		return nil
	end
	list(player)[id] = StateCalc.turnsFor(def, rng)
	sync(player)
	return (def.AddText or "%sは%sになった！"):format(player.DisplayName, def.Name)
end

-- 治す。治ったら文章を返す
function States.remove(player, id)
	local def = DB.states[id]
	if not States.has(player, id) then
		return nil
	end
	list(player)[id] = nil
	sync(player)
	return (def and def.RemoveText or "%sの%sが治った！"):format(player.DisplayName, def and def.Name or id)
end

-- すべて治す（宿屋・全回復・全滅からの復活・読み込み）
function States.clear(player)
	active[player] = {}
	sync(player)
end

-- 効果の結果（Lib/Effects の addState / removeState）を当てて、文章を返す
function States.applyResult(player, r, _place)
	if r.kind == "addState" then
		return States.add(player, r.state)
	elseif r.kind == "removeState" then
		return States.remove(player, r.state)
	end
	return nil
end

-- 戦闘のターンの終わり: ダメージと、時間で治った状態の文章を log に足す
function States.endTurn(player, log)
	local damages, expired = StateCalc.tick(list(player), DB.states, player:GetAttribute("MaxHP"))
	for _, d in ipairs(damages) do
		local def = DB.states[d.id]
		player:SetAttribute("HP", math.max(0, player:GetAttribute("HP") - d.amount))
		table.insert(log, {
			text = (def.TurnText or "%sは%sで %d のダメージ！"):format(player.DisplayName, def.Name, d.amount),
			fx = { kind = "hitPlayer", amount = d.amount },
		})
	end
	for _, id in ipairs(expired) do
		local def = DB.states[id]
		table.insert(log, (def.RemoveText or "%sの%sが治った！"):format(player.DisplayName, def.Name))
	end
	if #damages > 0 or #expired > 0 then
		sync(player)
	end
end

-- 行動できない状態なら、その文章を返す
function States.blocked(player)
	local id = StateCalc.cannotAct(list(player), DB.states)
	if id then
		local def = DB.states[id]
		return (def.BlockedText or "%sは%sで動けない！"):format(player.DisplayName, def.Name)
	end
	return nil
end

-- 戦闘が終わったとき（治るものだけ治す）
function States.endBattle(player)
	if #StateCalc.endBattle(list(player), DB.states) > 0 then
		sync(player)
	end
end

return States
