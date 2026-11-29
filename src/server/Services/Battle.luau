-- ターン制の戦闘を進める部品。ダメージや経験値はすべてサーバーで決める（クライアントは表示と入力だけ）
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local S = require(script.Parent)
local RPG = ReplicatedStorage:WaitForChild("RPG")
local Config = require(RPG:WaitForChild("Config"))
local EnemyDefs = require(RPG:WaitForChild("Data"):WaitForChild("Enemies"))
local BattleCalc = require(RPG:WaitForChild("Lib"):WaitForChild("BattleCalc"))
local Effects = require(RPG.Lib:WaitForChild("Effects"))
local AreaCalc = require(RPG.Lib:WaitForChild("AreaCalc"))
local Tactics = require(RPG.Lib:WaitForChild("Tactics"))
local Database = require(RPG.Lib:WaitForChild("Database"))
local AreaDefs = RPG.Data:FindFirstChild("Areas") and require(RPG.Data.Areas) or {}
local pickEnemySkill, enemySkill -- 敵の技（下で中身を入れる）
local Remotes = RPG:WaitForChild("Remotes")
local BattleStart = Remotes:WaitForChild("BattleStart")
local BattleCommand = Remotes:WaitForChild("BattleCommand")
local BattleUpdate = Remotes:WaitForChild("BattleUpdate")
local BattleEnd = Remotes:WaitForChild("BattleEnd")
local Notice = Remotes:WaitForChild("Notice")

local Battle = {}

-- 戦闘メッセージの1行。文字列か、演出（fx）とその時点の数値（st）付きの表
export type LogLine = string | { text: string, fx: any?, st: any? }

local battles = {} -- [player] = { enemy = Model, type = string, def = table, hp = number, busy = bool, turn = number, charged = bool }
local cooldown = {} -- [player] = os.clock() まではエンカウントしない
local noticeCooldown = {} -- [player] = os.clock() まではボスの「近づけない」を出さない
local rng = Random.new()

function Battle.isInBattle(player)
	return battles[player] ~= nil
end

-- この秒数のあいだ、敵に触れても戦闘にならない
function Battle.setCooldown(player, seconds)
	cooldown[player] = os.clock() + seconds
end

---------------------------------------------------------------- メッセージと数値
-- 戦闘メッセージの各行に「その行を表示する時点の数値」を付ける。
-- クライアントは1行ずつ時間をかけて表示するので、HUD は属性ではなくこの数値に合わせて更新する
-- （そうしないと、メッセージより先に HP やお金の表示が変わってしまう）
-- まだ数値が付いていない行に、いまの数値を付ける。ステータスを変えたら、その行を足した直後に呼ぶ
local function stamp(log: { LogLine }, player)
	local st = S.PlayerData.snapshot(player)
	for i, line in ipairs(log) do
		if typeof(line) == "string" then
			log[i] = { text = line, st = st }
		elseif not line.st then
			line.st = st
		end
	end
end

local function sendUpdate(player, bt, log: { LogLine })
	stamp(log, player)
	BattleUpdate:FireClient(player, { log = log, enemyHP = math.max(bt.hp, 0), enemyMaxHP = bt.def.MaxHP })
end

