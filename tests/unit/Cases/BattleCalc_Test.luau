-- Lib/BattleCalc（ダメージ計算）の単体テスト。乱数は決まった値を返すものに置き換える
return function(t)
	local BattleCalc = require(game:GetService("ReplicatedStorage").RPG.Lib.BattleCalc)
	local expect = t.expect

	-- NextNumber がいつも factor を返す乱数（ぶれの倍率を固定する）
	local function fixed(factor)
		return {
			NextNumber = function()
				return factor
			end,
		}
	end

	-- ぶれが無いとき（倍率 1.0）は基本値そのまま
	t.test("roll returns the base at factor 1.0", function()
		expect.equal(BattleCalc.roll(20, fixed(1.0)), 20)
	end)

	-- ぶれは ±15%（倍率 0.85〜1.15）で、四捨五入する
	t.test("roll applies the factor and rounds", function()
		expect.equal(BattleCalc.roll(20, fixed(0.85)), 17)
		expect.equal(BattleCalc.roll(20, fixed(1.15)), 23)
	end)

	-- 計算結果が 0 以下でも、ダメージは最低 1
	t.test("roll never goes below 1", function()
		expect.equal(BattleCalc.roll(0, fixed(1.0)), 1)
		expect.equal(BattleCalc.roll(-10, fixed(1.0)), 1)
	end)

	-- 物理攻撃は 攻撃力 − 防御力の半分
	t.test("physical damage is attack minus half defense", function()
		expect.equal(BattleCalc.physical(20, 4, fixed(1.0)), 18)
	end)

	-- ファイアは防御に関係なく 6 + レベル×3
	t.test("fire damage depends on level only", function()
		expect.equal(BattleCalc.fire(1, fixed(1.0)), 9)
		expect.equal(BattleCalc.fire(5, fixed(1.0)), 21)
	end)

	-- 身を守ると半分（切り捨て）、ただし最低 1
	t.test("defending halves damage with a minimum of 1", function()
		expect.equal(BattleCalc.defended(9), 4)
		expect.equal(BattleCalc.defended(1), 1)
	end)
end
