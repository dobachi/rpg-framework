-- Lib/Inventory（持ち物）の単体テスト
return function(t)
	local Inventory = require(game:GetService("ReplicatedStorage").RPG.Lib.Inventory)
	local expect = t.expect

	-- 上限まで増やし、実際に増えた数を返す
	t.test("add respects the max", function()
		local inv = {}
		expect.equal(Inventory.add(inv, "A", 3, 5), 3)
		expect.equal(Inventory.add(inv, "A", 4, 5), 2)
		expect.equal(Inventory.count(inv, "A"), 5)
		expect.equal(Inventory.add(inv, "A", 1, 5), 0)
	end)

	-- 足りなければ減らさない。0 になったら消える
	t.test("remove needs enough", function()
		local inv = { A = 2 }
		expect.falsy(Inventory.remove(inv, "A", 3))
		expect.equal(inv.A, 2)
		expect.truthy(Inventory.remove(inv, "A", 2))
		expect.equal(inv.A, nil)
		expect.equal(Inventory.count(inv, "A"), 0)
	end)

	-- 補正: 知らない Id・数でないもの・0 以下を捨て、上限に収め、小数は切り捨てる
	t.test("sanitize cleans the table", function()
		local function maxOf(id)
			return ({ A = 9, B = 1 })[id] or 0
		end
		local inv = Inventory.sanitize({ A = 12.7, B = 1, C = 3, D = "x", E = -1, [1] = 2 }, maxOf)
		expect.deepEqual(inv, { A = 9, B = 1 })
		expect.deepEqual(Inventory.sanitize("bad", maxOf), {})
	end)
end
