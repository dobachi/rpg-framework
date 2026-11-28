-- シナリオ検証の共通部品（Server 側）。各検証モジュールは function(H) を返し、H を使って判定する。
--   H.check(id, cond, info)   … PASS / FAIL を記録する
--   H.hook(action, ...)       … サーバーのテスト用フック（ServerStorage.RPGTest）を呼ぶ
--   H.client(action, ...)     … クライアントの検証係（ClientAgent）に頼んで、結果を受け取る
--   H.player                  … 検証に使うプレイヤー（テストプレイの1人目）
-- Studio のテストプレイでだけ使う。公開したゲームでは ServerStorage はプレイヤーに届かない
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local Harness = {}

-- クライアントの検証係を、プレイヤーに一度だけ配る
local function ensureAgent(player)
	local bridge = ReplicatedStorage:FindFirstChild("TestBridge")
	if not bridge then
		bridge = Instance.new("RemoteFunction")
		bridge.Name = "TestBridge"
		-- 検証係からの「準備できた」を受け取る（クライアントが変えた属性はサーバーに届かないため）
		bridge.OnServerInvoke = function(p, message)
			if message == "ready" then
				p:SetAttribute("TestAgentReady", true)
			end
			return true
		end
		bridge.Parent = ReplicatedStorage
	end
	local pg = player:WaitForChild("PlayerGui")
	if not pg:FindFirstChild("TestAgent") then
		local holder = Instance.new("ScreenGui")
		holder.Name = "TestAgent"
		holder.ResetOnSpawn = false
		local agent = script.Parent.ClientAgent:Clone()
		agent.Parent = holder
		holder.Parent = pg
		-- 検証係が準備できるまで待つ
		local t = os.clock()
		while not player:GetAttribute("TestAgentReady") and os.clock() - t < 10 do
			task.wait(0.1)
		end
	end
	return bridge
end

function Harness.new(suiteName)
	local player = Players:GetPlayers()[1]
	assert(player, "テストプレイ中のプレイヤーがいない")
	local t0 = os.clock()
	while not player:GetAttribute("DataLoaded") and os.clock() - t0 < 15 do
		task.wait(0.2)
	end
	local H = { player = player, results = {}, suite = suiteName }
	local hook = ServerStorage:WaitForChild("RPGTest", 10)
	local bridge = ensureAgent(player)

	function H.check(id, cond, info)
		table.insert(H.results, {
			ok = cond and true or false,
			text = ("%s %s%s"):format(suiteName, id, info and (" " .. tostring(info)) or ""),
		})
	end
	function H.hook(action, ...)
		return hook:Invoke(action, player, ...)
	end
	function H.client(action, ...)
		return bridge:InvokeClient(player, action, ...)
	end
	-- 会話窓は自動で送る（選択肢は1番目）。手で調べる検証は H.client("dialogAuto", false) にする
	H.client("dialogAuto", true)

	-- セーブデータを消して、はじめの状態に戻す
	function H.reset()
		H.hook("wipe")
		H.hook("reload")
		player:SetAttribute("TestCmd", "")
	end
	function H.waitBattleEnd(timeout)
		local t = os.clock()
		while player:GetAttribute("InBattle") and os.clock() - t < (timeout or 10) do
			task.wait(0.2)
		end
		return not player:GetAttribute("InBattle")
	end
	return H
end

return Harness
