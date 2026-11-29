--!strict
-- さくせん（仲間が自動で戦うときの行動の決め方。純粋な関数。単体テストあり）。決まりは docs/PLAN.md の P4
--   manual   自分で選ぶ（ここでは決めない）
--   attack   ガンガンいこう: 攻撃の呪文（いちばん強いもの）を MP が足りれば使う。なければ攻撃
--   balanced バランスよく: 味方に HP が 4 割以下の人がいれば回復の呪文（いちばん減っている人へ）。なければ攻撃
--   heal     いのちだいじに: 6 割以下で回復。なければ攻撃
-- 道具は使わない
local Tactics = {}

Tactics.LIST = { "manual", "attack", "balanced", "heal" }
Tactics.NAMES = {
	manual = "自分で選ぶ",
	attack = "ガンガンいこう",
	balanced = "バランスよく",
	heal = "いのちだいじに",
}
local HEAL_AT = { balanced = 0.4, heal = 0.6 }

export type Me = { id: string, mp: number, skills: { string } }
export type Ally = { id: string, hp: number, maxHP: number }

function Tactics.valid(t: any): boolean
	return typeof(t) == "string" and Tactics.NAMES[t] ~= nil
end

-- 呪文が回復か（HP を回復する効果があり、敵に向けない）・攻撃か（ダメージがあり、敵に向ける）
local function isHeal(def: any): boolean
	if def.Target == "enemy" then
		return false
	end
	for _, e in ipairs(def.Effects or {}) do
		if e.RecoverHP ~= nil then
			return true
		end
	end
	return false
end
local function isAttack(def: any): boolean
	if def.Target ~= "enemy" then
		return false
	end
	for _, e in ipairs(def.Effects or {}) do
		if e.Damage ~= nil then
			return true
		end
	end
	return false
end
-- だいたいの強さ（呪文を比べるため）
local function power(def: any): number
	local p = 0
	for _, e in ipairs(def.Effects or {}) do
		p += (e.Base or 0) + (e.PerLevel or 0) * 5 + (e.RecoverHP or 0) + (e.Rate or 0) * 10
	end
	return p
end

-- 使える呪文（戦闘で使え、MP が足りる）のうち、条件に合う、いちばん強いもの
local function bestSkill(me: Me, skills: { [string]: any }, usable: (any) -> boolean, want: (any) -> boolean): string?
	local best, bestPower = nil, -1
	for _, id in ipairs(me.skills) do
		local def = skills[id]
		if def and usable(def) and want(def) and me.mp >= (def.MpCost or 0) then
			local p = power(def)
			if p > bestPower then
				best, bestPower = id, p
			end
		end
	end
	return best
end

-- 行動を決める。コマンド（"attack" / "skill:Id" / "skill:Id>相手の Id"）を返す。manual なら nil
--   allies は生きている味方（自分を含む）。戦闘不能の人は入れない
--   usable(def) はその呪文が戦闘で使えるか
function Tactics.choose(
	tactic: string,
	me: Me,
	allies: { Ally },
	skills: { [string]: any },
	usable: (any) -> boolean
): string?
	if tactic == "manual" or not Tactics.valid(tactic) then
		return nil
	end
	local at = HEAL_AT[tactic]
	if at then
		-- いちばん減っている味方（割合）
		local target, ratio = nil, math.huge
		for _, a in ipairs(allies) do
			local r = a.hp / math.max(1, a.maxHP)
			if a.hp > 0 and r <= at and r < ratio then
				target, ratio = a, r
			end
		end
		if target then
			local heal = bestSkill(me, skills, usable, isHeal)
			if heal then
				return ("skill:%s>%s"):format(heal, target.id)
			end
		end
		return "attack"
	end
	-- attack: 攻撃の呪文があれば
	local spell = bestSkill(me, skills, usable, isAttack)
	if spell then
		return "skill:" .. spell
	end
	return "attack"
end

return Tactics
