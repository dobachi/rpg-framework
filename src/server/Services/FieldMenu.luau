-- フィールドのメニューの部品（サーバー側）：道具や呪文を使う・装備を替える。
-- クライアントからの頼み（RemoteFunction MenuAction）は、状況・形・回数を確かめてから行う
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local S = require(script.Parent)
local Remotes = ReplicatedStorage:WaitForChild("RPG"):WaitForChild("Remotes")
local MenuAction = Remotes:WaitForChild("MenuAction")

local FieldMenu = {}

local MIN_INTERVAL = 0.25 -- 続けて頼めるまでの秒数（連打で重くならないように）
local last = {}

-- メニューを使える状況か（戦闘中・会話中・エンディング中・全滅の復活待ちは使えない）
function FieldMenu.canUse(player)
	return player:GetAttribute("DataLoaded") == true
		and not S.Battle.isInBattle(player)
		and not player:GetAttribute("InEvent")
		and not player:GetAttribute("InEnding")
		and not player:GetAttribute("Downed")
end

-- 頼み: { action = "use", cmd = "item:Id" / "skill:Id", user = 使う人, target = 相手 }
--       { action = "equip", slot = "Weapon" / "Armor", id = "Id" か "", who = 装備する人 }
-- user・target・who は主人公か仲間の Id（省くと主人公）
-- 返り値: { ok = true/false, text = 結果の文 }
function FieldMenu.handle(player, req)
	if typeof(req) ~= "table" then
		return { ok = false, text = "" }
	end
	if (last[player] or 0) + MIN_INTERVAL > os.clock() then
		return { ok = false, text = "" }
	end
	last[player] = os.clock()
	if not FieldMenu.canUse(player) then
		return { ok = false, text = "今はメニューを使えない。" }
	end
	if req.action == "use" then
		local kind, id = S.Abilities.parse(req.cmd)
		if not kind then
			return { ok = false, text = "" }
		end
		for _, k in ipairs({ "user", "target" }) do
			if req[k] ~= nil and (typeof(req[k]) ~= "string" or #req[k] > 64) then
				return { ok = false, text = "" }
			end
		end
		local out = S.Abilities.use(player, kind :: string, id :: string, "field", nil, {
			user = req.user,
			target = req.target,
		})
		return { ok = out.ok, text = out.ok and out.text or out.message }
	elseif req.action == "tactic" then
		-- さくせん: { action = "tactic", who = 仲間の Id, tactic = "heal" など }
		if typeof(req.who) ~= "string" or #req.who > 64 or typeof(req.tactic) ~= "string" or #req.tactic > 16 then
			return { ok = false, text = "" }
		end
		if not S.Party.setTactic(player, req.who, req.tactic) then
			return { ok = false, text = "" }
		end
		local Tactics = require(game:GetService("ReplicatedStorage").RPG.Lib.Tactics)
		return { ok = true, text = ("さくせんを「%s」にした。"):format(Tactics.NAMES[req.tactic]) }
	elseif req.action == "equip" then
		if (req.slot ~= "Weapon" and req.slot ~= "Armor") or typeof(req.id) ~= "string" or #req.id > 64 then
			return { ok = false, text = "" }
		end
		if req.who ~= nil and (typeof(req.who) ~= "string" or #req.who > 64) then
			return { ok = false, text = "" }
		end
		local done
		if req.who == nil or req.who == S.PlayerData.db.leader then
			done = S.PlayerData.equip(player, req.slot, req.id)
		else
			done = S.Party.equip(player, req.who, req.slot, req.id)
		end
		if not done then
			return { ok = false, text = "それは装備できない。" }
		end
		if req.id == "" then
			return { ok = true, text = "装備を外した。" }
		end
		local _, def = S.PlayerData.db.find(req.id)
		return { ok = true, text = ("%sを装備した。"):format(def.Name) }
	end
	return { ok = false, text = "" }
end

function FieldMenu.init()
	MenuAction.OnServerInvoke = function(player, req)
		local ok, result = pcall(FieldMenu.handle, player, req)
		return ok and result or { ok = false, text = "" }
	end
	Players.PlayerRemoving:Connect(function(player)
		last[player] = nil
	end)
end

return FieldMenu
