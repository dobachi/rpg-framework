--!strict
-- 状態（毒・眠りなど）の計算（純粋な関数。単体テストあり）
-- 状態の定義（ゲームの Data/States）:
--   Name           名前（「毒」など）
--   Traits         かかっている間の能力の増減（Lib/Traits と同じ書き方）
--   TurnDamageRate 戦闘で毎ターンの終わりに、最大 HP のこの割合のダメージ（最低 1）
--   Turns          続くターン数 { 最小, 最大 }。省くと治すまで続く
--   CannotAct      true なら、かかっている間は行動できない（眠りなど）
--   RemoveAtBattleEnd  true なら戦闘が終わると治る
local StateCalc = {}

export type Active = { [string]: number } -- 状態の Id → 残りターン数（-1 は治すまで）

-- かけるときの残りターン数を決める
function StateCalc.turnsFor(def: any, rng: { NextInteger: (any, number, number) -> number }): number
	local t = def and def.Turns
	if typeof(t) == "table" and typeof(t[1]) == "number" then
		return rng:NextInteger(t[1], t[2] or t[1])
	end
	return -1
end

-- ターンの終わり: ダメージの一覧と、終わった状態の Id を返す（active は書きかえる）
function StateCalc.tick(
	active: Active,
	defs: { [string]: any },
	maxHP: number
): ({ { id: string, amount: number } }, { string })
	local damages, expired = {}, {}
	local ids = {}
	for id in pairs(active) do
		table.insert(ids, id)
	end
	table.sort(ids) -- 毎回同じ順にする
	for _, id in ipairs(ids) do
		local def = defs[id]
		if def and typeof(def.TurnDamageRate) == "number" then
			table.insert(damages, { id = id, amount = math.max(1, math.floor(maxHP * def.TurnDamageRate)) })
		end
		local left = active[id]
		if left > 0 then
			left -= 1
			if left == 0 then
				active[id] = nil
				table.insert(expired, id)
			else
				active[id] = left
			end
		end
	end
	return damages, expired
end

-- 行動できない状態にかかっているか
function StateCalc.cannotAct(active: Active, defs: { [string]: any }): string?
	for id in pairs(active) do
		if defs[id] and defs[id].CannotAct then
			return id
		end
	end
	return nil
end

-- 戦闘の終わりに治る状態を外し、外した Id を返す
function StateCalc.endBattle(active: Active, defs: { [string]: any }): { string }
	local removed = {}
	for id in pairs(active) do
		if defs[id] and defs[id].RemoveAtBattleEnd then
			table.insert(removed, id)
		end
	end
	for _, id in ipairs(removed) do
		active[id] = nil
	end
	table.sort(removed)
	return removed
end

return StateCalc
