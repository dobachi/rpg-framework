-- Lib/Conditions（出現条件・条件分岐の判定）の単体テスト
return function(t)
	local Conditions = require(game:GetService("ReplicatedStorage").RPG.Lib.Conditions)
	local expect = t.expect

	-- テスト用の状態：フラグ Bridge ON、変数 Talks=3、セルフフラグ A ON、薬草2個、お金50、Lv5、
	-- クエスト Q1 は完了、Q2 は進行中、直前の選択は 1
	local function state()
		return {
			flag = function(n)
				return n == "Bridge"
			end,
			var = function(n)
				return n == "Talks" and 3 or 0
			end,
			selfFlag = function(l)
				return l == "A"
			end,
			itemCount = function(id)
				return id == "Herb" and 2 or 0
			end,
			gold = function()
				return 50
			end,
			level = function()
				return 5
			end,
			questState = function(id)
				return ({ Q1 = "done", Q2 = "active" })[id] or "none"
			end,
			result = function()
				return 1
			end,
			full = function()
				return true
			end,
			inParty = function(id)
				return id == "Mage"
			end,
		}
	end
	local function ok(conds)
		return Conditions.evaluate(conds, state())
	end

	-- 条件が無ければ満たす
	t.test("no conditions are always met", function()
		expect.truthy(ok(nil))
		expect.truthy(ok({}))
	end)

	-- フラグ ON / OFF
	t.test("flag and not-flag", function()
		expect.truthy(ok({ { Flag = "Bridge" } }))
		expect.falsy(ok({ { Flag = "Other" } }))
		expect.truthy(ok({ { NotFlag = "Other" } }))
		expect.falsy(ok({ { NotFlag = "Bridge" } }))
	end)

	-- 変数は Min 以上・Max 以下（両端を含む）
	t.test("var range includes both ends", function()
		expect.truthy(ok({ { Var = "Talks", Min = 3 } }))
		expect.falsy(ok({ { Var = "Talks", Min = 4 } }))
		expect.truthy(ok({ { Var = "Talks", Max = 3 } }))
		expect.falsy(ok({ { Var = "Talks", Max = 2 } }))
		expect.truthy(ok({ { Var = "Talks", Min = 1, Max = 5 } }))
	end)

	-- セルフフラグ
	t.test("self flag", function()
		expect.truthy(ok({ { SelfFlag = "A" } }))
		expect.falsy(ok({ { SelfFlag = "B" } }))
		expect.truthy(ok({ { NotSelfFlag = "B" } }))
	end)

	-- アイテムは Min 個以上（省くと1個）
	t.test("item count", function()
		expect.truthy(ok({ { Item = "Herb" } }))
		expect.truthy(ok({ { Item = "Herb", Min = 2 } }))
		expect.falsy(ok({ { Item = "Herb", Min = 3 } }))
		expect.falsy(ok({ { Item = "Sword" } }))
	end)

	-- お金とレベルは「以上」
	t.test("gold and level are at-least", function()
		expect.truthy(ok({ { Gold = 50 } }))
		expect.falsy(ok({ { Gold = 51 } }))
		expect.truthy(ok({ { Level = 5 } }))
		expect.falsy(ok({ { Level = 6 } }))
	end)

	-- クエストの状態
	t.test("quest state", function()
		expect.truthy(ok({ { Quest = "Q1", State = "done" } }))
		expect.truthy(ok({ { Quest = "Q2", State = "active" } }))
		expect.falsy(ok({ { Quest = "Q2", State = "ready" } }))
		expect.truthy(ok({ { Quest = "Q3", State = "none" } }))
	end)

	-- 直前の選択肢の結果
	t.test("choice result", function()
		expect.truthy(ok({ { Result = 1 } }))
		expect.falsy(ok({ { Result = 2 } }))
	end)

	-- HP・MP が満タンか
	t.test("full and not-full", function()
		expect.truthy(ok({ { Full = true } }))
		expect.falsy(ok({ { NotFull = true } }))
	end)

	-- 仲間にいる・いない
	t.test("in party and not in party", function()
		expect.truthy(ok({ { InParty = "Mage" } }))
		expect.falsy(ok({ { InParty = "Priest" } }))
		expect.truthy(ok({ { NotInParty = "Priest" } }))
		expect.falsy(ok({ { NotInParty = "Mage" } }))
	end)

	-- すべて満たすときだけ true（AND）
	t.test("all conditions must hold", function()
		expect.truthy(ok({ { Flag = "Bridge" }, { Gold = 10 } }))
		expect.falsy(ok({ { Flag = "Bridge" }, { Gold = 100 } }))
	end)

	-- 知らない条件や、範囲の無い変数の条件は満たさない（書き間違いで勝手に進まないように）
	t.test("unknown or incomplete conditions are not met", function()
		expect.falsy(ok({ { Flagg = "Bridge" } }))
		expect.falsy(ok({ { Var = "Talks" } }))
	end)
end
