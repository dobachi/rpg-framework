-- シナリオの状態の部品：フラグ（ON/OFF）・変数（数）・セルフフラグ（イベントごとの ON/OFF）。
-- サーバーだけが持ち、セーブデータに入れる（読み込むときは Lib/SaveData が補正する）
local GameState = {}

type Tables = { Flags: { [string]: boolean? }, Vars: { [string]: number }, SelfFlags: { [string]: boolean? } }

-- プレイヤーごとの表（プレイヤーが抜けたら自然に消えるよう、弱い参照にする）
local data: { [Player]: Tables } = setmetatable({}, { __mode = "k" }) :: any

local MAX_KEY_LENGTH = 64

local function tables(player): Tables
	local t = data[player]
	if not t then
		t = { Flags = {}, Vars = {}, SelfFlags = {} }
		data[player] = t
	end
	return t
end

local function okKey(name)
	return typeof(name) == "string" and #name > 0 and #name <= MAX_KEY_LENGTH
end

-- はじめの状態（何も立っていない）にする
function GameState.reset(player)
	data[player] = { Flags = {}, Vars = {}, SelfFlags = {} }
end

-- 補正済みのセーブデータ（Lib/SaveData.sanitize の結果）を入れる
function GameState.load(player, d)
	data[player] = {
		Flags = table.clone(d.Flags or {}),
		Vars = table.clone(d.Vars or {}),
		SelfFlags = table.clone(d.SelfFlags or {}),
	}
end

-- セーブ用に写しを返す
function GameState.export(player)
	local t = tables(player)
	return { Flags = table.clone(t.Flags), Vars = table.clone(t.Vars), SelfFlags = table.clone(t.SelfFlags) }
end

function GameState.flag(player, name): boolean
	return tables(player).Flags[name] == true
end

function GameState.setFlag(player, name, value: boolean)
	if okKey(name) then
		tables(player).Flags[name] = value and true or nil -- OFF は消しておく（セーブを小さく）
	end
end

function GameState.var(player, name): number
	return tables(player).Vars[name] or 0
end

function GameState.setVar(player, name, value)
	if okKey(name) and typeof(value) == "number" and value == value then
		tables(player).Vars[name] = math.clamp(math.floor(value), -1e9, 1e9)
	end
end

-- セルフフラグのキーは "イベントId:A"
function GameState.selfFlag(player, eventId, letter): boolean
	return tables(player).SelfFlags[eventId .. ":" .. letter] == true
end

function GameState.setSelfFlag(player, eventId, letter, value: boolean)
	local key = eventId .. ":" .. tostring(letter)
	if okKey(key) then
		tables(player).SelfFlags[key] = value and true or nil
	end
end

return GameState
