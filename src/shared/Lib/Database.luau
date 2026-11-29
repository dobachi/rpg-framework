--!strict
-- データベース（道具・武器・防具・技・状態）をまとめて引けるようにする（純粋な関数。単体テストあり）
-- 道具・武器・防具の Id は、表をまたいで重ならないようにする（持ち物で同じ表に入るため）
local Database = {}

export type Tables = {
	Items: { [string]: any }?,
	Weapons: { [string]: any }?,
	Armors: { [string]: any }?,
	Skills: { [string]: any }?,
	States: { [string]: any }?,
}

export type DB = {
	items: { [string]: any },
	weapons: { [string]: any },
	armors: { [string]: any },
	skills: { [string]: any },
	states: { [string]: any },
	find: (id: string) -> (string?, any), -- 持ち物の Id から種類（"item" / "weapon" / "armor"）と定義
	maxOf: (id: string) -> number, -- 持てる数（武器・防具は 1）
	duplicates: { string }, -- 重なっていた Id（作るときの警告用）
}

local DEFAULT_MAX = 99

function Database.build(t: Tables): DB
	local items, weapons, armors = t.Items or {}, t.Weapons or {}, t.Armors or {}
	local duplicates = {}
	local seen = {}
	for _, tbl in ipairs({ items, weapons, armors }) do
		for id in pairs(tbl) do
			if seen[id] then
				table.insert(duplicates, id)
			end
			seen[id] = true
		end
	end
	local db = {
		items = items,
		weapons = weapons,
		armors = armors,
		skills = t.Skills or {},
		states = t.States or {},
		duplicates = duplicates,
	} :: any
	function db.find(id: string): (string?, any)
		if typeof(id) ~= "string" then
			return nil, nil
		end
		if items[id] then
			return "item", items[id]
		elseif weapons[id] then
			return "weapon", weapons[id]
		elseif armors[id] then
			return "armor", armors[id]
		end
		return nil, nil
	end
	function db.maxOf(id: string): number
		local kind, def = db.find(id)
		if kind == "item" then
			return def.Max or DEFAULT_MAX
		elseif kind then
			return 1
		end
		return 0
	end
	return db
end

-- 使える場面か（Occasion: "battle" / "field" / "always" / "never"。省くと "always"）
function Database.usableIn(def: any, place: string): boolean
	local o = def and def.Occasion or "always"
	return o == "always" or o == place
end

-- 一覧に出すもの: その場面で使えないもの（例: 戦闘でフィールド専用）は外し、押せるもの（ok）を上に並べる。
-- 押せるもの・押せないものの中では、元の順番のまま。entries は { def, ok, ... } の配列
function Database.menuEntries(entries: { any }, place: string): { any }
	local out = {}
	for i, e in ipairs(entries) do
		if Database.usableIn(e.def, place) then
			table.insert(out, { e = e, i = i })
		end
	end
	table.sort(out, function(a, b)
		if (a.e.ok == true) ~= (b.e.ok == true) then
			return a.e.ok == true
		end
		return a.i < b.i
	end)
	local list = {}
	for _, x in ipairs(out) do
		table.insert(list, x.e)
	end
	return list
end

return Database
