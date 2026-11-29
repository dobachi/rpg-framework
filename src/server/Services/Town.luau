-- 村の施設の部品：道具屋（お店の画面と買い物）。話しかけたときの会話や宿屋はイベント（Data/Events）
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local S = require(script.Parent)
local RPG = ReplicatedStorage:WaitForChild("RPG")
local Config = require(RPG:WaitForChild("Config"))
local DB = require(RPG:WaitForChild("Lib"):WaitForChild("GameDB"))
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
		local kind, def = DB.find(id)
		if kind then
			allowed[id] = true
			table.insert(list, { Id = id, Name = def.Name, Price = def.Price or 0, Kind = kind, Desc = def.Desc or "" })
		else
			warn(("[Town] お店 %s の品 %s がデータベースに無い"):format(shopId, tostring(id)))
		end
	end
	openShops[player] = { keeper = keeper, items = allowed }
	ShopOpen:FireClient(player, list, keeper, shop.Name or "お店")
end

-- 買う。クライアントから来た Id は信用せず、ここで全部確かめる
-- 道具は持ち物に入る（上限まで）。武器・防具は持ち物に入り、そのまま装備する（前の装備は持ち物に残る）
local function onBuy(player, itemId)
	if S.Battle.isInBattle(player) or typeof(itemId) ~= "string" then
		return
	end
	local shop = openShops[player]
	local kind, def = DB.find(itemId)
	if not shop or not kind or not shop.items[itemId] then
		return -- お店を開いていない・その店に無い品
	end
	if not isNear(player, shop.keeper) then
		Notice:FireClient(player, "店から離れすぎている。")
		return
	end
	local gold = player:GetAttribute("Gold")
	local max = DB.maxOf(itemId)
	if S.PlayerData.itemCount(player, itemId) >= max then
		if kind == "item" then
			Notice:FireClient(player, ("%sは %d 個までしか持てない。"):format(def.Name, max))
		else
			Notice:FireClient(player, ("%sはもう持っている。"):format(def.Name))
		end
		return
	end
	if gold < (def.Price or 0) then
		Notice:FireClient(player, "お金が足りない！")
		return
	end
	S.PlayerData.setGold(player, gold - (def.Price or 0))
	S.PlayerData.addItem(player, itemId, 1)
	if kind == "item" then
		Notice:FireClient(player, ("%sを買った。"):format(def.Name))
	else
		S.PlayerData.equip(player, kind == "weapon" and "Weapon" or "Armor", itemId)
		Notice:FireClient(player, ("%sを装備した！"):format(def.Name))
	end
end

-- 開いているお店を閉じたことにする（買えなくなる）
function Town.closeShop(player)
	openShops[player] = nil
end

function Town.init()
	ShopBuy.OnServerEvent:Connect(onBuy)
	game:GetService("Players").PlayerRemoving:Connect(function(player)
		openShops[player] = nil
	end)
end

return Town
