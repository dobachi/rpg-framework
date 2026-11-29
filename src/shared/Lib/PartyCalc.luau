--!strict
-- パーティ（仲間）の計算（純粋な関数。単体テストあり）。決まりは docs/PARTY.md
--   仲間の記録: { Id, Level, Exp, Weapon, Armor }（主人公は含まない。主人公の値はプレイヤーの属性）
local Stats = require(script.Parent.Stats)
local Tactics = require(script.Parent.Tactics)

local PartyCalc = {}

export type Member = { Id: string, Level: number, Exp: number, Weapon: string, Armor: string, Tactic: string }

export type Context = {
	actors: { [string]: any }, -- 仲間になれる人（ゲームの Data/Actors）
	leader: string, -- 主人公の Id（仲間には入れない）
	max: number, -- 仲間の数の上限（主人公を除く）
	find: (id: string) -> (string?, any), -- 持ち物の Id → 種類（"weapon" / "armor" など）
	inventory: { [string]: number }, -- 持ち物（パーティで一つ）
	used: { [string]: number }?, -- ほかの人（主人公）が装備している数
}

local function num(v: any, lo: number, hi: number): number?
	if typeof(v) ~= "number" or v ~= v then
		return nil
	end
	return math.clamp(math.floor(v), lo, hi)
end

-- セーブから読んだ仲間の記録を補正する: 知らない Id・主人公・重なり・上限を超えた分は外す。
-- 装備は、その種類のもので、持ち物の数がほかの人の装備で足りなくならないときだけ
function PartyCalc.sanitize(raw: any, ctx: Context): { Member }
	local out: { Member } = {}
	if typeof(raw) ~= "table" then
		return out
	end
	local used = table.clone(ctx.used or {})
	local seen = {}
	for _, m in ipairs(raw) do
		if #out >= ctx.max then
			break
		end
		local id = typeof(m) == "table" and m.Id
		local def = typeof(id) == "string" and ctx.actors[id]
		if def and id ~= ctx.leader and not seen[id] then
			seen[id] = true
			local level = num(m.Level, 1, 999) or (def.JoinLevel or 1)
			local function equip(eq: any, kind: string): string
				if typeof(eq) ~= "string" or ctx.find(eq) ~= kind then
					return ""
				end
				if (ctx.inventory[eq] or 0) <= (used[eq] or 0) then
					return ""
				end
				used[eq] = (used[eq] or 0) + 1
				return eq
			end
			table.insert(out, {
				Id = id,
				Level = level,
				Exp = num(m.Exp, 0, Stats.expToNext(def, level) - 1) or 0,
				Weapon = equip(m.Weapon, "weapon"),
				Armor = equip(m.Armor, "armor"),
				Tactic = Tactics.valid(m.Tactic) and m.Tactic or "manual",
			})
		end
	end
	return out
end

-- 加えられるか: 知らない Id・主人公・もういる・満員なら理由を返す（加えられるなら nil）
function PartyCalc.canAdd(members: { Member }, id: string, ctx: Context): string?
	if not ctx.actors[id] or id == ctx.leader then
		return "unknown"
	end
	for _, m in ipairs(members) do
		if m.Id == id then
			return "already"
		end
	end
	if #members >= ctx.max then
		return "full"
	end
	return nil
end

-- 加わったときの記録（加わるときのレベル。装備は呼ぶ側が持ち物に入れてから付ける）
function PartyCalc.newMember(def: any, id: string): Member
	return { Id = id, Level = def.JoinLevel or 1, Exp = 0, Weapon = "", Armor = "", Tactic = "manual" }
end

-- 何人がその装備を付けているか
function PartyCalc.equippedCount(members: { Member }, itemId: string): number
	local n = 0
	for _, m in ipairs(members) do
		if m.Weapon == itemId then
			n += 1
		end
		if m.Armor == itemId then
			n += 1
		end
	end
	return n
end

return PartyCalc
