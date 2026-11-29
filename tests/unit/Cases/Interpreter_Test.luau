-- Lib/Interpreter（イベントコマンドの実行）の単体テスト。実際の操作は記録するだけの偽物にする
return function(t)
	local Interpreter = require(game:GetService("ReplicatedStorage").RPG.Lib.Interpreter)
	local expect = t.expect

	-- 偽の ctx：呼ばれた操作を log に記録する。choices に選ぶ番号を並べておく
	local function makeCtx(opts)
		opts = opts or {}
		local log = {}
		local flags, vars, selfFlags = {}, {}, {}
		local gold = opts.gold or 0
		local choices = opts.choices or {}
		local ctx
		ctx = {
			log = log,
			flags = flags,
			vars = vars,
			selfFlags = selfFlags,
			state = {
				flag = function(n)
					return flags[n] == true
				end,
				var = function(n)
					return vars[n] or 0
				end,
				selfFlag = function(l)
					return selfFlags[l] == true
				end,
				itemCount = function()
					return 0
				end,
				gold = function()
					return gold
				end,
				level = function()
					return 1
				end,
				questState = function()
					return "none"
				end,
				result = function()
					return nil
				end,
				full = function()
					return false
				end,
			},
			text = function(speaker, text)
				table.insert(log, "text:" .. tostring(speaker) .. ":" .. text)
			end,
			choice = function(options)
				table.insert(log, "choice:" .. #options)
				return table.remove(choices, 1) or 1
			end,
			setFlag = function(n, v)
				flags[n] = v
			end,
			setVar = function(n, v)
				vars[n] = v
			end,
			setSelfFlag = function(l, v)
				selfFlags[l] = v
			end,
			giveGold = function(n)
				gold += n
			end,
			takeGold = function(n)
				if gold < n then
					return false
				end
				gold -= n
				return true
			end,
			giveItem = function(id, n)
				table.insert(log, ("item:%s:%d"):format(id, n))
			end,
			takeItem = function(id, n)
				table.insert(log, ("take:%s:%d"):format(id, n))
				return id == "Have"
			end,
			giveExp = function(n)
				table.insert(log, "exp:" .. n)
			end,
			heal = function()
				table.insert(log, "heal")
			end,
			startQuest = function(id)
				table.insert(log, "start:" .. id)
			end,
			completeQuest = function(id)
				table.insert(log, "complete:" .. id)
			end,
			openShop = function(id)
				table.insert(log, "shop:" .. id)
			end,
			commonEvent = function(id)
				return (opts.common or {})[id]
			end,
			ending = function()
				table.insert(log, "ending")
			end,
			warp = function(target)
				table.insert(log, "warp:" .. target)
			end,
			setRespawn = function(target)
				table.insert(log, "respawn:" .. target)
			end,
			addMember = function(id)
				table.insert(log, "add:" .. id)
				return id ~= "Full"
			end,
			removeMember = function(id)
				table.insert(log, "remove:" .. id)
				return id == "Mage"
			end,
			wait = function(s)
				table.insert(log, "wait:" .. s)
			end,
			warn = function(m)
				table.insert(log, "warn:" .. m)
			end,
			aborted = function()
				return opts.aborted == true
			end,
		}
		ctx.gold = function()
			return gold
		end
		return ctx
	end

	-- コマンドは上から順に実行される
	t.test("runs commands in order", function()
		local ctx = makeCtx()
		local done = Interpreter.run({
			{ Text = "こんにちは", Speaker = "村長" },
			{ GiveExp = 5 },
			{ Heal = true },
		}, ctx)
		expect.truthy(done)
		expect.deepEqual(ctx.log, { "text:村長:こんにちは", "exp:5", "heal" })
	end)

	-- 選択肢の結果で分岐する（1番目なら Then、それ以外は Else）
	t.test("branches on the choice result", function()
		local function run(pick)
			local ctx = makeCtx({ choices = { pick } })
			Interpreter.run({
				{ Choice = { "はい", "いいえ" } },
				{ If = { { Result = 1 } }, Then = { { Text = "yes" } }, Else = { { Text = "no" } } },
			}, ctx)
			return ctx.log[#ctx.log]
		end
		expect.equal(run(1), "text:nil:yes")
		expect.equal(run(2), "text:nil:no")
	end)

	-- フラグ・変数・セルフフラグを操作できる（AddVar は足し算）
	t.test("sets flags, vars and self flags", function()
		local ctx = makeCtx()
		Interpreter.run({
			{ SetFlag = "Bridge" },
			{ SetFlag = "Gate", Value = false },
			{ SetVar = "Talks", Value = 2 },
			{ AddVar = "Talks", Value = 3 },
			{ SetSelfFlag = "A" },
		}, ctx)
		expect.equal(ctx.flags.Bridge, true)
		expect.equal(ctx.flags.Gate, false)
		expect.equal(ctx.vars.Talks, 5)
		expect.equal(ctx.selfFlags.A, true)
	end)

	-- お金が足りなければ取らず、Result = 0 になって分岐に使える
	t.test("take gold reports whether it succeeded", function()
		local function run(gold)
			local ctx = makeCtx({ gold = gold })
			Interpreter.run({
				{ TakeGold = 10 },
				{ If = { { Result = 1 } }, Then = { { Text = "paid" } }, Else = { { Text = "poor" } } },
			}, ctx)
			return ctx.log[#ctx.log], ctx.gold()
		end
		local last, left = run(15)
		expect.equal(last, "text:nil:paid")
		expect.equal(left, 5)
		last, left = run(5)
		expect.equal(last, "text:nil:poor")
		expect.equal(left, 5)
	end)

	-- アイテムをもらう: 持っていれば Result = 1、無ければ 0
	t.test("take item reports whether it succeeded", function()
		local function run(id)
			local ctx = makeCtx()
			Interpreter.run({
				{ TakeItem = id, Count = 2 },
				{ If = { { Result = 1 } }, Then = { { Text = "ok" } }, Else = { { Text = "none" } } },
			}, ctx)
			return ctx.log[#ctx.log]
		end
		expect.equal(run("Have"), "text:nil:ok")
		expect.equal(run("Nope"), "text:nil:none")
	end)

	-- コモンイベントの中身も実行される
	t.test("runs common events", function()
		local ctx = makeCtx({ common = { Inn = { { Heal = true } } } })
		Interpreter.run({ { Common = "Inn" }, { Text = "おはよう" } }, ctx)
		expect.deepEqual(ctx.log, { "heal", "text:nil:おはよう" })
	end)

	-- 自分を呼び続けるコモンイベントは、深さの上限で止まる（固まらない）
	t.test("stops recursive common events", function()
		local ctx = makeCtx({ common = { Loop = { { Common = "Loop" } } } })
		local done = Interpreter.run({ { Common = "Loop" } }, ctx)
		expect.falsy(done)
		expect.truthy(ctx.log[#ctx.log]:find("^warn:") ~= nil)
	end)

	-- 知らないコマンドがあれば、警告してそこで終える（後ろのコマンドは実行しない）
	t.test("stops at an unknown command", function()
		local ctx = makeCtx()
		local done = Interpreter.run({ { Txet = "typo" }, { Heal = true } }, ctx)
		expect.falsy(done)
		expect.equal(#ctx.log, 1)
		expect.truthy(ctx.log[1]:find("^warn:") ~= nil)
	end)

	-- 続けられないとき（プレイヤーが抜けた）は、何もせずに終える
	t.test("stops when aborted", function()
		local ctx = makeCtx({ aborted = true })
		local done = Interpreter.run({ { Heal = true } }, ctx)
		expect.falsy(done)
		expect.equal(#ctx.log, 0)
	end)

	-- その他のコマンドが、対応する操作を呼ぶ
	t.test("dispatches the remaining commands", function()
		local ctx = makeCtx()
		Interpreter.run({
			{ GiveItem = "Herb", Count = 2 },
			{ StartQuest = "Q1" },
			{ CompleteQuest = "Q1" },
			{ OpenShop = "Village" },
			{ Ending = true },
			{ Wait = 1 },
			{ Warp = "Town.Gate" },
			{ SetRespawn = "Town.Inn" },
		}, ctx)
		expect.deepEqual(ctx.log, {
			"item:Herb:2",
			"start:Q1",
			"complete:Q1",
			"shop:Village",
			"ending",
			"wait:1",
			"warp:Town.Gate",
			"respawn:Town.Inn",
		})
	end)

	-- 仲間に加える・外す。できたかどうかが Result に入る
	t.test("adds and removes members with a result", function()
		local ctx = makeCtx()
		Interpreter.run({
			{ AddMember = "Mage" },
			{ If = { { Result = 1 } }, Then = { { Text = "joined" } } },
			{ AddMember = "Full" },
			{ If = { { Result = 0 } }, Then = { { Text = "full" } } },
			{ RemoveMember = "Ghost" },
			{ If = { { Result = 0 } }, Then = { { Text = "none" } } },
		}, ctx)
		expect.deepEqual(ctx.log, {
			"add:Mage",
			"text:nil:joined",
			"add:Full",
			"text:nil:full",
			"remove:Ghost",
			"text:nil:none",
		})
	end)
end
