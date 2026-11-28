-- 技と道具を使う部品（戦闘でもフィールドでも）。
-- 覚えているか・持っているか・その場面で使えるか・MP を確かめ、MP や持ち物を減らし、効果を当てて文章を作る
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local S = require(script.Parent)
local RPG = ReplicatedStorage:WaitForChild("RPG")
local Lib = RPG:WaitForChild("Lib")
local DB = require(Lib:WaitForChild("GameDB"))
local Database = require(Lib:WaitForChild("Database"))
local Effects = require(Lib:WaitForChild("Effects"))

local Abilities = {}
local rng = Random.new()

export type Enemy = { name: string, hp: number, maxHP: number, def: number }
export type Outcome = {
	ok: boolean,
	message: string?, -- 使えなかった理由（ターンは使わない）
	text: string?, -- 使ったときの文章
	fx: any?, -- 戦闘の演出
	enemyHP: number?, -- 使った後の敵の HP（敵に当てたとき）
}

-- "skill:Fire" / "item:Herb" を種類と Id に分ける。形がおかしければ nil
function Abilities.parse(cmd: any): (string?, string?)
	if typeof(cmd) ~= "string" or #cmd > 80 then
		return nil, nil
	end
	local kind, id = cmd:match("^(%a+):([%w_]+)$")
	if kind == "skill" or kind == "item" then
		return kind, id
	end
	return nil, nil
end

-- 使えるか（使えなければ理由を返す）。place は "battle" か "field"
function Abilities.check(player, kind: string, id: string, place: string): (boolean, string?, any)
	if kind == "skill" then
		local def = DB.skills[id]
		if not def or not table.find(S.PlayerData.skills(player), id) then
			return false, "その呪文は使えない。"
		end
		if not Database.usableIn(def, place) then
			return false, ("%sは今は使えない。"):format(def.Name)
		end
		if def.Target == "enemy" and place ~= "battle" then
			return false, ("%sは今は使えない。"):format(def.Name)
		end
		if player:GetAttribute("MP") < (def.MpCost or 0) then
			return false, "MPが足りない！"
		end
		return true, nil, def
	elseif kind == "item" then
		local itemKind, def = DB.find(id)
		if itemKind ~= "item" then
			return false, "それは使えない。"
		end
		if S.PlayerData.itemCount(player, id) <= 0 then
			return false, ("%sを持っていない！"):format(def.Name)
		end
		if not Database.usableIn(def, place) then
			return false, ("%sは今は使えない。"):format(def.Name)
		end
		return true, nil, def
	end
	return false, "それは使えない。"
end

-- 回復だけの効果で、HP・MP がもう満タンか（フィールドでは使っても無駄なので止める）
local function nothingToRecover(player, def): boolean
	local any = false
	for _, e in ipairs(def.Effects or {}) do
		if e.RecoverHP ~= nil then
			any = true
			if player:GetAttribute("HP") < player:GetAttribute("MaxHP") then
				return false
			end
		elseif e.RecoverMP ~= nil then
			any = true
			if player:GetAttribute("MP") < player:GetAttribute("MaxMP") then
				return false
			end
		else
			return false
		end
	end
	return any
end

-- 使う。enemy は戦闘の相手（フィールドでは nil）
function Abilities.use(player, kind: string, id: string, place: string, enemy: Enemy?): Outcome
	local ok, why, def = Abilities.check(player, kind, id, place)
	if not ok then
		return { ok = false, message = why }
	end
	if place == "field" and nothingToRecover(player, def) then
		return { ok = false, message = "今は使う必要がない。" }
	end
	local name = player.DisplayName
	local head
	if kind == "skill" then
		player:SetAttribute("MP", player:GetAttribute("MP") - (def.MpCost or 0))
		head = ("%sは%sを唱えた！"):format(name, def.Name)
	else
		S.PlayerData.removeItem(player, id, 1)
		head = ("%sは%sを使った！"):format(name, def.Name)
	end
	local toEnemy = def.Target == "enemy" and enemy ~= nil
	local target
	if toEnemy then
		local e = enemy :: Enemy
		target = { hp = e.hp, maxHP = e.maxHP, mp = 0, maxMP = 0, def = e.def }
	else
		target = {
			hp = player:GetAttribute("HP"),
			maxHP = player:GetAttribute("MaxHP"),
			mp = player:GetAttribute("MP"),
			maxMP = player:GetAttribute("MaxMP"),
			def = S.PlayerData.totalDef(player),
		}
	end
	local user = { level = player:GetAttribute("Level"), atk = S.PlayerData.totalAtk(player) }
	local parts, fx = {}, nil
	local enemyHP = toEnemy and (enemy :: Enemy).hp or nil
	for _, r in ipairs(Effects.apply(def.Effects or {}, user, target, rng)) do
		if r.kind == "damage" then
			if toEnemy then
				enemyHP -= r.amount
				table.insert(parts, ("%sに %d のダメージ！"):format((enemy :: Enemy).name, r.amount))
				fx = fx
					or { kind = def.Fx == "fire" and "fire" or "hitEnemy", amount = r.amount, hp = math.max(enemyHP, 0) }
			else
				player:SetAttribute("HP", math.max(0, player:GetAttribute("HP") - r.amount))
				table.insert(parts, ("%sは %d のダメージを受けた！"):format(name, r.amount))
			end
		elseif r.kind == "recoverHP" then
			player:SetAttribute("HP", player:GetAttribute("HP") + r.amount)
			table.insert(parts, ("HPが %d 回復した！"):format(r.amount))
			fx = fx or { kind = "heal", amount = r.amount }
		elseif r.kind == "recoverMP" then
			player:SetAttribute("MP", player:GetAttribute("MP") + r.amount)
			table.insert(parts, ("MPが %d 回復した！"):format(r.amount))
			fx = fx or { kind = "heal", amount = r.amount }
		elseif r.kind == "addState" or r.kind == "removeState" then
			if S.States then
				local line = S.States.applyResult(player, r, place)
				if line then
					table.insert(parts, line)
				end
			end
		end
	end
	local text = head .. (#parts > 0 and (" " .. table.concat(parts, " ")) or "")
	return { ok = true, text = text, fx = fx, enemyHP = enemyHP }
end

return Abilities
