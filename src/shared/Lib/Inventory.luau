--!strict
-- 持ち物（Id → 数）の操作（純粋な関数。単体テストあり）
local Inventory = {}

export type Inv = { [string]: number }

function Inventory.count(inv: Inv, id: string): number
	return inv[id] or 0
end

-- 上限 max まで増やす。実際に増えた数を返す
function Inventory.add(inv: Inv, id: string, n: number, max: number): number
	local cur = inv[id] or 0
	local added = math.max(0, math.min(n, max - cur))
	if added > 0 then
		inv[id] = cur + added
	end
	return added
end

-- n 個減らす。足りなければ減らさず false
function Inventory.remove(inv: Inv, id: string, n: number): boolean
	local cur = inv[id] or 0
	if cur < n then
		return false
	end
	if cur - n > 0 then
		inv[id] = cur - n
	else
		(inv :: any)[id] = nil
	end
	return true
end

-- 補正: 知らない Id・数でないもの・0 以下を捨て、上限に収める
function Inventory.sanitize(raw: any, maxOf: (id: string) -> number): Inv
	local out = {}
	if typeof(raw) ~= "table" then
		return out
	end
	for id, n in pairs(raw) do
		if typeof(id) == "string" and typeof(n) == "number" and n == n then
			local max = maxOf(id)
			local v = math.clamp(math.floor(n), 0, max)
			if v > 0 then
				out[id] = v
			end
		end
	end
	return out
end

return Inventory
