-- 画面の部品づくりの道具（ウィンドウ・文字・ゲージ）と共通の色・字体
local StarterGui = game:GetService("StarterGui")
local TweenService = game:GetService("TweenService")

local Kit = {}

Kit.FONT = Enum.Font.SourceSansBold
Kit.WHITE = Color3.new(1, 1, 1)
Kit.GOLD = Color3.fromRGB(255, 220, 120)

-- インスタンスを作って、プロパティを入れて、親に付ける
function Kit.make(class, props, parent)
	local o = Instance.new(class)
	for k, v in pairs(props) do
		o[k] = v
	end
	o.Parent = parent
	return o
end

-- ドラクエ風の「黒地に白枠」ウィンドウ
function Kit.window(props, parent)
	local f = Kit.make("Frame", props, parent)
	f.BackgroundColor3 = Color3.fromRGB(10, 10, 30)
	f.BackgroundTransparency = 0 -- 透けると後ろの名札などが重なって見えるので、不透明にする
	Kit.make("UICorner", { CornerRadius = UDim.new(0, 8) }, f)
	Kit.make("UIStroke", { Color = Kit.WHITE, Thickness = 3 }, f)
	Kit.make("UIPadding", {
		PaddingLeft = UDim.new(0, 12),
		PaddingRight = UDim.new(0, 12),
		PaddingTop = UDim.new(0, 8),
		PaddingBottom = UDim.new(0, 8),
	}, f)
	return f
end

-- 白い文字（左寄せ）
function Kit.text(props, parent)
	local t = Kit.make("TextLabel", {
		BackgroundTransparency = 1,
		Font = Kit.FONT,
		TextColor3 = Kit.WHITE,
		TextSize = 22,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, parent)
	for k, v in pairs(props) do
		t[k] = v
	end
	return t
end

-- ゲージ（HP・MP など）。返り値の関数に 0〜1 を渡すと、なめらかに伸び縮みする
function Kit.bar(color, props, parent)
	local bg = Kit.make("Frame", { BackgroundColor3 = Color3.fromRGB(40, 40, 40), BorderSizePixel = 0 }, parent)
	for k, v in pairs(props) do
		bg[k] = v
	end
	Kit.make("UICorner", { CornerRadius = UDim.new(0, 4) }, bg)
	local fill = Kit.make("Frame", { BackgroundColor3 = color, BorderSizePixel = 0, Size = UDim2.fromScale(1, 1) }, bg)
	Kit.make("UICorner", { CornerRadius = UDim.new(0, 4) }, fill)
	-- 長さ（0〜1）を変える。color を渡すと色も変える（HP が減ったときの黄・赤など）
	return function(ratio, newColor)
		ratio = math.clamp(ratio, 0, 1)
		TweenService:Create(fill, TweenInfo.new(0.25), { Size = UDim2.fromScale(ratio, 1) }):Play()
		if newColor then
			fill.BackgroundColor3 = newColor
		end
	end,
		fill
end

-- Roblox のチャット欄を出す／隠す（戦闘中やエンディング中は隠す）
function Kit.setChatVisible(visible)
	pcall(function()
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Chat, visible)
	end)
end

return Kit
