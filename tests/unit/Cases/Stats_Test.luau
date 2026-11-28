-- Lib/Stats（経験値と能力値）の単体テスト
return function(t)
	local RPG = game:GetService("ReplicatedStorage").RPG
	local Stats = require(RPG.Lib.Stats)
	local Config = require(RPG.Config)
	local expect = t.expect

	-- レベル1から2に上がるには 10 必要（ゲームの最初のバランス）
	t.test("requires 10 exp at level 1", function()
		expect.equal(Stats.expToNext(1), 10)
	end)

	-- レベルが上がるほど、次のレベルまでの経験値は増える
	t.test("exp to next grows with level", function()
		for level = 1, 30 do
			expect.truthy(Stats.expToNext(level + 1) > Stats.expToNext(level))
		end
	end)

	-- 経験値は整数で返る（画面に小数が出ないように）
	t.test("exp to next is a whole number", function()
		for level = 1, 30 do
			local v = Stats.expToNext(level)
			expect.equal(v, math.floor(v))
		end
	end)

	-- レベル1の能力値は初期値そのもの
	t.test("level 1 stats equal the base stats", function()
		expect.deepEqual(Stats.forLevel(1), Config.Base)
	end)

	-- レベルが1上がるごとに、決められた分だけ増える（レベル4なら3回分）
	t.test("stats grow by the growth table per level", function()
		local s = Stats.forLevel(4)
		for stat, base in pairs(Config.Base) do
			expect.equal(s[stat], base + Config.Growth[stat] * 3)
		end
	end)
end
