--!strict
-- 戦闘のダメージ計算（純粋な関数。乱数は引数で受け取るので単体テストできる）
local BattleCalc = {}

-- 乱数の型。Random（:NextNumber）か、テストでは決まった値を返す表
export type Rng = { NextNumber: (self: any, min: number, max: number) -> number }

-- 基本値に ±15% のぶれを付ける。最低 1
function BattleCalc.roll(base: number, rng: Rng): number
	return math.max(1, math.floor(base * rng:NextNumber(0.85, 1.15) + 0.5))
end

-- 物理攻撃: 攻撃力 − 防御力の半分
function BattleCalc.physical(atk: number, def: number, rng: Rng): number
	return BattleCalc.roll(atk - def / 2, rng)
end

-- 呪文（ファイア）: 防御を無視して、レベルで強くなる
function BattleCalc.fire(level: number, rng: Rng): number
	return BattleCalc.roll(6 + level * 3, rng)
end

-- 身を守っているときは半分（最低 1）
function BattleCalc.defended(damage: number): number
	return math.max(1, math.floor(damage / 2))
end

return BattleCalc
