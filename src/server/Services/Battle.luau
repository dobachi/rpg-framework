-- ターン制の戦闘を進める部品。ダメージや経験値はすべてサーバーで決める（クライアントは表示と入力だけ）
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local S = require(script.Parent)
local RPG = ReplicatedStorage:WaitForChild("RPG")
local Config = require(RPG:WaitForChild("Config"))
local EnemyDefs = require(RPG:WaitForChild("Data"):WaitForChild("Enemies"))
local BattleCalc = require(RPG:WaitForChild("Lib"):WaitForChild("BattleCalc"))
local Effects = require(RPG.Lib:WaitForChild("Effects"))
local AreaCalc = require(RPG.Lib:WaitForChild("AreaCalc"))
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
		player:SetAttribute("Downed", true)
		local wait = #log * Config.MessageDelay + Config.ReviveDelay
		cooldown[player] = os.clock() + wait + Config.BattleCooldown
		task.delay(wait, function()
			-- 待っている間にデバッグでフェーズを切り替えたら（Downed が false に戻されていたら）何もしない
			if not player.Parent or not player:GetAttribute("Downed") then
				return
			end
			S.States.clear(player) -- 復活したら状態も治る
			player:SetAttribute("HP", player:GetAttribute("MaxHP"))
			player:SetAttribute("MP", player:GetAttribute("MaxMP"))
			local char = player.Character
			if char then
				char:PivotTo(S.Areas.respawnCFrame(player)) -- 最後に決めた場所（宿屋など）か、スポーン地点
			end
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
	battles[player] =
		{ enemy = enemy, type = enemyType, def = def, hp = def.MaxHP, busy = false, turn = 0, charged = false }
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

-- 敵が技を使う（相手はプレイヤー）。効果の結果を文章にして log に足す
enemySkill = function(player, def, sk, defending, log)
	local target = {
		hp = player:GetAttribute("HP"),
		maxHP = player:GetAttribute("MaxHP"),
		mp = player:GetAttribute("MP"),
		maxMP = player:GetAttribute("MaxMP"),
		def = S.PlayerData.totalDef(player),
	}
	local parts, fx = {}, nil
	for _, r in ipairs(Effects.apply(sk.Effects or {}, { level = 1, atk = def.Atk }, target, rng)) do
		if r.kind == "damage" then
			local dmg = defending and BattleCalc.defended(r.amount) or r.amount
			player:SetAttribute("HP", math.max(0, player:GetAttribute("HP") - dmg))
			table.insert(parts, ("%sは %d のダメージを受けた！"):format(player.DisplayName, dmg))
			fx = fx or { kind = "hitPlayer", amount = dmg }
		elseif r.kind == "addState" or r.kind == "removeState" then
			local line = S.States.applyResult(player, r, "battle")
			if line then
				table.insert(parts, line)
			end
		end
	end
	local head = (sk.EnemyText or "%sの%s！"):format(def.DisplayName, sk.Name)
	table.insert(log, { text = head .. (#parts > 0 and (" " .. table.concat(parts, " ")) or ""), fx = fx })
end

---------------------------------------------------------------- ターン
local function onCommand(player, cmd)
	local bt = battles[player]
	if not bt or bt.busy or typeof(cmd) ~= "string" or #cmd > 80 then
		return
	end
	-- 知らないコマンドはターンを使わずに無視する
	if not (cmd == "attack" or cmd == "defend" or cmd == "run" or S.Abilities.parse(cmd)) then
		return
	end
	bt.busy = true

	local def = bt.def
	local name = player.DisplayName
	local log: { LogLine } = {}
	local defending = false
	-- 眠りなどで動けないときは、行動の代わりにその文章（ターンは進む）
	local blockedText = S.States.blocked(player)

	if blockedText then
		table.insert(log, blockedText)
	elseif cmd == "attack" then
		local dmg = BattleCalc.physical(S.PlayerData.totalAtk(player), def.Def, rng)
		bt.hp -= dmg
		-- ログの行は文字列か { text, fx }。fx はその行を表示するときにクライアントが出す演出
		table.insert(log, {
			text = ("%sの攻撃！ %sに %d のダメージ！"):format(name, def.DisplayName, dmg),
			fx = { kind = "hitEnemy", amount = dmg, hp = math.max(bt.hp, 0) },
		})
	elseif S.Abilities.parse(cmd) then
		-- 呪文・道具（"skill:Id" / "item:Id"）。使えないときはターンを使わない
		local kind, id = S.Abilities.parse(cmd)
		local out = S.Abilities.use(
			player,
			kind :: string,
			id :: string,
			"battle",
			{ name = def.DisplayName, hp = bt.hp, maxHP = def.MaxHP, def = def.Def }
		)
		if not out.ok then
			sendUpdate(player, bt, { out.message })
			bt.busy = false
			return
		end
		if out.enemyHP then
			bt.hp = out.enemyHP
		end
		table.insert(log, { text = out.text, fx = out.fx })
	elseif cmd == "defend" then
		defending = true
		table.insert(log, ("%sは身を守っている。"):format(name))
	elseif cmd == "run" then
		if def.NoRun then
			-- ボスからは逃げられない（ターンは消費しない）
			sendUpdate(player, bt, { "ボスからは逃げられない！" })
			bt.busy = false
			return
		end
		if rng:NextNumber() < Config.RunChance then
			Battle.finish(player, "run", { ("%sは逃げ出した！"):format(name), "うまく逃げきれた！" })
			return
		end
		table.insert(log, "しかし回り込まれてしまった！")
	else
		bt.busy = false
		return
	end

	stamp(log, player) -- ここまでの行は、プレイヤーの行動の結果の数値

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
		S.PlayerData.addExp(player, def.Exp, log) -- レベルアップの行は、あとで上がった後の数値が付く
		player:SetAttribute("Kills", player:GetAttribute("Kills") + 1)
		S.Quests.onEnemyDefeated(player, bt.type, log)
		sendUpdate(player, bt, {})
		Battle.finish(player, "win", log)
		return
	end

	-- 敵のターン
	bt.turn += 1
	local hp = player:GetAttribute("HP")
	if def.ChargeEvery and not bt.charged and bt.turn % def.ChargeEvery == 0 then
		-- 力をためる（このターンは攻撃しない）。次のターンに強攻撃
		bt.charged = true
		table.insert(
			log,
			{ text = ("%sは力をためている……！"):format(def.DisplayName), fx = { kind = "charge" } }
		)
		stamp(log, player)
	else
		local power = 1
		if bt.charged then
			bt.charged = false
			power = def.ChargePower or 2
			table.insert(log, ("%sの痛恨の一撃！"):format(def.DisplayName))
			stamp(log, player) -- ダメージを受ける前の数値
		end
		local skill = power == 1 and pickEnemySkill(def) or nil
		if skill then
			enemySkill(player, def, skill, defending, log)
			hp = player:GetAttribute("HP")
		else
			local dmg = BattleCalc.physical(def.Atk * power, S.PlayerData.totalDef(player), rng)
			if defending then
				dmg = BattleCalc.defended(dmg)
			end
			hp = math.max(0, hp - dmg)
			player:SetAttribute("HP", hp)
			table.insert(log, {
				text = ("%sの攻撃！ %sは %d のダメージを受けた！"):format(def.DisplayName, name, dmg),
				fx = { kind = "hitPlayer", amount = dmg, heavy = power > 1 },
			})
		end
	end

	-- ターンの終わり：毒などのダメージと、時間で治る状態
	if hp > 0 then
		S.States.endTurn(player, log)
		hp = player:GetAttribute("HP")
		stamp(log, player)
	end

	if hp <= 0 then
		table.insert(log, ("%sは力尽きた……"):format(name))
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

function Battle.setEnemyHP(player, hp)
	if battles[player] then
		battles[player].hp = hp
	end
end

function Battle.init()
	BattleCommand.OnServerEvent:Connect(onCommand)
end

return Battle
