-- Lib/Stats（経験値・能力値・覚えている技）の単体テスト。主人公のデータはテスト用のものを使う
return function(t)
	local Stats = require(game:GetService("ReplicatedStorage").RPG.Lib.Stats)
	local expect = t.expect

	local actor = {
		Base = { MaxHP = 30, MaxMP = 10, Atk = 9, Def = 3 },
		Growth = { MaxHP = 6, MaxMP = 2, Atk = 2, Def = 1 },
		ExpCurve = { Base = 10, Power = 1.5 },
		Skills = { { Level = 1, Skill = "A" }, { Level = 3, Skill = "B" }, { Level = 5, Skill = "C" } },
	}

	-- 次のレベルまで = floor(Base × レベル ^ Power)
	t.test("exp to next follows the curve", function()
		expect.equal(Stats.expToNext(actor, 1), 10)
		expect.equal(Stats.expToNext(actor, 4), 80)
	end)

	-- レベルが上がるほど、次のレベルまでの経験値は増え、整数で返る
	t.test("exp to next grows and is whole", function()
		for level = 1, 30 do
			local v = Stats.expToNext(actor, level)
			expect.truthy(Stats.expToNext(actor, level + 1) > v)
			expect.equal(v, math.floor(v))
		end
	end)

	-- レベル1の能力値は初期値そのもの
	t.test("level 1 stats equal the base stats", function()
		expect.deepEqual(Stats.forLevel(actor, 1), actor.Base)
	end)

	-- レベルが1上がるごとに、決められた分だけ増える（レベル4なら3回分）
	t.test("stats grow by the growth table per level", function()
		expect.deepEqual(Stats.forLevel(actor, 4), { MaxHP = 48, MaxMP = 16, Atk = 15, Def = 6 })
	end)

	-- 覚えている技は、そのレベル以下で覚えるものだけ（覚える順）
	t.test("skills learned by level", function()
		expect.deepEqual(Stats.skillsAt(actor, 1), { "A" })
		expect.deepEqual(Stats.skillsAt(actor, 4), { "A", "B" })
		expect.deepEqual(Stats.skillsAt(actor, 9), { "A", "B", "C" })
	end)
end
