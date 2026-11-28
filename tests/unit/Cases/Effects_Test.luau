-- Lib/Effects（技や道具の効果）の単体テスト。乱数はぶれ無しに固定する
return function(t)
	local Effects = require(game:GetService("ReplicatedStorage").RPG.Lib.Effects)
	local expect = t.expect
	local rng = {
		NextNumber = function()
			return 1.0
		end,
	}
	local user = { level = 5, atk = 20 }
	local function target(hp, mp)
		return { hp = hp, maxHP = 50, mp = mp or 0, maxMP = 10, def = 8 }
	end

	-- 呪文のダメージは防御を無視して Base + PerLevel × レベル（ファイアと同じ式）
	t.test("magic damage ignores defense", function()
		local r = Effects.apply({ { Damage = "magic", Base = 6, PerLevel = 3 } }, user, target(50), rng)
		expect.deepEqual(r, { { kind = "damage", amount = 21 } })
	end)

	-- 物理ダメージは 攻撃 × Rate − 防御の半分
	t.test("physical damage uses attack and defense", function()
		local r = Effects.apply({ { Damage = "physical", Rate = 1.5 } }, user, target(50), rng)
		expect.equal(r[1].amount, 26)
	end)

	-- 回復は最大を超えない
	t.test("recovery is capped at max", function()
		expect.equal(Effects.apply({ { RecoverHP = 20 } }, user, target(10), rng)[1].amount, 20)
		expect.equal(Effects.apply({ { RecoverHP = 20 } }, user, target(45), rng)[1].amount, 5)
		expect.equal(Effects.apply({ { RecoverMP = 5 } }, user, target(50, 8), rng)[1].amount, 2)
	end)

	-- 状態をつける・治す
	t.test("state effects", function()
		local r = Effects.apply({ { AddState = "Poison" }, { RemoveState = "Sleep" } }, user, target(50), rng)
		expect.deepEqual(r, { { kind = "addState", state = "Poison" }, { kind = "removeState", state = "Sleep" } })
	end)

	-- 効果は上から順に当てる（2つ目の回復は、1つ目の後の HP から計算）
	t.test("effects apply in order", function()
		local r = Effects.apply({ { RecoverHP = 30 }, { RecoverHP = 30 } }, user, target(10), rng)
		expect.equal(r[1].amount, 30)
		expect.equal(r[2].amount, 10)
	end)
end
