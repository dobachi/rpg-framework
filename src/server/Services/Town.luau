-- 村の施設の部品：道具屋（お店の画面と買い物）。話しかけたときの会話や宿屋はイベント（Data/Events）
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local S = require(script.Parent)
local RPG = ReplicatedStorage:WaitForChild("RPG")
local Config = require(RPG:WaitForChild("Config"))
local Shops = require(RPG:WaitForChild("Data"):WaitForChild("Shops"))
local Remotes = RPG:WaitForChild("Remotes")
local ShopOpen = Remotes:WaitForChild("ShopOpen")
local ShopBuy = Remotes:WaitForChild("ShopBuy")
local Notice = Remotes:WaitForChild("Notice")

local Town = {}
-- いま開いているお店 [player] = { keeper = 店の人, items = { [Id] = true } }
local openShops = {}

-- "Village.Shopkeeper" のような道筋から、workspace の中の物を探す
local function findPath(path)
	local node = workspace
	for _, name in ipairs(string.split(path, ".")) do
		node = node and node:FindFirstChild(name)
	end
	return node
end

local function isNear(player, npcModel)
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	return root ~= nil and (root.Position - npcModel:GetPivot().Position).Magnitude <= Config.ShopRange
end

-- お店の画面を開く（イベントの { OpenShop = "Id" } から呼ぶ）
function Town.openShop(player, shopId)
	local shop = Shops[shopId]
	if not shop then
		warn(("[Town] 知らないお店 %s"):format(tostring(shopId)))
		return
	end
	if S.Battle.isInBattle(player) then
		return
	end
	local keeper = findPath(shop.Keeper)
	if not keeper then
		warn(("[Town] お店 %s の店の人 %s が見つからない"):format(shopId, tostring(shop.Keeper)))
		return
	end
	local list, allowed = {}, {}
	for _, id in ipairs(shop.Items) do
		allowed[id] = true
		local item = S.PlayerData.itemsById[id]
		if item then
			table.insert(
				list,
				{ Id = item.Id, Name = item.Name, Price = item.Price, Kind = item.Kind, Desc = item.Desc }
			)
		end
	end
	openShops[player] = { keeper = keeper, items = allowed }
	ShopOpen:FireClient(player, list, keeper, shop.Name or "お店")
end

-- 買う。クライアントから来た Id は信用せず、ここで全部確かめる
local function onBuy(player, itemId)
	if S.Battle.isInBattle(player) or typeof(itemId) ~= "string" then
		return
	end
	local shop = openShops[player]
	local item = S.PlayerData.itemsById[itemId]
	if not shop or not item or not shop.items[itemId] then
		return -- お店を開いていない・その店に無い品
	end
	if not isNear(player, shop.keeper) then
		Notice:FireClient(player, "店から離れすぎている。")
		return
	end
	local gold = player:GetAttribute("Gold")

	if item.Kind == "herb" and player:GetAttribute("Herbs") >= Config.MaxHerbs then
		Notice:FireClient(player, ("薬草は %d 個までしか持てない。"):format(Config.MaxHerbs))
		return
	end
	if
		item.Kind == "weapon" and player:GetAttribute("Weapon") == item.Id
		or item.Kind == "shield" and player:GetAttribute("Shield") == item.Id
	then
		Notice:FireClient(player, ("%sはもう装備している。"):format(item.Name))
		return
	end
	if gold < item.Price then
		Notice:FireClient(player, "お金が足りない！")
		return
	end

	S.PlayerData.setGold(player, gold - item.Price)
	if item.Kind == "herb" then
		player:SetAttribute("Herbs", player:GetAttribute("Herbs") + 1)
		Notice:FireClient(player, "薬草を買った。")
	elseif item.Kind == "weapon" then
		player:SetAttribute("Weapon", item.Id)
		player:SetAttribute("EquipAtk", item.Atk)
		Notice:FireClient(player, ("%sを装備した！"):format(item.Name))
	elseif item.Kind == "shield" then
		player:SetAttribute("Shield", item.Id)
		player:SetAttribute("EquipDef", item.Def)
		Notice:FireClient(player, ("%sを装備した！"):format(item.Name))
	end
end

function Town.init()
	ShopBuy.OnServerEvent:Connect(onBuy)
	game:GetService("Players").PlayerRemoving:Connect(function(player)
		openShops[player] = nil
	end)
end

return Town
