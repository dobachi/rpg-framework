-- Lib/EventPages（有効なページの選び方）の単体テスト
return function(t)
	local EventPages = require(game:GetService("ReplicatedStorage").RPG.Lib.EventPages)
	local expect = t.expect

	-- 条件の判定の代わり：条件が { ok = true } なら満たす、nil も満たす
	local function isMet(conds)
		return conds == nil or conds.ok == true
	end

	-- 条件を満たすページのうち、いちばん番号の大きいページが選ばれる
	t.test("picks the highest page whose conditions are met", function()
		local pages = { { Conditions = nil }, { Conditions = { ok = true } }, { Conditions = { ok = false } } }
		local page, index = EventPages.active(pages, isMet)
		expect.equal(index, 2)
		expect.equal(page, pages[2])
	end)

	-- どのページも満たさなければ、なし
	t.test("returns nothing when no page is met", function()
		local page, index = EventPages.active({ { Conditions = { ok = false } } }, isMet)
		expect.equal(page, nil)
		expect.equal(index, nil)
	end)

	-- ページが無ければ、なし
	t.test("returns nothing for no pages", function()
		local page = EventPages.active({}, isMet)
		expect.equal(page, nil)
	end)
end
