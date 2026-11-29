-- Lib/Database（データベースの引き方）の単体テスト
return function(t)
	local Database = require(game:GetService("ReplicatedStorage").RPG.Lib.Database)
	local expect = t.expect

	local db = Database.build({
		Items = { Potion = { Max = 5 }, Gem = {} },
		Weapons = { Sword = {} },
		Armors = { Shield = {} },
	})

	-- 持ち物の Id から種類が分かる
	t.test("finds the kind of an id", function()
		expect.equal((db.find("Potion")), "item")
		expect.equal((db.find("Sword")), "weapon")
		expect.equal((db.find("Shield")), "armor")
		expect.equal((db.find("Nothing")), nil)
	end)

	-- 持てる数: 道具は Max（省くと 99）、武器・防具は 1、知らないものは 0
	t.test("max stack per kind", function()
		expect.equal(db.maxOf("Potion"), 5)
		expect.equal(db.maxOf("Gem"), 99)
		expect.equal(db.maxOf("Sword"), 1)
		expect.equal(db.maxOf("Nothing"), 0)
	end)

	-- 表をまたいで同じ Id があれば、警告できるように一覧にする
	t.test("reports duplicate ids", function()
		local d = Database.build({ Items = { X = {} }, Weapons = { X = {} } })
		expect.deepEqual(d.duplicates, { "X" })
	end)

	-- 使える場面（Occasion）
	t.test("usable occasions", function()
		expect.truthy(Database.usableIn({ Occasion = "battle" }, "battle"))
		expect.falsy(Database.usableIn({ Occasion = "battle" }, "field"))
		expect.truthy(Database.usableIn({ Occasion = "always" }, "field"))
		expect.truthy(Database.usableIn({}, "field"))
		expect.falsy(Database.usableIn({ Occasion = "never" }, "battle"))
	end)

	t.test("menu entries hide unusable and put pressable first", function()
		local list = Database.menuEntries({
			{ id = "A", def = { Occasion = "battle" }, ok = false },
			{ id = "B", def = { Occasion = "field" }, ok = true },
			{ id = "C", def = {}, ok = true },
			{ id = "D", def = { Occasion = "always" }, ok = true },
			{ id = "E", def = { Occasion = "never" }, ok = true },
		}, "battle")
		local ids = {}
		for _, e in ipairs(list) do
			table.insert(ids, e.id)
		end
		expect.equal(table.concat(ids, ","), "C,D,A")
	end)
end
