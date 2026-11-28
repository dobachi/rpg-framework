-- Lib/SaveData（セーブデータの補正）の単体テスト
return function(t)
	local SaveData = require(game:GetService("ReplicatedStorage").RPG.Lib.SaveData)
	local expect = t.expect

	-- テスト用の小さな世界：経験値は 10×レベル、薬草は5個まで、武器1つ・盾1つ、クエスト2つ
	local ctx = {
		expToNext = function(level)
			return 10 * level
		end,
		maxHerbs = 5,
		items = { Sword = { Kind = "weapon" }, Shield = { Kind = "shield" }, Herb = { Kind = "herb" } },
		quests = { { Count = 3 }, { Count = 1 } },
	}

	-- 正しいデータは、そのまま返る
	t.test("keeps valid data as is", function()
		local data = {
			Level = 4,
			Exp = 7,
			Gold = 123,
			Herbs = 3,
			Weapon = "Sword",
			Shield = "Shield",
			QuestIndex = 2,
			QuestState = "active",
			QuestCount = 1,
			Kills = 12,
			Cleared = true,
			Flags = { BridgeFixed = true },
			Vars = { Talks = 3 },
			SelfFlags = { ["Chest1:A"] = true },
		}
		expect.deepEqual(SaveData.sanitize(data, ctx), data)
	end)

	-- データが無い（はじめて遊ぶ）ときは、はじめの状態
	t.test("returns defaults for missing data", function()
		expect.deepEqual(SaveData.sanitize(nil, ctx), {
			Level = 1,
			Exp = 0,
			Gold = 0,
			Herbs = 0,
			Weapon = "",
			Shield = "",
			QuestIndex = 1,
			QuestState = "none",
			QuestCount = 0,
			Kills = 0,
			Cleared = false,
			Flags = {},
			Vars = {},
			SelfFlags = {},
		})
	end)

	-- 範囲外の数は、範囲内に収める（レベルは1以上、経験値は次のレベル未満、薬草は上限まで、お金は0以上）
	t.test("clamps numbers into range", function()
		local d = SaveData.sanitize({ Level = -5, Exp = 99999, Herbs = 50, Gold = -10, Kills = -3 }, ctx)
		expect.equal(d.Level, 1)
		expect.equal(d.Exp, 9)
		expect.equal(d.Herbs, 5)
		expect.equal(d.Gold, 0)
		expect.equal(d.Kills, 0)
	end)

	-- 小数は切り捨てる
	t.test("floors fractional numbers", function()
		expect.equal(SaveData.sanitize({ Gold = 12.9 }, ctx).Gold, 12)
	end)

	-- 存在しないアイテムや、種類の違うアイテムは装備しない
	t.test("drops unknown or wrong-kind equipment", function()
		local d = SaveData.sanitize({ Weapon = "Bogus", Shield = "Herb" }, ctx)
		expect.equal(d.Weapon, "")
		expect.equal(d.Shield, "")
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
