--!strict
-- 主人公の能力値と経験値の計算（純粋な関数。単体テストあり）
local Config = require(script.Parent.Parent.Config)

local Stats = {}

export type BaseStats = { MaxHP: number, MaxMP: number, Atk: number, Def: number }

-- 次のレベルまでに必要な経験値
function Stats.expToNext(level: number): number
	return math.floor(Config.ExpCurve.Base * level ^ Config.ExpCurve.Power)
end

-- レベルに応じた能力値（装備の分は含まない）
function Stats.forLevel(level: number): BaseStats
	local out = {}
	for stat, base in pairs(Config.Base) do
		out[stat] = base + (Config.Growth[stat] or 0) * (level - 1)
	end
	return out :: any
end

return Stats
