--!strict
-- イベントコマンドの実行（純粋な部分。単体テストあり）
-- コマンドを上から順に実行する。実際の操作（会話窓を出す・お金を渡す…）は ctx の関数で行う。
--
-- コマンドは「何をするか」を表すキー1つと、その付け足し（Speaker・Value・Count・Then・Else）で書く:
--   { Text = "文章", Speaker = "名前" }         会話窓に出して、送られるまで待つ
--   { Choice = { "はい", "いいえ" } }            選択肢。選んだ番号は { Result = n } の条件で使える
--   { If = { 条件… }, Then = { … }, Else = { … } }  条件分岐（条件の書き方は Lib/Conditions）
--   { SetFlag = "名前", Value = true }          フラグを ON（Value = false で OFF）
--   { SetVar = "名前", Value = 3 }              変数に入れる
--   { AddVar = "名前", Value = 1 }              変数に足す（引くときは負の数）
--   { SetSelfFlag = "A", Value = true }         このイベントのセルフフラグ
--   { GiveGold = 10 } / { TakeGold = 10 }       お金を渡す／もらう（足りなければもらわずに Result = 0）
--   { GiveItem = "Id", Count = 1 }              道具・武器・防具を渡す
--   { TakeItem = "Id", Count = 1 }              もらう（足りなければもらわずに Result = 0）
--   { GiveExp = 30 }                            経験値を渡す
--   { Heal = true }                             主人公と仲間の HP・MP を全回復
--   { StartQuest = "Id" } / { CompleteQuest = "Id" }  クエストの受注／報告（報酬を渡す）
--   { OpenShop = "Id" }                         お店の画面を開く
--   { Common = "Id" }                           コモンイベントを呼ぶ
--   { Ending = true }                           エンディングを始める
--   { Warp = "Id" } / { Warp = "Id.地点" }      地域（Data/Areas）へ移動する
--   { SetRespawn = "Id.地点" }                  全滅したときに戻る場所を決める
--   { AddMember = "Id" }                        仲間に加える（加えられなければ Result = 0。満員・もういる・知らない Id）
--   { RemoveMember = "Id" }                     仲間から外す（いなければ Result = 0）
--   { Revive = true }                           教会: 代金を払って戦闘不能の人を全員生き返らせる（だれもいない・お金が足りなければ Result = 0）
--   { Wait = 1 }                                秒数だけ待つ
local Conditions = require(script.Parent.Conditions)

local Interpreter = {}

export type Ctx = {
	state: Conditions.State, -- 条件の判定に使う値（result は Interpreter が差し替える）
	text: (speaker: string?, text: string) -> (),
	choice: (options: { string }) -> number,
	setFlag: (name: string, value: boolean) -> (),
	setVar: (name: string, value: number) -> (),
	setSelfFlag: (letter: string, value: boolean) -> (),
	giveGold: (amount: number) -> (),
	takeGold: (amount: number) -> boolean,
	giveItem: (id: string, count: number) -> (),
	takeItem: (id: string, count: number) -> boolean,
	giveExp: (amount: number) -> (),
	heal: () -> (),
	startQuest: (id: string) -> (),
	completeQuest: (id: string) -> (),
	openShop: (id: string) -> (),
	commonEvent: (id: string) -> { any }?,
	ending: () -> (),
	warp: (target: string) -> (),
	setRespawn: (target: string) -> (),
	addMember: (id: string) -> boolean,
	removeMember: (id: string) -> boolean,
	revive: () -> boolean,
	wait: (seconds: number) -> (),
	warn: (message: string) -> (),
	aborted: () -> boolean, -- プレイヤーが抜けたなど、続けられないとき true
}

local MAX_DEPTH = 10 -- コモンイベントの呼び出しの深さの上限（呼び合いで止まらなくなるのを防ぐ）

-- 実行の途中の状態（選択肢の結果など）
type Run = { result: number?, stopped: boolean }

local runList: (commands: { any }, ctx: Ctx, run: Run, depth: number) -> ()

