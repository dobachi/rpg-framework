--!strict
-- 主人公の能力値・経験値・覚えている技の計算（純粋な関数。単体テストあり）
-- actor はゲームの Data/Actors の一人分（Base・Growth・ExpCurve・Skills）
local Stats = {}

export type BaseStats = { MaxHP: number, MaxMP: number, Atk: number, Def: number }
export type Actor = {
	Base: BaseStats,
	Growth: BaseStats,
	ExpCurve: { Base: number, Power: number },
	Skills: { { Level: number, Skill: string } }?,
}

-- 次のレベルまでに必要な経験値
function Stats.expToNext(actor: Actor, level: number): number
	return math.floor(actor.ExpCurve.Base * level ^ actor.ExpCurve.Power)
end

-- レベルに応じた能力値（装備の分は含まない）
function Stats.forLevel(actor: Actor, level: number): BaseStats
	local out = {}
	for stat, base in pairs(actor.Base :: any) do
		out[stat] = base + ((actor.Growth :: any)[stat] or 0) * (level - 1)
	end
	return out :: any
end

-- そのレベルで覚えている技の Id（覚える順）
function Stats.skillsAt(actor: Actor, level: number): { string }
	local out = {}
	for _, s in ipairs(actor.Skills or {}) do
		if level >= s.Level then
			table.insert(out, s.Skill)
		end
	end
	return out
end

return Stats
