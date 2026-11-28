-- 道具屋の画面。品物を押すとサーバーに「買う」を送る（お金や在庫の判定はサーバー）
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local U = require(script.Parent)
local Remotes = ReplicatedStorage:WaitForChild("RPG"):WaitForChild("Remotes")
local ShopOpen = Remotes:WaitForChild("ShopOpen")
local ShopBuy = Remotes:WaitForChild("ShopBuy")
local player = Players.LocalPlayer

local Shop = {}
Shop.frame = nil :: any -- 道具屋のウィンドウ（init で作る）
local title, list

function Shop.close()
	if Shop.frame then
		Shop.frame.Visible = false
	end
end

local keeper = nil -- いま開いているお店の人（離れたら閉じる）
local shopName = "お店" -- 見出し（Data/Shops の Name）

local function refreshTitle()
	title.Text = ("%s　　所持金 %dG"):format(shopName, player:GetAttribute("Gold") or 0)
end

local function open(items, shopKeeper, name)
	keeper = shopKeeper
	shopName = name or "お店"
	local Kit = U.Kit
	for _, c in ipairs(list:GetChildren()) do
		if c:IsA("TextButton") then
			c:Destroy()
		end
	end
	for i, item in ipairs(items) do
		local row = Kit.make("TextButton", {
			LayoutOrder = i,
			Size = UDim2.new(1, 0, 0, 52),
			BackgroundColor3 = Color3.fromRGB(35, 35, 70),
			AutoButtonColor = true,
			Text = "",
		}, list)
		Kit.make("UICorner", { CornerRadius = UDim.new(0, 6) }, row)
		Kit.text(
			{ Size = UDim2.new(0.6, 0, 0, 26), Position = UDim2.fromOffset(10, 2), Text = item.Name, TextSize = 22 },
			row
		)
		Kit.text({
			Size = UDim2.new(0.6, 0, 0, 20),
			Position = UDim2.fromOffset(10, 28),
			Text = item.Desc,
			TextSize = 16,
			TextColor3 = Color3.fromRGB(190, 190, 220),
		}, row)
		Kit.text({
			Size = UDim2.fromScale(0.35, 1),
			Position = UDim2.fromScale(0.62, 0),
			Text = item.Price .. " G",
			TextSize = 22,
			TextXAlignment = Enum.TextXAlignment.Right,
			TextColor3 = Kit.GOLD,
		}, row)
		row.Activated:Connect(function()
			ShopBuy:FireServer(item.Id)
		end)
	end
	refreshTitle()
	Shop.frame.Visible = true
end

function Shop.init()
	local Kit = U.Kit
	local win = Kit.window({
		Name = "Shop",
		Size = UDim2.fromOffset(420, 300),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -16),
		Visible = false,
		ZIndex = 15,
	}, U.Screen.gui)
	Shop.frame = win
	title = Kit.text({ Size = UDim2.new(1, -40, 0, 30), TextSize = 24, Text = "お店" }, win)
	local closeBtn = Kit.make("TextButton", {
		Size = UDim2.fromOffset(32, 30),
		Position = UDim2.new(1, -32, 0, 0),
		BackgroundTransparency = 1,
		Font = Kit.FONT,
		TextSize = 26,
		TextColor3 = Kit.WHITE,
		Text = "×",
	}, win)
	list = Kit.make(
		"Frame",
		{ Size = UDim2.new(1, 0, 1, -38), Position = UDim2.fromOffset(0, 38), BackgroundTransparency = 1 },
		win
	)
	Kit.make("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, list)
	closeBtn.Activated:Connect(Shop.close)
	player:GetAttributeChangedSignal("Gold"):Connect(refreshTitle)
	ShopOpen.OnClientEvent:Connect(open)

	-- 店から離れたら自動で閉じる
	task.spawn(function()
		while true do
			task.wait(0.5)
			if win.Visible and keeper and keeper.Parent then
				local char = player.Character
				local root = char and char:FindFirstChild("HumanoidRootPart")
				if not root or (root.Position - keeper:GetPivot().Position).Magnitude > 16 then
					Shop.close()
				end
			end
		end
	end)
end

return Shop
