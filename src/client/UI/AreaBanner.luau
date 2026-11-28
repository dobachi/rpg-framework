-- 地域の名前（入ったときに画面の中ほどに少しの間出る）と、移動（Warp）のときの暗転
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

local U = require(script.Parent)
local player = Players.LocalPlayer

local AreaBanner = {}
AreaBanner.frame = nil :: any

local seq = 0
local label, fade

local function show(name)
	seq += 1
	local my = seq
	local win = AreaBanner.frame
	label.Text = name
	win.Visible = true
	win.BackgroundTransparency = 0.2
	label.TextTransparency = 0
	task.delay(2.2, function()
		if seq ~= my then
			return
		end
		TweenService:Create(win, TweenInfo.new(0.8), { BackgroundTransparency = 1 }):Play()
		local t = TweenService:Create(label, TweenInfo.new(0.8), { TextTransparency = 1 })
		t:Play()
		t.Completed:Wait()
		if seq == my then
			win.Visible = false
		end
	end)
end

function AreaBanner.init()
	local Kit = U.Kit
	local gui = U.Screen.gui
	local win = Kit.make("Frame", {
		Name = "AreaBanner",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.3),
		Size = UDim2.fromOffset(300, 52),
		BackgroundColor3 = Color3.fromRGB(10, 10, 30),
		BackgroundTransparency = 0.2,
		Visible = false,
		ZIndex = 20,
	}, gui)
	Kit.make("UICorner", { CornerRadius = UDim.new(0, 8) }, win)
	AreaBanner.frame = win
	label = Kit.text({
		Size = UDim2.fromScale(1, 1),
		TextSize = 28,
		TextXAlignment = Enum.TextXAlignment.Center,
		Text = "",
		ZIndex = 21,
	}, win)
	-- 移動のときに画面を暗くする板
	fade = Kit.make("Frame", {
		Name = "WarpFade",
		Size = UDim2.new(1, 600, 1, 600),
		Position = UDim2.fromOffset(-300, -300),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 90,
	}, gui)

	local lastArea = player:GetAttribute("Area")
	player:GetAttributeChangedSignal("Area"):Connect(function()
		local id = player:GetAttribute("Area")
		local name = player:GetAttribute("AreaName")
		-- 戦闘中は出さない。地域の外（""）に出たときも出さない
		if id ~= lastArea and id ~= "" and name and name ~= "" and not player:GetAttribute("InBattle") then
			U.Screen.countFx("areaBanner")
			show(name)
		end
		lastArea = id
	end)
	-- 戦闘が始まったら地域の名前はすぐ消す（戦闘の画面に重なるので）
	player:GetAttributeChangedSignal("InBattle"):Connect(function()
		if player:GetAttribute("InBattle") then
			seq += 1
			win.Visible = false
		end
	end)
	player:GetAttributeChangedSignal("Warping"):Connect(function()
		if player:GetAttribute("Warping") then
			fade.Visible = true
			TweenService:Create(fade, TweenInfo.new(0.3), { BackgroundTransparency = 0 }):Play()
		else
			local t = TweenService:Create(fade, TweenInfo.new(0.4), { BackgroundTransparency = 1 })
			t:Play()
			t.Completed:Connect(function()
				if not player:GetAttribute("Warping") then
					fade.Visible = false
				end
			end)
		end
	end)
end

return AreaBanner