local function runOne(cmd: { [string]: any }, ctx: Ctx, run: Run, depth: number)
	if cmd.Text ~= nil then
		ctx.text(cmd.Speaker, cmd.Text)
	elseif cmd.Choice ~= nil then
		run.result = ctx.choice(cmd.Choice)
	elseif cmd.If ~= nil then
		-- 条件の判定では、直前の選択肢の結果も使える
		local base = ctx.state
		local s = table.clone(base) :: any
		s.result = function()
			return run.result
		end
		if Conditions.evaluate(cmd.If, s) then
			runList(cmd.Then or {}, ctx, run, depth)
		else
			runList(cmd.Else or {}, ctx, run, depth)
		end
	elseif cmd.SetFlag ~= nil then
		ctx.setFlag(cmd.SetFlag, cmd.Value ~= false)
	elseif cmd.SetVar ~= nil then
		ctx.setVar(cmd.SetVar, cmd.Value or 0)
	elseif cmd.AddVar ~= nil then
		ctx.setVar(cmd.AddVar, ctx.state.var(cmd.AddVar) + (cmd.Value or 0))
	elseif cmd.SetSelfFlag ~= nil then
		ctx.setSelfFlag(cmd.SetSelfFlag, cmd.Value ~= false)
	elseif cmd.GiveGold ~= nil then
		ctx.giveGold(cmd.GiveGold)
	elseif cmd.TakeGold ~= nil then
		run.result = ctx.takeGold(cmd.TakeGold) and 1 or 0
	elseif cmd.GiveItem ~= nil then
		ctx.giveItem(cmd.GiveItem, cmd.Count or 1)
	elseif cmd.TakeItem ~= nil then
		run.result = ctx.takeItem(cmd.TakeItem, cmd.Count or 1) and 1 or 0
	elseif cmd.GiveExp ~= nil then
		ctx.giveExp(cmd.GiveExp)
	elseif cmd.Heal ~= nil then
		ctx.heal()
	elseif cmd.StartQuest ~= nil then
		ctx.startQuest(cmd.StartQuest)
	elseif cmd.CompleteQuest ~= nil then
		ctx.completeQuest(cmd.CompleteQuest)
	elseif cmd.OpenShop ~= nil then
		ctx.openShop(cmd.OpenShop)
	elseif cmd.Common ~= nil then
		if depth >= MAX_DEPTH then
			ctx.warn(
				("コモンイベント %s の呼び出しが深すぎるので止めた"):format(tostring(cmd.Common))
			)
			run.stopped = true
			return
		end
		local list = ctx.commonEvent(cmd.Common)
		if not list then
			ctx.warn(("コモンイベント %s が見つからない"):format(tostring(cmd.Common)))
			return
		end
		runList(list, ctx, run, depth + 1)
	elseif cmd.Ending ~= nil then
		ctx.ending()
	elseif cmd.Warp ~= nil then
		ctx.warp(cmd.Warp)
	elseif cmd.SetRespawn ~= nil then
		ctx.setRespawn(cmd.SetRespawn)
	elseif cmd.AddMember ~= nil then
		run.result = ctx.addMember(cmd.AddMember) and 1 or 0
	elseif cmd.RemoveMember ~= nil then
		run.result = ctx.removeMember(cmd.RemoveMember) and 1 or 0
	elseif cmd.Revive ~= nil then
		run.result = ctx.revive() and 1 or 0
	elseif cmd.Wait ~= nil then
		ctx.wait(cmd.Wait)
	else
		-- 知らないコマンド：書き間違いのまま進むと危ないので、ここでイベントを終える
		local keys = {}
		for k in pairs(cmd) do
			table.insert(keys, tostring(k))
		end
		ctx.warn(("知らないコマンドなのでイベントを終える: { %s }"):format(table.concat(keys, ", ")))
		run.stopped = true
	end
end

runList = function(commands, ctx, run, depth)
	for _, cmd in ipairs(commands) do
		if run.stopped or ctx.aborted() then
			run.stopped = true
			return
		end
		runOne(cmd, ctx, run, depth)
	end
end

-- コマンドの列を最後まで（または止まるまで）実行する。最後まで実行できたら true
function Interpreter.run(commands: { any }, ctx: Ctx): boolean
	local run: Run = { result = nil, stopped = false }
	runList(commands, ctx, run, 0)
	return not run.stopped
end

return Interpreter
