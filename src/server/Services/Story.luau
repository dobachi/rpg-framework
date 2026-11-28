-- シナリオの部品：エンディング（会話やクエストの受注・報告はイベント Data/Events）
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local S = require(script.Parent)
local RPG = ReplicatedStorage:WaitForChild("RPG")
local Config = require(RPG:WaitForChild("Config"))
local Remotes = RPG:WaitForChild("Remotes")
local Ending = Remotes:WaitForChild("Ending")
local EndingDone = Remotes:WaitForChild("EndingDone")

local Story = {}

-- エンディングを始める。プレイヤーは「続ける」が押されるまで動けない
function Story.startEnding(player)
	player:SetAttribute("Cleared", true)
	player:SetAttribute("InEnding", true)
	S.PlayerData.setFrozen(player, true)
	Ending:FireClient(player, {
		level = player:GetAttribute("Level"),
		kills = player:GetAttribute("Kills"),
		gold = player:GetAttribute("Gold"),
	})
	-- 押されないまま放置されても、いずれ動けるようにする
	task.delay(Config.Ending.StartDelay + Config.Ending.Timeout, function()
		if player.Parent and player:GetAttribute("InEnding") then
			player:SetAttribute("InEnding", false)
			S.PlayerData.setFrozen(player, false)
		end
	end)
end

-- エンディングを取り消して、動けるようにする（デバッグでフェーズを切り替えたときなど）
function Story.cancelEnding(player)
	if player:GetAttribute("InEnding") then
		player:SetAttribute("InEnding", false)
		S.PlayerData.setFrozen(player, false)
	end
end

function Story.init()
	-- 「続ける」が押された
	EndingDone.OnServerEvent:Connect(Story.cancelEnding)
end

return Story
