--!strict
-- 特徴（装備や状態が持つ能力の増減）の合計（純粋な関数。単体テストあり）
--   { Param = "Atk", Value = 4 }   能力値に足す（Atk・Def・MaxHP・MaxMP）
local Traits = {}

export type Bonus = { Atk: number, Def: number, MaxHP: number, MaxMP: number }

-- 定義（Traits を持つ表）のリストから、能力の増減の合計を出す
function Traits.sum(defs: { any }): Bonus
	local out = { Atk = 0, Def = 0, MaxHP = 0, MaxMP = 0 }
	for _, def in ipairs(defs) do
		for _, tr in ipairs(def and def.Traits or {}) do
			if tr.Param and out[tr.Param] ~= nil and typeof(tr.Value) == "number" then
				out[tr.Param] += tr.Value
			end
		end
	end
	return out
end

return Traits
