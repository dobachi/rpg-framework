-- 地域の部品。プレイヤーがいる地域を属性 Area に入れる（クライアントが名前を出す）。
-- 移動（Warp）と、全滅したときに戻る場所（Respawn。宿屋などで決める。セーブする）
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local S = require(script.Parent)

local RPG = ReplicatedStorage:WaitForChild("RPG")
local Config = require(RPG:WaitForChild("Config"))
local AreaCalc = require(RPG:WaitForChild("Lib"):WaitForChild("AreaCalc"))
local Data = RPG:WaitForChild("Data")
local AreaDefs = Data:FindFirstChild("Areas") and require(Data.Areas) or {}

local Areas = {}

local FADE = 0.35 -- 移動のとき、画面を暗くする時間（秒）

-- 行き先の位置（"Id" / "Id.地点"）
function Areas.resolve(target)
	return AreaCalc.resolve(AreaDefs, target)
end

-- 移動する。画面を暗くしてから移し、明るくする。行き先が分からなければ false
function Areas.warp(player, target)
	local pos = Areas.resolve(target)
	local char = player.Character
	if not pos or not char then
		warn(("[Areas] 行き先 %s が分からない"):format(tostring(target)))
		return false
	end
	player:SetAttribute("Warping", true) -- クライアントが画面を暗くする
	task.wait(FADE)
	char:PivotTo(CFrame.new(pos))
	Areas.update(player)
	if S.Followers then
		S.Followers.snap(player) -- 仲間も後ろへ
	end
	task.wait(0.1)
	player:SetAttribute("Warping", false)
	return true
end

-- 全滅したときに戻る場所を決める（"Id" / "Id.地点"。"" で最初のスポーン地点）
function Areas.setRespawn(player, target)
	if target == "" or Areas.resolve(target) then
		player:SetAttribute("Respawn", target)
		return true
	end
	warn(("[Areas] 戻る場所 %s が分からない"):format(tostring(target)))
	return false
end

-- 全滅したときに戻る位置（決めていなければ Config.DefaultRespawn、それも無ければスポーン地点）
function Areas.respawnCFrame(player)
	local target = player:GetAttribute("Respawn") or ""
	if target == "" then
		target = Config.DefaultRespawn or ""
	end
	local pos = Areas.resolve(target)
	if pos then
		return CFrame.new(pos)
	end
	local spawn = workspace:FindFirstChildOfClass("SpawnLocation")
	return spawn and (spawn.CFrame + Vector3.new(0, 4, 0)) or CFrame.new(0, 10, 0)
end

-- いまいる地域を属性 Area に入れる（どこでもなければ ""）
function Areas.update(player)
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if root then
		local a = AreaCalc.find(AreaDefs, root.Position)
		local id = a and a.Id or ""
		if player:GetAttribute("Area") ~= id then
			player:SetAttribute("AreaName", a and a.Name or "")
			player:SetAttribute("Area", id)
		end
	end
end

function Areas.init()
	task.spawn(function()
		while true do
			task.wait(Config.Event and Config.Event.CheckInterval or 0.25)
			for _, p in ipairs(Players:GetPlayers()) do
				Areas.update(p)
			end
		end
	end)
end

return Areas
