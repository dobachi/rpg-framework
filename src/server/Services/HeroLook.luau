-- 主人公の見た目（docs/PLAN.md の V1a）: ちびキャラの体型（Config.Chibi）と、主人公の装飾品（Data/Actors の Look.Outfit）。
-- Config.HeroOwnAvatar が true なら、プレイヤー自身のアバターの服・髪のまま体型と装飾品だけ変える。
-- false（初め）なら、服の色・顔も Look から作る（RPG の主人公の見た目にそろえる）
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local S = require(script.Parent)
local RPG = ReplicatedStorage:WaitForChild("RPG")
local Config = require(RPG:WaitForChild("Config"))
local Lib = RPG:WaitForChild("Lib")
local DB = require(Lib:WaitForChild("GameDB"))
local Outfit = require(Lib:WaitForChild("Outfit"))

local HeroLook = {}

local function describe(hum)
	local look = (DB.actor and DB.actor.Look) or {}
	local desc
	if Config.HeroOwnAvatar then
		local ok, d = pcall(function()
			return hum:GetAppliedDescription()
		end)
		desc = ok and d or Instance.new("HumanoidDescription")
	else
		desc = Instance.new("HumanoidDescription")
		local skin = look.Skin or Color3.fromRGB(240, 200, 160)
		local shirt = look.Shirt or Color3.fromRGB(50, 90, 170)
		local pants = look.Pants or Color3.fromRGB(70, 50, 35)
		desc.HeadColor = skin
		desc.TorsoColor = shirt
		desc.LeftArmColor, desc.RightArmColor = shirt, shirt
		desc.LeftLegColor, desc.RightLegColor = pants, pants
		desc.Face = look.Face or 144075659
	end
	local chibi = Config.Chibi
	if chibi then
		desc.HeadScale = chibi.Head or 1
		desc.HeightScale = chibi.Height or 1
		desc.WidthScale = chibi.Width or 1
		desc.DepthScale = chibi.Depth or 1
	end
	return desc, look
end

-- その人の主人公に見た目を当てる
function HeroLook.apply(player)
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not hum then
		return false
	end
	local desc, look = describe(hum)
	local ok, err = pcall(function()
		hum:ApplyDescription(desc)
	end)
	if not ok then
		warn("[HeroLook] " .. tostring(err))
	end
	if player.Character ~= char then
		return false
	end
	Outfit.apply(char, look.Outfit)
	char:SetAttribute("HeroLook", true)
	-- 体の部品が作りなおされることがあるので、武器と盾の見た目を付けなおす
	if S.EquipLooks and S.EquipLooks.refreshPlayer then
		S.EquipLooks.refreshPlayer(player)
	end
	return true
end

local function setup(player)
	player.CharacterAdded:Connect(function(char)
		char:WaitForChild("HumanoidRootPart", 10)
		task.wait(0.3)
		HeroLook.apply(player)
	end)
	if player.Character then
		task.spawn(HeroLook.apply, player)
	end
end

function HeroLook.init()
	Players.PlayerAdded:Connect(setup)
	for _, p in ipairs(Players:GetPlayers()) do
		setup(p)
	end
end

return HeroLook