---------------------------------------------------------------- 開始・終了
-- result: "win" / "lose" / "run"（逃げた・中断）
function Battle.finish(player, result, log: { LogLine })
	local bt = battles[player]
	if not bt then
		return
	end
	battles[player] = nil
	cooldown[player] = os.clock() + Config.BattleCooldown
	player:SetAttribute("InBattle", false)
	S.States.endBattle(player) -- 戦闘が終わると治る状態（眠りなど）
	if result ~= "lose" then
		S.PlayerData.setFrozen(player, false)
		-- 倒れた人は戦闘不能のまま（生き返るのは教会。docs/PARTY.md の S19）
	end

	if result == "win" then
		S.Enemies.defeat(bt.enemy, bt.def, #log)
	else
		bt.enemy:SetAttribute("Busy", false)
		-- 逃げた・全滅した後、その敵はしばらく追いかけない（すぐまた捕まらないように）
		bt.enemy:SetAttribute("RestUntil", os.clock() + Config.ChaseRest)
	end

	if result == "lose" then
		-- 全滅：お金は半分、経験値はそのまま。
		-- 復活（全回復してスポーン地点へ戻す）は、メッセージが流れ終わって画面が暗くなってから行う
		local gold = player:GetAttribute("Gold")
		if gold > 0 then
			S.PlayerData.setGold(player, math.floor(gold / 2))
			table.insert(log, "お金が半分になってしまった……")
		end
		table.insert(log, "目の前が真っ暗になった……")
		table.insert(log, "（教会で目を覚ます……）")
		player:SetAttribute("Downed", true)
		local wait = #log * Config.MessageDelay + Config.ReviveDelay
		cooldown[player] = os.clock() + wait + Config.BattleCooldown
		task.delay(wait, function()
			-- 待っている間にデバッグでフェーズを切り替えたら（Downed が false に戻されていたら）何もしない
			if not player.Parent or not player:GetAttribute("Downed") then
				return
			end
			S.States.clear(player) -- 復活したら状態も治る
			S.Party.reviveAll(player) -- 全員を教会で強制的に生き返らせる（全回復）
			local char = player.Character
			if char then
				char:PivotTo(S.Areas.respawnCFrame(player)) -- 最後に寄った教会の前
			end
			S.Followers.snap(player) -- 仲間も後ろへ
			S.PlayerData.setFrozen(player, false)
			player:SetAttribute("Downed", false)
		end)
	end

	stamp(log, player)
	if player.Parent then
		BattleEnd:FireClient(player, { result = result, log = log })
	end
end

-- 戦闘を始める（条件は確かめない。tryStart か検証から呼ぶ）
function Battle.start(player, enemy)
	local enemyType = enemy:GetAttribute("EnemyType")
	local def = EnemyDefs[enemyType]
	if not def then
		return
	end
	if def.RequiresQuest and not S.Quests.isUnlocked(player, def.RequiresQuest) then
		if (noticeCooldown[player] or 0) < os.clock() then
			noticeCooldown[player] = os.clock() + 4
			Notice:FireClient(player, def.LockedText or "今は戦えないようだ。")
		end
		return
	end
	enemy:SetAttribute("Busy", true)
	player:SetAttribute("InBattle", true)
	-- 戦う人: 主人公と、いまの仲間（戦闘の途中では変わらない）
	local actors = { { id = S.PlayerData.db.leader, name = player.DisplayName } }
	for _, m in ipairs(S.Party.list(player)) do
		local a = S.PlayerData.db.actors[m.Id]
		table.insert(actors, { id = m.Id, name = a and a.Name or m.Id, tactic = m.Tactic or "manual" })
	end
	battles[player] = {
		enemy = enemy,
		type = enemyType,
		def = def,
		hp = def.MaxHP,
		busy = false,
		turn = 0,
		charged = false,
		actors = actors,
	}
	S.PlayerData.setFrozen(player, true)
	-- 主人公は敵の方を、ふつうの敵は主人公の方を向く（ボスは撃破の演出で元の位置と向きを使うので向きを変えない）
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if root then
		local p, e = root.Position, enemy:GetPivot().Position
		if (Vector3.new(e.X, 0, e.Z) - Vector3.new(p.X, 0, p.Z)).Magnitude > 0.5 then
			char:PivotTo(CFrame.lookAt(p, Vector3.new(e.X, p.Y, e.Z)))
			if not def.Boss then
				-- 歩いている途中の敵は、歩きが止まる（0.1 秒ごとに調べている）のを待ってから向きを変える
				task.delay(0.25, function()
					if battles[player] and battles[player].enemy == enemy then
						local now = enemy:GetPivot().Position
						enemy:PivotTo(CFrame.lookAt(now, Vector3.new(p.X, now.Y, p.Z)))
					end
				end)
			end
		end
	end
	-- 戦う場所: 敵の Stage → 敵がいる地域の Stage → いつもの場所
	local area = AreaCalc.find(AreaDefs, enemy:GetPivot().Position)
	local stage = def.Stage or (area and area.Stage) or Config.BattleStage
	BattleStart:FireClient(player, {
		stage = stage, -- 戦う場所（ゲームの Stages の名前）
		name = def.DisplayName,
		hp = def.MaxHP,
		maxHP = def.MaxHP,
		boss = def.Boss == true,
		model = enemy, -- 戦う相手のモデル（ボスを倒したときの演出で映す）
		noRun = def.NoRun == true,
		st = S.PlayerData.snapshot(player),
		actors = actors, -- 戦う人（主人公と仲間）{ id, name }。コマンドはこの順に一人ずつ選ぶ
	})
end

-- フィールドで敵に触れたとき。戦えない状態なら何もしない
function Battle.tryStart(player, enemy)
	if
		battles[player]
		or player:GetAttribute("InEnding")
		or player:GetAttribute("Downed")
		or player:GetAttribute("InEvent")
		or player:GetAttribute("DebugNoEncounter") -- デバッグの「敵と戦わない」
	then
		return
	end
	if (cooldown[player] or 0) > os.clock() then
		return
	end
	Battle.start(player, enemy)
end

-- 戦闘中にリセットした（キャラクターが作り直された）ら、戦闘は終了扱い
function Battle.onRespawn(player)
	if battles[player] then
		Battle.finish(player, "run", { "戦闘が中断された。" })
	end
end

function Battle.onLeave(player)
	local bt = battles[player]
	if bt then
		bt.enemy:SetAttribute("Busy", false)
	end
	battles[player] = nil
	cooldown[player] = nil
	noticeCooldown[player] = nil
end

---------------------------------------------------------------- 敵の技
-- 敵の技（Enemies の Skills = { { Skill = "Id", Rate = 0.3 } }）。Rate の確率で使い、使わなければ通常の攻撃
pickEnemySkill = function(def)
	for _, a in ipairs(def.Skills or {}) do
		local sk = S.PlayerData.db.skills[a.Skill]
		if sk and rng:NextNumber() < (a.Rate or 0) then
			return sk
		end
	end
	return nil
end

-- 敵が技を使う（相手 unit は主人公か仲間。Party.unit）。効果の結果を文章にして log に足す
enemySkill = function(player, def, sk, defending, log, unit)
	local target = { hp = unit.hp(), maxHP = unit.maxHP(), mp = unit.mp(), maxMP = unit.maxMP(), def = unit.def() }
	local parts, fx = {}, nil
	for _, r in ipairs(Effects.apply(sk.Effects or {}, { level = 1, atk = def.Atk }, target, rng)) do
		if r.kind == "damage" then
			local dmg = defending and BattleCalc.defended(r.amount) or r.amount
			unit.setHP(unit.hp() - dmg)
			table.insert(parts, ("%sは %d のダメージを受けた！"):format(unit.name, dmg))
			fx = fx or { kind = "hitPlayer", amount = dmg }
		elseif r.kind == "addState" or r.kind == "removeState" then
			local line = S.States.applyResult(player, r, "battle", unit.id)
			if line then
				table.insert(parts, line)
			end
		end
	end
	local head = (sk.EnemyText or "%sの%s！"):format(def.DisplayName, sk.Name)
	table.insert(log, { text = head .. (#parts > 0 and (" " .. table.concat(parts, " ")) or ""), fx = fx })
end

---------------------------------------------------------------- ターン
-- 一人分のコマンド: "attack" / "defend" / "run"（主人公だけ）/ "skill:Id" / "item:Id"。
-- 相手を選ぶ呪文・道具は "skill:Id>相手の Id"（相手は主人公か仲間）
local function parseCommand(cmd)
	if typeof(cmd) ~= "string" or #cmd > 80 then
		return nil
	end
	local body, target = cmd:match("^(.-)>([%w_]+)$")
	body = body or cmd
	if body == "attack" or body == "defend" or body == "run" then
		return { kind = body, target = target }
	end
	local kind, id = S.Abilities.parse(body)
	if kind then
		return { kind = kind, id = id, target = target }
	end
	return nil
end

-- 生きている（HP が 1 以上）人の窓口の一覧
local function aliveUnits(player, bt)
	local out = {}
	for _, a in ipairs(bt.actors) do
		local u = S.Party.unit(player, a.id)
		if u and u.hp() > 0 then
			table.insert(out, u)
		end
	end
	return out
end

-- 届いたコマンドを、人ごとの表にする。文字列なら主人公の分（仲間は「防御」）。
-- 表なら { [人の Id] = コマンド }。知らない人・形のおかしいコマンドがあれば nil
local function readCommands(player, bt, raw)
	local leader = S.PlayerData.db.leader
	local out = {}
	if typeof(raw) == "string" then
		local c = parseCommand(raw)
		if not c then
			return nil
		end
		out[leader] = c
		for _, a in ipairs(bt.actors) do
			if a.id ~= leader then
				out[a.id] = { kind = "defend" }
			end
		end
		return out
	end
	if typeof(raw) ~= "table" then
		return nil
	end
	local known = {}
	for _, a in ipairs(bt.actors) do
		known[a.id] = true
	end
	local n = 0
	for id, cmd in pairs(raw) do
		n += 1
		if n > 8 or typeof(id) ~= "string" or not known[id] then
			return nil
		end
		local c = parseCommand(cmd)
		if not c or (c.kind == "run" and id ~= leader) then
			return nil
		end
		if c.target and not known[c.target] then
			return nil
		end
		out[id] = c
	end
	-- 生きている人の分がそろっていなければ、その人は「防御」
	for _, u in ipairs(aliveUnits(player, bt)) do
		out[u.id] = out[u.id] or { kind = "defend" }
	end
	return out
end

-- さくせんの仲間は、届いたコマンドではなく、さくせんで行動を決める（Lib/Tactics）
local function applyTactics(player, bt, cmds)
	local alive = aliveUnits(player, bt)
	local allies = {}
	for _, u in ipairs(alive) do
		table.insert(allies, { id = u.id, hp = u.hp(), maxHP = u.maxHP() })
	end
	for _, u in ipairs(alive) do
		local m = not u.isLeader and S.Party.find(player, u.id)
		local tactic = m and m.Tactic or "manual"
		if tactic ~= "manual" then
			local cmd = Tactics.choose(
				tactic,
				{ id = u.id, mp = u.mp(), skills = u.skills() },
				allies,
				S.PlayerData.db.skills,
				function(def)
					return Database.usableIn(def, "battle")
				end
			)
			cmds[u.id] = cmd and parseCommand(cmd) or { kind = "attack" }
		end
	end
end

local function onCommand(player, raw)
	local bt = battles[player]
	if not bt or bt.busy then
		return
	end
	local cmds = readCommands(player, bt, raw)
	if not cmds then
		return -- 知らないコマンドはターンを使わずに無視する
	end
	applyTactics(player, bt, cmds)
	-- 呪文・道具は、使えるかを先に確かめる（使えなければターンを使わずに理由を返す）
	for _, u in ipairs(aliveUnits(player, bt)) do
		local c = cmds[u.id]
		if c and (c.kind == "skill" or c.kind == "item") then
			local ok, why = S.Abilities.check(player, c.kind, c.id, "battle", u)
			if not ok then
				sendUpdate(player, bt, { why })
				return
			end
		end
	end
	if cmds[S.PlayerData.db.leader] and cmds[S.PlayerData.db.leader].kind == "run" and bt.def.NoRun then
		-- ボスからは逃げられない（ターンは消費しない）
		sendUpdate(player, bt, { "ボスからは逃げられない！" })
		return
	end
	bt.busy = true

	local def = bt.def
	local log: { LogLine } = {}
	local defending = {}

	-- 味方の行動（主人公 → 仲間の順）。倒れている人は行動しない
	for _, a in ipairs(bt.actors) do
		local u = S.Party.unit(player, a.id)
		local c = cmds[a.id]
		if u and c and u.hp() > 0 and bt.hp > 0 then
			-- 眠りなどで動けないときは、行動の代わりにその文章
			local blockedText = S.States.blocked(player, u.id)
			if blockedText then
				table.insert(log, blockedText)
			elseif c.kind == "attack" then
				local dmg = BattleCalc.physical(u.atk(), def.Def, rng)
				bt.hp -= dmg
				table.insert(log, {
					text = ("%sの攻撃！ %sに %d のダメージ！"):format(u.name, def.DisplayName, dmg),
					fx = { kind = "hitEnemy", amount = dmg, hp = math.max(bt.hp, 0) },
				})
			elseif c.kind == "skill" or c.kind == "item" then
				local out = S.Abilities.use(
					player,
					c.kind,
					c.id,
					"battle",
					{ name = def.DisplayName, hp = bt.hp, maxHP = def.MaxHP, def = def.Def },
					{ user = u.id, target = c.target }
				)
				if out.ok then
					if out.enemyHP then
						bt.hp = out.enemyHP
					end
					table.insert(log, { text = out.text, fx = out.fx })
				else
					table.insert(log, ("%sは%s"):format(u.name, out.message or "何もできなかった。"))
				end
			elseif c.kind == "defend" then
				defending[u.id] = true
				table.insert(log, ("%sは身を守っている。"):format(u.name))
			elseif c.kind == "run" then
				if rng:NextNumber() < Config.RunChance then
					Battle.finish(
						player,
						"run",
						{ ("%sは逃げ出した！"):format(u.name), "うまく逃げきれた！" }
					)
					return
				end
				table.insert(log, "しかし回り込まれてしまった！")
			end
			stamp(log, player) -- ここまでの行は、この行動の結果の数値
		end
	end

	-- 敵を倒した？
	if bt.hp <= 0 then
		if def.Boss then
			table.insert(log, {
				text = ("%sは崩れ落ちた……！"):format(def.DisplayName),
				fx = { kind = "defeat", boss = true },
			})
		else
			table.insert(log, { text = ("%sを倒した！"):format(def.DisplayName), fx = { kind = "defeat" } })
		end
		stamp(log, player) -- 経験値やお金が増える前の数値
		-- 「経験値」の行では経験値のバーだけ進める（レベルが上がる場合は満タンで止める）。
		-- HP の全回復やレベルの表示は「レベルが上がった」の行で変わる
		local st = S.PlayerData.snapshot(player)
		st.Exp = math.min(st.Exp + def.Exp, st.NextExp)
		table.insert(log, { text = ("経験値を %d 獲得！"):format(def.Exp), st = st })
		if def.Gold and def.Gold > 0 then
			S.PlayerData.setGold(player, player:GetAttribute("Gold") + def.Gold)
			local st2 = table.clone(st)
			st2.Gold = player:GetAttribute("Gold")
			table.insert(log, { text = ("%d ゴールドを手に入れた！"):format(def.Gold), st = st2 })
		end
		-- 経験値は生きている人それぞれに（倒れている人は無し）
		if player:GetAttribute("HP") > 0 then
			S.PlayerData.addExp(player, def.Exp, log) -- レベルアップの行は、あとで上がった後の数値が付く
		end
		for _, a in ipairs(bt.actors) do
			local u = S.Party.unit(player, a.id)
			if u and not u.isLeader and u.hp() > 0 then
				local before = #log
				S.Party.addExp(player, a.id, def.Exp, log)
				if #log > before then
					stamp(log, player)
				end
			end
		end
		player:SetAttribute("Kills", player:GetAttribute("Kills") + 1)
		S.Quests.onEnemyDefeated(player, bt.type, log)
		sendUpdate(player, bt, {})
		Battle.finish(player, "win", log)
		return
	end

	-- 敵のターン。生きている人の中から相手を選ぶ（検証では bt.forceTarget で決められる）
	bt.turn += 1
	local alive = aliveUnits(player, bt)
	local target = alive[rng:NextInteger(1, #alive)]
	if bt.forceTarget then
		for _, u in ipairs(alive) do
			if u.id == bt.forceTarget then
				target = u
			end
		end
	end
	if def.ChargeEvery and not bt.charged and bt.turn % def.ChargeEvery == 0 then
		-- 力をためる（このターンは攻撃しない）。次のターンに強攻撃
		bt.charged = true
		table.insert(
			log,
			{ text = ("%sは力をためている……！"):format(def.DisplayName), fx = { kind = "charge" } }
		)
		stamp(log, player)
	elseif target then
		local power = 1
		if bt.charged then
			bt.charged = false
			power = def.ChargePower or 2
			table.insert(log, ("%sの痛恨の一撃！"):format(def.DisplayName))
			stamp(log, player) -- ダメージを受ける前の数値
		end
		local skill = power == 1 and pickEnemySkill(def) or nil
		if skill then
			enemySkill(player, def, skill, defending[target.id], log, target)
		else
			local dmg = BattleCalc.physical(def.Atk * power, target.def(), rng)
			if defending[target.id] then
				dmg = BattleCalc.defended(dmg)
			end
			target.setHP(target.hp() - dmg)
			table.insert(log, {
				text = ("%sの攻撃！ %sは %d のダメージを受けた！"):format(
					def.DisplayName,
					target.name,
					dmg
				),
				fx = { kind = "hitPlayer", amount = dmg, heavy = power > 1 },
			})
		end
		stamp(log, player)
		if target.hp() <= 0 then
			table.insert(log, ("%sは力尽きた……"):format(target.name))
			stamp(log, player)
		end
	end

	-- ターンの終わり：毒などのダメージと、時間で治る状態（生きている人それぞれ）
	for _, u in ipairs(aliveUnits(player, bt)) do
		S.States.endTurn(player, log, u.id)
		stamp(log, player)
		if u.hp() <= 0 then
			table.insert(log, ("%sは力尽きた……"):format(u.name))
			stamp(log, player)
		end
	end

	-- 全員倒れたら全滅
	if #aliveUnits(player, bt) == 0 then
		stamp(log, player) -- お金が減る前の数値
		sendUpdate(player, bt, {})
		Battle.finish(player, "lose", log)
		return
	end

	sendUpdate(player, bt, log)
	bt.busy = false
end

---------------------------------------------------------------- 検証用
function Battle.getState(player)
	local bt = battles[player]
	return bt and { hp = bt.hp, turn = bt.turn, charged = bt.charged, type = bt.type } or nil
end

-- 敵が狙う人を決める（検証用。nil なら生きている人からランダム）
function Battle.forceTarget(player, id)
	if battles[player] then
		battles[player].forceTarget = id
	end
end

function Battle.setEnemyHP(player, hp)
	if battles[player] then
		battles[player].hp = hp
	end
end

function Battle.init()
	BattleCommand.OnServerEvent:Connect(onCommand)
end

return Battle
