-- Lib/Traits（特徴の合計）の単体テスト
return function(t)
	local Traits = require(game:GetService("ReplicatedStorage").RPG.Lib.Traits)
	local expect = t.expect

	-- 複数の装備の特徴を足し合わせる。知らない能力や数でない値は無視する
	t.test("sums traits of several definitions", function()
		local sword = { Traits = { { Param = "Atk", Value = 4 } } }
		local shield = { Traits = { { Param = "Def", Value = 3 }, { Param = "MaxHP", Value = 10 } } }
		local odd = { Traits = { { Param = "Luck", Value = 5 }, { Param = "Atk", Value = "x" } } }
		expect.deepEqual(Traits.sum({ sword, shield, odd }), { Atk = 4, Def = 3, MaxHP = 10, MaxMP = 0 })
	end)

	-- 何も無ければ 0
	t.test("empty is zero", function()
		expect.deepEqual(Traits.sum({}), { Atk = 0, Def = 0, MaxHP = 0, MaxMP = 0 })
	end)
end
