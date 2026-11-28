--!strict
-- イベントのページの選び方（純粋な関数。単体テストあり）
-- RPG ツクールと同じく、出現条件をすべて満たすページのうち、いちばん番号の大きいページが有効になる
local EventPages = {}

export type Page = { Conditions: { any }?, [string]: any }

-- 有効なページとその番号を返す。どれも満たさなければ nil
function EventPages.active(pages: { Page }, isMet: (conds: { any }?) -> boolean): (Page?, number?)
	for i = #pages, 1, -1 do
		local page = pages[i]
		if isMet(page.Conditions) then
			return page, i
		end
	end
	return nil, nil
end

return EventPages
