-- Lib/SaveData（セーブデータの補正）の単体テスト
return function(t)
	local Lib = game:GetService("ReplicatedStorage").RPG.Lib
	local SaveData = require(Lib.SaveData)
	local Database = require(Lib.Database)
	local expect = t.expect

	-- テスト用の小さな世界：経験値は 10×レベル、道具 Herb は5個まで、武器1つ・防具1つ、クエスト2つ
	local db = Database.build({ Items = { Herb = { Max = 5 } }, Weapons = { Sword = {} }, Armors = { Shield = {} } })
	local ctx = {
		expToNext = function(level)
			return 10 * level
		end,
		find = db.find,
		maxOf = db.maxOf,
		quests = { { Count = 3 }, { Count = 1 } },
		legacyHerbs = "Herb",
		actors = {
			Hero = { ExpCurve = { Base = 10, Power = 1 } },
			Mage = { ExpCurve = { Base = 10, Power = 1 } },
		},
		leader = "Hero",
		partyMax = 3,
	}

	-- 正しいデータは、そのまま返る
	t.test("keeps valid data as is", function()
		local data = {
			Level = 4,
			Exp = 7,
			Gold = 123,
			Inventory = { Herb = 3, Sword = 1, Shield = 1 },
			Weapon = "Sword",
			Armor = "Shield",
			Respawn = "Town.Inn",
			QuestIndex = 2,
			QuestState = "active",
			QuestCount = 1,
			Kills = 12,
			Cleared = true,
			Flags = { BridgeFixed = true },
			Vars = { Talks = 3 },
			SelfFlags = { ["Chest1:A"] = true },
			Party = { { Id = "Mage", Level = 2, Exp = 5, Weapon = "", Armor = "", Tactic = "heal" } },
			Dead = {},
		}
		expect.deepEqual(SaveData.sanitize(data, ctx), data)
	end)

	-- データが無い（はじめて遊ぶ）ときは、はじめの状態
	t.test("returns defaults for missing data", function()
		expect.deepEqual(SaveData.sanitize(nil, ctx), {
			Level = 1,
			Exp = 0,
			Gold = 0,
			Inventory = {},
			Weapon = "",
			Armor = "",
			Respawn = "",
			QuestIndex = 1,
			QuestState = "none",
			QuestCount = 0,
			Kills = 0,
			Cleared = false,
			Flags = {},
			Vars = {},
			SelfFlags = {},
			Party = {},
			Dead = {},
		})
	end)

	-- 範囲外の数は、範囲内に収める（レベルは1以上、経験値は次のレベル未満、薬草は上限まで、お金は0以上）
	t.test("clamps numbers into range", function()
		local d = SaveData.sanitize({ Level = -5, Exp = 99999, Inventory = { Herb = 50 }, Gold = -10, Kills = -3 }, ctx)
		expect.equal(d.Level, 1)
		expect.equal(d.Exp, 9)
		expect.equal(d.Inventory.Herb, 5)
		expect.equal(d.Gold, 0)
		expect.equal(d.Kills, 0)
	end)

	-- 小数は切り捨てる
	t.test("floors fractional numbers", function()
		expect.equal(SaveData.sanitize({ Gold = 12.9 }, ctx).Gold, 12)
	end)

	-- 存在しないもの・種類の違うもの・持っていないものは装備しない
	t.test("drops unknown, wrong-kind or unowned equipment", function()
		local d = SaveData.sanitize({ Inventory = { Herb = 1 }, Weapon = "Bogus", Armor = "Herb" }, ctx)
		expect.equal(d.Weapon, "")
		expect.equal(d.Armor, "")
		d = SaveData.sanitize({ Inventory = {}, Weapon = "Sword" }, ctx)
		expect.equal(d.Weapon, "")
	end)

	-- 古いセーブ（Herbs・Weapon・Shield）は、持ち物と装備に直す
	-- 仲間: 古いセーブは仲間なし。主人公が使っている装備は仲間に付けない
	t.test("reads the party", function()
		expect.equal(#SaveData.sanitize({ Level = 2 }, ctx).Party, 0)
		local d = SaveData.sanitize({
			Inventory = { Sword = 1 },
			Weapon = "Sword",
			Party = { { Id = "Mage", Level = 4, Weapon = "Sword" }, { Id = "Ghost" } },
		}, ctx)
		expect.equal(#d.Party, 1)
		expect.equal(d.Party[1].Id, "Mage")
		expect.equal(d.Party[1].Level, 4)
		expect.equal(d.Party[1].Weapon, "")
	end)

	t.test("migrates old saves", function()
		local d = SaveData.sanitize({ Herbs = 3, Weapon = "Sword", Shield = "Shield" }, ctx)
		expect.deepEqual(d.Inventory, { Herb = 3, Sword = 1, Shield = 1 })
		expect.equal(d.Weapon, "Sword")
		expect.equal(d.Armor, "Shield")
	end)

	-- クエストの番号が大きすぎたら「全部終わった」扱いにし、状態は none
	t.test("treats a too-large quest index as all done", function()
		local d = SaveData.sanitize({ QuestIndex = 99, QuestState = "active", QuestCount = 5 }, ctx)
		expect.equal(d.QuestIndex, 3)
		expect.equal(d.QuestState, "none")
		expect.equal(d.QuestCount, 0)
	end)

	-- 知らないクエストの状態は none、進み具合はそのクエストの目標数まで
	t.test("sanitizes quest state and count", function()
		local d = SaveData.sanitize({ QuestIndex = 1, QuestState = "hacked", QuestCount = 10 }, ctx)
		expect.equal(d.QuestState, "none")
		expect.equal(d.QuestCount, 3)
	end)

	-- クリア済みは true のときだけ（"yes" などは false）
	t.test("cleared is true only for the boolean true", function()
		expect.equal(SaveData.sanitize({ Cleared = "yes" }, ctx).Cleared, false)
		expect.equal(SaveData.sanitize({ Cleared = true }, ctx).Cleared, true)
	end)

	-- フラグは ON（true）のものだけ残し、名前が文字列でないものや長すぎるものは捨てる
	t.test("cleans flags", function()
		local long = string.rep("x", 65)
		local d = SaveData.sanitize({ Flags = { A = true, B = false, C = "yes", [1] = true, [long] = true } }, ctx)
		expect.deepEqual(d.Flags, { A = true })
	end)

	-- 変数は数だけ残し、整数にして ±10億に収める
	t.test("cleans vars", function()
		local d = SaveData.sanitize({ Vars = { A = 3.7, B = "x", C = 1e12, D = -1e12, E = 0 / 0 } }, ctx)
		expect.deepEqual(d.Vars, { A = 3, C = 1e9, D = -1e9 })
	end)

	-- フラグや変数は 500 件まで（大量のデータで重くならないように）
	t.test("limits the number of flags", function()
		local many = {}
		for i = 1, 600 do
			many["F" .. i] = true
		end
		local count = 0
		for _ in pairs(SaveData.sanitize({ Flags = many }, ctx).Flags) do
			count += 1
		end
		expect.equal(count, 500)
	end)

	-- 表でないものが入っていたら空にする
	t.test("non-table flags become empty", function()
		local d = SaveData.sanitize({ Flags = "x", Vars = 5, SelfFlags = true }, ctx)
		expect.deepEqual(d.Flags, {})
		expect.deepEqual(d.Vars, {})
		expect.deepEqual(d.SelfFlags, {})
	end)
end
