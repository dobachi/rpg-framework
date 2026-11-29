-- Lib/Tactics（さくせんの行動の決め方）の単体テスト
return function(t)
	local Tactics = require(game:GetService("ReplicatedStorage").RPG.Lib.Tactics)
	local expect = t.expect
	local skills = {
		Fire = { MpCost = 3, Target = "enemy", Effects = { { Damage = "magic", Base = 6, PerLevel = 3 } } },
		Blaze = { MpCost = 8, Target = "enemy", Effects = { { Damage = "magic", Base = 20, PerLevel = 5 } } },
		Heal = { MpCost = 4, Target = "self", Effects = { { RecoverHP = 30 } } },
		FieldOnly = { MpCost = 1, Target = "self", Occasion = "field", Effects = { { RecoverHP = 99 } } },
	}
	local function usable(def)
		return def.Occasion ~= "field"
	end
	local function allies(list)
		local out = {}
		for _, a in ipairs(list) do
			table.insert(out, { id = a[1], hp = a[2], maxHP = a[3] })
		end
		return out
	end

	t.test("manual and unknown tactics decide nothing", function()
		expect.equal(Tactics.choose("manual", { id = "A", mp = 9, skills = {} }, {}, skills, usable), nil)
		expect.equal(Tactics.choose("bogus", { id = "A", mp = 9, skills = {} }, {}, skills, usable), nil)
	end)

	t.test("attack uses the strongest affordable spell", function()
		local me = { id = "M", mp = 10, skills = { "Fire", "Blaze" } }
		expect.equal(Tactics.choose("attack", me, {}, skills, usable), "skill:Blaze")
		me.mp = 5
		expect.equal(Tactics.choose("attack", me, {}, skills, usable), "skill:Fire")
		me.mp = 1
		expect.equal(Tactics.choose("attack", me, {}, skills, usable), "attack")
	end)

	t.test("balanced heals the weakest under 40 percent", function()
		local me = { id = "P", mp = 10, skills = { "Heal" } }
		local list = allies({ { "H", 50, 100 }, { "W", 30, 100 }, { "P", 35, 100 } })
		expect.equal(Tactics.choose("balanced", me, list, skills, usable), "skill:Heal>W")
		list = allies({ { "H", 50, 100 }, { "W", 41, 100 } })
		expect.equal(Tactics.choose("balanced", me, list, skills, usable), "attack")
	end)

	t.test("heal tactic heals under 60 percent", function()
		local me = { id = "P", mp = 10, skills = { "Heal" } }
		expect.equal(Tactics.choose("heal", me, allies({ { "H", 55, 100 } }), skills, usable), "skill:Heal>H")
	end)

	t.test("no heal without MP or with field-only spells", function()
		local me = { id = "P", mp = 3, skills = { "Heal" } }
		expect.equal(Tactics.choose("heal", me, allies({ { "H", 10, 100 } }), skills, usable), "attack")
		me = { id = "P", mp = 10, skills = { "FieldOnly" } }
		expect.equal(Tactics.choose("heal", me, allies({ { "H", 10, 100 } }), skills, usable), "attack")
	end)

	t.test("fallen allies are not healed", function()
		local me = { id = "P", mp = 10, skills = { "Heal" } }
		expect.equal(Tactics.choose("heal", me, allies({ { "W", 0, 100 } }), skills, usable), "attack")
	end)
end
