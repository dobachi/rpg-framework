-- Lib/PartyCalc（仲間の記録の補正・加えられるか）の単体テスト
return function(t)
	local PartyCalc = require(game:GetService("ReplicatedStorage").RPG.Lib.PartyCalc)
	local expect = t.expect

	local curve = { Base = 10, Power = 1.5 }
	local actors = {
		Hero = { ExpCurve = curve },
		A = { ExpCurve = curve, JoinLevel = 3 },
		B = { ExpCurve = curve },
		C = { ExpCurve = curve },
		D = { ExpCurve = curve },
	}
	local kinds = { Sword = "weapon", Shield = "armor" }
	local function ctx(inv, used)
		return {
			actors = actors,
			leader = "Hero",
			max = 3,
			find = function(id)
				return kinds[id]
			end,
			inventory = inv or {},
			used = used,
		}
	end

	t.test("drops unknown, leader, duplicates and extras", function()
		local list = PartyCalc.sanitize({
			{ Id = "A", Level = 5 },
			{ Id = "Ghost" },
			{ Id = "Hero" },
			{ Id = "A" },
			{ Id = "B" },
			{ Id = "C" },
			{ Id = "D" },
		}, ctx())
		local ids = {}
		for _, m in ipairs(list) do
			table.insert(ids, m.Id)
		end
		expect.equal(table.concat(ids, ","), "A,B,C")
		expect.equal(list[1].Level, 5)
	end)

	t.test("missing level uses the join level and exp is clamped", function()
		local list = PartyCalc.sanitize({ { Id = "A", Exp = 99999 } }, ctx())
		expect.equal(list[1].Level, 3)
		expect.truthy(list[1].Exp < 10 * 3 ^ 1.5)
	end)

	t.test("non-table data is an empty party", function()
		expect.equal(#PartyCalc.sanitize("x", ctx()), 0)
		expect.equal(#PartyCalc.sanitize(nil, ctx()), 0)
	end)

	t.test("equipment needs enough items and the right kind", function()
		-- 剣は 1 本だけで主人公が使っている。盾は 1 枚ある
		local list = PartyCalc.sanitize({
			{ Id = "A", Weapon = "Sword", Armor = "Shield" },
			{ Id = "B", Weapon = "Shield", Armor = "Shield" },
		}, ctx({ Sword = 1, Shield = 1 }, { Sword = 1 }))
		expect.equal(list[1].Weapon, "")
		expect.equal(list[1].Armor, "Shield")
		expect.equal(list[2].Weapon, "")
		expect.equal(list[2].Armor, "")
	end)

	t.test("can add tells why not", function()
		local members = { { Id = "A" }, { Id = "B" } }
		expect.equal(PartyCalc.canAdd(members, "C", ctx()), nil)
		expect.equal(PartyCalc.canAdd(members, "A", ctx()), "already")
		expect.equal(PartyCalc.canAdd(members, "Hero", ctx()), "unknown")
		expect.equal(PartyCalc.canAdd(members, "Ghost", ctx()), "unknown")
		table.insert(members, { Id = "C" })
		expect.equal(PartyCalc.canAdd(members, "D", ctx()), "full")
	end)

	t.test("counts equipped items", function()
		local members = {
			{ Id = "A", Weapon = "Sword", Armor = "" },
			{ Id = "B", Weapon = "Sword", Armor = "Shield" },
		}
		expect.equal(PartyCalc.equippedCount(members, "Sword"), 2)
		expect.equal(PartyCalc.equippedCount(members, "Shield"), 1)
	end)
end
