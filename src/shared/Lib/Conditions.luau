--!strict
-- イベントの出現条件・条件分岐の判定（純粋な関数。単体テストあり）
-- 条件は表のリストで、すべて満たすと true（AND）。リストが空か nil なら true。
--
--   { Flag = "名前" }                 フラグが ON
--   { NotFlag = "名前" }              フラグが OFF
--   { Var = "名前", Min = n, Max = n } 変数が Min 以上・Max 以下（片方だけでもよい）
--   { SelfFlag = "A" }                このイベントのセルフフラグが ON
--   { NotSelfFlag = "A" }             このイベントのセルフフラグが OFF
--   { Item = "Id", Min = n }          そのアイテムを n 個以上持っている（Min を省くと 1。装備中も1個と数える）
--   { Gold = n }                      お金が n 以上
--   { Level = n }                     レベルが n 以上
--   { Quest = "Id", State = "…" }     クエストの状態が none（受注前）/ active（進行中）/ ready（報告待ち）/ done（完了）
--   { Result = n }                    直前の選択肢で n 番目を選んだ（お金を取るコマンドの後は、取れたら 1・足りなければ 0）
--   { Full = true } / { NotFull = true }  主人公と仲間の HP と MP がみな満タン／だれかが減っている
--   { InParty = "Id" } / { NotInParty = "Id" }  その人が仲間にいる／いない
--   { AnyDead = true }                だれか（主人公か仲間）が戦闘不能
-- 知らない条件は「満たさない」とみなす（書き間違いで勝手に進まないように）
local Conditions = {}

-- 判定に使う値の読み方（サーバーが用意する。テストでは表で代わりを渡す）
export type State = {
	flag: (name: string) -> boolean,
	var: (name: string) -> number,
	selfFlag: (letter: string) -> boolean,
	itemCount: (id: string) -> number,
	gold: () -> number,
	level: () -> number,
	questState: (id: string) -> string,
	result: () -> number?,
	full: () -> boolean,
	inParty: ((id: string) -> boolean)?,
	anyDead: (() -> boolean)?,
}

export type Condition = { [string]: any }

local function one(c: Condition, s: State): boolean
	if c.Flag ~= nil then
		return s.flag(c.Flag)
	elseif c.NotFlag ~= nil then
		return not s.flag(c.NotFlag)
	elseif c.Var ~= nil then
		local v = s.var(c.Var)
		if c.Min ~= nil and v < c.Min then
			return false
		end
		if c.Max ~= nil and v > c.Max then
			return false
		end
		return c.Min ~= nil or c.Max ~= nil
	elseif c.SelfFlag ~= nil then
		return s.selfFlag(c.SelfFlag)
	elseif c.NotSelfFlag ~= nil then
		return not s.selfFlag(c.NotSelfFlag)
	elseif c.Item ~= nil then
		return s.itemCount(c.Item) >= (c.Min or 1)
	elseif c.Gold ~= nil then
		return s.gold() >= c.Gold
	elseif c.Level ~= nil then
		return s.level() >= c.Level
	elseif c.Quest ~= nil then
		return s.questState(c.Quest) == c.State
	elseif c.InParty ~= nil then
		return s.inParty ~= nil and s.inParty(c.InParty)
	elseif c.NotInParty ~= nil then
		return s.inParty ~= nil and not s.inParty(c.NotInParty)
	elseif c.AnyDead ~= nil then
		return s.anyDead ~= nil and s.anyDead() == (c.AnyDead == true)
	elseif c.Result ~= nil then
		return s.result() == c.Result
	elseif c.Full ~= nil then
		return s.full()
	elseif c.NotFull ~= nil then
		return not s.full()
	end
	return false
end

-- すべての条件を満たすか
function Conditions.evaluate(conds: { Condition }?, s: State): boolean
	if not conds then
		return true
	end
	for _, c in ipairs(conds) do
		if not one(c, s) then
			return false
		end
	end
	return true
end

return Conditions
