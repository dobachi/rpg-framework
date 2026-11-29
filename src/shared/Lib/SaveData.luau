--!strict
-- セーブデータの補正（純粋な関数。単体テストあり）
-- 読み込んだデータの型や範囲がおかしくても、遊べる値に直して返す
local Inventory = require(script.Parent.Inventory)
local PartyCalc = require(script.Parent.PartyCalc)

local SaveData = {}

export type Clean = {
	Level: number,
	Exp: number,
	Gold: number,
	Inventory: { [string]: number }, -- 持ち物（道具・武器・防具の Id → 数）
	Weapon: string, -- 装備している武器の Id（持ち物の中のもの。無ければ ""）
	Armor: string, -- 装備している防具の Id
	Respawn: string, -- 全滅したときに戻る場所（"Id.地点"。"" ならスポーン地点）
	QuestIndex: number,
	QuestState: string,
	QuestCount: number,
	Kills: number,
	Cleared: boolean,
	Flags: { [string]: boolean }, -- シナリオのフラグ（ON のものだけ）
	Vars: { [string]: number }, -- シナリオの変数
	SelfFlags: { [string]: boolean }, -- イベントごとのセルフフラグ（キーは "イベントId:A"）
	Party: { PartyCalc.Member }, -- 仲間（主人公を除く。古いセーブは空）
	Dead: { string }, -- 戦闘不能の人の Id（主人公か仲間）
}

export type Context = {
	expToNext: (level: number) -> number,
	find: (id: string) -> (string?, any), -- 持ち物の Id → 種類（"item" / "weapon" / "armor"）
	maxOf: (id: string) -> number, -- 持てる数
	quests: { { Count: number } }, -- 上から順のクエスト
	legacyHerbs: string?, -- 古いセーブの Herbs（数）を、この道具の数として読む
	actors: { [string]: any }?, -- 主人公と仲間（無ければ仲間は読まない）
	leader: string?, -- 主人公の Id
	partyMax: number?, -- 仲間の数の上限（主人公を除く）
}

local QUEST_STATES = { none = true, active = true, ready = true }
local MAX_KEY_LENGTH = 64 -- フラグ・変数の名前の長さの上限
local MAX_ENTRIES = 500 -- フラグ・変数の数の上限

-- 名前（キー）が使えるものか
local function okKey(k: any): boolean
	return typeof(k) == "string" and #k > 0 and #k <= MAX_KEY_LENGTH
end

-- ON/OFF の表を補正する（ON = true のものだけ残す）
local function cleanFlags(t: any): { [string]: boolean }
	local out = {}
	if typeof(t) ~= "table" then
		return out
	end
	local n = 0
	for k, v in pairs(t) do
		if okKey(k) and v == true and n < MAX_ENTRIES then
			out[k] = true
			n += 1
		end
	end
	return out
end

-- 数の表を補正する（整数にし、±10億の範囲に収める）
local function cleanVars(t: any): { [string]: number }
	local out = {}
	if typeof(t) ~= "table" then
		return out
	end
	local n = 0
	for k, v in pairs(t) do
		if okKey(k) and typeof(v) == "number" and v == v and n < MAX_ENTRIES then
			out[k] = math.clamp(math.floor(v), -1e9, 1e9)
			n += 1
		end
	end
	return out
end

local function num(v: any, lo: number, hi: number): number?
	if typeof(v) ~= "number" or v ~= v then
		return nil
	end
	return math.clamp(math.floor(v), lo, hi)
end

function SaveData.sanitize(data: any, ctx: Context): Clean
	if typeof(data) ~= "table" then
		data = {}
	end
	local level = num(data.Level, 1, 999) or 1
	-- 持ち物。古いセーブ（Herbs・Weapon・Shield だけ）は新しい形に直す
	local inv = Inventory.sanitize(data.Inventory, ctx.maxOf)
	if data.Inventory == nil and ctx.legacyHerbs and typeof(data.Herbs) == "number" then
		local n = math.clamp(math.floor(data.Herbs), 0, ctx.maxOf(ctx.legacyHerbs))
		if n > 0 then
			inv[ctx.legacyHerbs] = n
		end
	end
	-- 装備は、その種類のもので持ち物にあるときだけ。古いセーブでは持ち物に入れる
	local function equip(id: any, kind: string): string
		if typeof(id) ~= "string" or ctx.find(id) ~= kind then
			return ""
		end
		if (inv[id] or 0) == 0 then
			if data.Inventory ~= nil then
				return ""
			end
			inv[id] = 1
		end
		return id
	end
	local weapon = equip(data.Weapon, "weapon")
	local armor = equip(data.Armor ~= nil and data.Armor or data.Shield, "armor")
	-- 仲間。装備は、主人公が付けている分を除いて持ち物に残っているときだけ
	local party = {}
	if ctx.actors then
		local used = {}
		for _, id in ipairs({ weapon, armor }) do
			if id ~= "" then
				used[id] = (used[id] or 0) + 1
			end
		end
		party = PartyCalc.sanitize(data.Party, {
			actors = ctx.actors,
			leader = ctx.leader or "",
			max = ctx.partyMax or 3,
			find = ctx.find,
			inventory = inv,
			used = used,
		})
	end
	local questIndex = num(data.QuestIndex, 1, #ctx.quests + 1) or 1
	local quest = ctx.quests[questIndex]
	local state = QUEST_STATES[data.QuestState] and data.QuestState or "none"
	if not quest then
		state = "none"
	end
	return {
		Level = level,
		Exp = num(data.Exp, 0, ctx.expToNext(level) - 1) or 0,
		Gold = num(data.Gold, 0, 1e9) or 0,
		Inventory = inv,
		Weapon = weapon,
		Armor = armor,
		Respawn = (typeof(data.Respawn) == "string" and #data.Respawn <= 64) and data.Respawn or "",
		QuestIndex = questIndex,
		QuestState = state,
		QuestCount = quest and (num(data.QuestCount, 0, quest.Count) or 0) or 0,
		Kills = num(data.Kills, 0, 1e9) or 0,
		Cleared = data.Cleared == true,
		Flags = cleanFlags(data.Flags),
		Vars = cleanVars(data.Vars),
		SelfFlags = cleanFlags(data.SelfFlags),
		Party = party,
		Dead = (function()
			-- 主人公か、いまの仲間だけ。重なりは外す
			local ok, seen, out = { [ctx.leader or ""] = true }, {}, {}
			for _, m in ipairs(party) do
				ok[m.Id] = true
			end
			if typeof(data.Dead) == "table" then
				for _, id in ipairs(data.Dead) do
					if typeof(id) == "string" and ok[id] and not seen[id] then
						seen[id] = true
						table.insert(out, id)
					end
				end
			end
			return out
		end)(),
	}
end

return SaveData
