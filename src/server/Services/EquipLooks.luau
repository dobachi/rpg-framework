-- 装備の見た目をキャラに付ける部品。武器は右手、防具は左腕。
-- 装備を替えたとき・キャラクターが作り直されたときに付けなおす（サーバーで付けるので、ほかの人にも見える）
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local S = require(script.Parent)
local EquipLook = require(ReplicatedStorage:WaitForChild("RPG"):WaitForChild("Lib"):WaitForChild("EquipLook"))

local EquipLooks = {}

-- 付ける場所（R15 と R6 の両方の体に対応）
local MOUNTS = {
	Weapon = { "RightHand", "Right Arm" },
	Armor = { "LeftLowerArm", "Left Arm" },
}

local function findMount(char, slot)
	for _, name in ipairs(MOUNTS[slot]) do
		local p = char:FindFirstChild(name)
		if p and p:IsA("BasePart") then
			return p
		end
	end
	return nil
end

-- その枠の見た目を付けなおす
function EquipLooks.refresh(player, slot)
	local char = player.Character
	if not char then
		return
	end
	local old = char:FindFirstChild("Equip_" .. slot)
	if old then
		old:Destroy()
	end
	local id = player:GetAttribute(slot) or ""
	local _, def = S.PlayerData.db.find(id)
	local mount = findMount(char, slot)
	local m = def and EquipLook.build(def.Look)
	if not m or not mount then
		return
	end
	m.Name = "Equip_" .. slot
	m:SetAttribute("ItemId", id)
	local handle = m.PrimaryPart
	if slot == "Weapon" then
		-- 手の下の端で握り、刃は前に向ける
		m:PivotTo(mount.CFrame * CFrame.new(0, -mount.Size.Y / 2, -0.1))
	else
		-- 腕の外側（左）に、面を外に向けて付ける
		m:PivotTo(mount.CFrame * CFrame.new(-mount.Size.X / 2 - 0.12, 0, 0))
	end
	local w = Instance.new("WeldConstraint")
	w.Name = "Mount"
	w.Part0 = mount
	w.Part1 = handle
	w.Parent = handle
	m.Parent = char
end

local function refreshAll(player)
	EquipLooks.refresh(player, "Weapon")
	EquipLooks.refresh(player, "Armor")
end

local function setup(player)
	player:GetAttributeChangedSignal("Weapon"):Connect(function()
		EquipLooks.refresh(player, "Weapon")
	end)
	player:GetAttributeChangedSignal("Armor"):Connect(function()
		EquipLooks.refresh(player, "Armor")
	end)
	player.CharacterAdded:Connect(function(char)
		-- 体の部品がそろうのを待ってから付ける
		char:WaitForChild("HumanoidRootPart", 10)
		task.wait(0.5)
		refreshAll(player)
	end)
	if player.Character then
		task.spawn(refreshAll, player)
	end
end

-- 武器と盾の見た目を両方付けなおす（主人公の見た目を変えた後など）
function EquipLooks.refreshPlayer(player)
	refreshAll(player)
end

function EquipLooks.init()
	Players.PlayerAdded:Connect(setup)
	for _, p in ipairs(Players:GetPlayers()) do
		setup(p)
	end
end

return EquipLooks
