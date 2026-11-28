--!strict
-- 効果（技や道具を使ったときの結果）の計算（純粋な関数。単体テストあり）
-- 効果のリストを上から順に当てて、結果のリストを返す。実際に HP などを変えるのは呼ぶ側
--   { Damage = "physical", Rate = 1 }               物理ダメージ（使う人の攻撃 × Rate − 相手の防御の半分）
--   { Damage = "magic", Base = 6, PerLevel = 3 }    呪文のダメージ（防御を無視。Base + PerLevel × レベル）
--   { RecoverHP = 20 } / { RecoverMP = 5 }          回復（最大を超えない）
--   { AddState = "Poison" } / { RemoveState = "Poison" }  状態をつける／治す
local BattleCalc = require(script.Parent.BattleCalc)

local Effects = {}

export type User = { level: number, atk: number }
export type Target = { hp: number, maxHP: number, mp: number, maxMP: number, def: number }
export type Result = { kind: string, amount: number?, state: string? }

function Effects.apply(effects: { any }, user: User, target: Target, rng: BattleCalc.Rng): { Result }
	local out: { Result } = {}
	local hp, mp = target.hp, target.mp
	for _, e in ipairs(effects) do
		if e.Damage == "physical" then
			local dmg = BattleCalc.physical(user.atk * (e.Rate or 1), target.def, rng)
			hp -= dmg
			table.insert(out, { kind = "damage", amount = dmg })
		elseif e.Damage == "magic" then
			local dmg = BattleCalc.roll((e.Base or 0) + (e.PerLevel or 0) * user.level, rng)
			hp -= dmg
			table.insert(out, { kind = "damage", amount = dmg })
		elseif e.RecoverHP ~= nil then
			local amount = math.max(0, math.min(e.RecoverHP, target.maxHP - hp))
			hp += amount
			table.insert(out, { kind = "recoverHP", amount = amount })
		elseif e.RecoverMP ~= nil then
			local amount = math.max(0, math.min(e.RecoverMP, target.maxMP - mp))
			mp += amount
			table.insert(out, { kind = "recoverMP", amount = amount })
		elseif e.AddState ~= nil then
			table.insert(out, { kind = "addState", state = e.AddState })
		elseif e.RemoveState ~= nil then
			table.insert(out, { kind = "removeState", state = e.RemoveState })
		end
	end
	return out
end

return Effects
