-- Lib/StateCalc（状態の計算）の単体テスト
return function(t)
	local StateCalc = require(game:GetService("ReplicatedStorage").RPG.Lib.StateCalc)
	local expect = t.expect

	local defs = {
		Poison = { TurnDamageRate = 0.1 },
		Sleep = { CannotAct = true, Turns = { 2, 3 }, RemoveAtBattleEnd = true },
		Weak = { Turns = { 1, 1 } },
	}

	-- ターン数: Turns があれば範囲から選び、無ければ治すまで（-1）
	t.test("turns are chosen from the range", function()
		local rng = {
			NextInteger = function(_, _a, b)
				return b
			end,
		}
		expect.equal(StateCalc.turnsFor(defs.Sleep, rng), 3)
		expect.equal(StateCalc.turnsFor(defs.Poison, rng), -1)
	end)

	-- 毒は最大 HP の割合のダメージ（最低 1）。治すまで続く
	t.test("poison damages every turn", function()
		local active = { Poison = -1 }
		local dmg = StateCalc.tick(active, defs, 45)
		expect.deepEqual(dmg, { { id = "Poison", amount = 4 } })
		expect.equal(active.Poison, -1)
		dmg = StateCalc.tick(active, defs, 5)
		expect.equal(dmg[1].amount, 1)
	end)

	-- ターン数のある状態は、0 になったら終わる
	t.test("timed states expire", function()
		local active = { Weak = 1, Sleep = 2 }
		local _, expired = StateCalc.tick(active, defs, 30)
		expect.deepEqual(expired, { "Weak" })
		expect.equal(active.Sleep, 1)
		_, expired = StateCalc.tick(active, defs, 30)
		expect.deepEqual(expired, { "Sleep" })
		expect.deepEqual(active, {})
	end)

	-- 行動できない状態
	t.test("cannot act while asleep", function()
		expect.equal(StateCalc.cannotAct({ Sleep = 2, Poison = -1 }, defs), "Sleep")
		expect.equal(StateCalc.cannotAct({ Poison = -1 }, defs), nil)
	end)

	-- 戦闘の終わりに治るものだけ外れる
	t.test("battle end removes only marked states", function()
		local active = { Sleep = 2, Poison = -1 }
		expect.deepEqual(StateCalc.endBattle(active, defs), { "Sleep" })
		expect.deepEqual(active, { Poison = -1 })
	end)
end
