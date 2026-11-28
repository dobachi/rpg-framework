-- マップづくりの道具（どのゲームでも使える部品）: 部品・名札・看板の文字・話しかけられる村人。
-- ゲームのマップ（ServerScriptService.Map）がこれを使って組み立てる
local MapKit = {}

function MapKit.part(parent, name, props)
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	for k, v in pairs(props) do
		p[k] = v
	end
	p.Parent = parent
	return p
end

function MapKit.new(class, props, parent)
	local o = Instance.new(class)
	for k, v in pairs(props) do
		o[k] = v
	end
	o.Parent = parent
	return o
end

-- 頭の上に出る名札。
-- 敵の名札は大きさをスタッド単位にして、遠いほど小さく見えるようにする。
-- また建物や木の後ろでは隠れるようにする（AlwaysOnTop にすると、遠くの敵の名前が画面に重なって見える）
function MapKit.nameTag(adornee, label, opts)
	local bb = MapKit.new("BillboardGui", {
		Size = opts.size or UDim2.fromScale(6, 1.5),
		StudsOffset = Vector3.new(0, opts.offset or 3.5, 0),
		MaxDistance = opts.maxDistance or 60,
		AlwaysOnTop = opts.onTop == true,
		LightInfluence = 0,
	}, adornee)
	local t = MapKit.new("TextLabel", {
		Size = UDim2.fromScale(1, 1),
		Font = Enum.Font.SourceSansBold,
		Text = label,
		TextColor3 = opts.color or Color3.new(1, 1, 1),
	}, bb)
	if opts.plate then
		-- NPC 用：黒い札に文字
		t.BackgroundColor3 = Color3.fromRGB(15, 15, 35)
		t.BackgroundTransparency = 0.25
		t.TextSize = 20
		MapKit.new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, t)
	else
		-- 敵用：縁取りの白文字
		t.BackgroundTransparency = 1
		t.TextScaled = true
		t.TextStrokeTransparency = 0
	end
	return bb
end

-- 板に文字を貼る（看板）
function MapKit.signText(board, face, text, color, sizing)
	local sg = MapKit.new("SurfaceGui", {
		Face = face,
		PixelsPerStud = 50,
		LightInfluence = 0,
		SizingMode = sizing or Enum.SurfaceGuiSizingMode.PixelsPerStud,
		CanvasSize = Vector2.new(800, 600),
	}, board)
	local t = MapKit.new("TextLabel", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Font = Enum.Font.SourceSansBold,
		Text = text,
		TextColor3 = color,
		TextScaled = true,
	}, sg)
	return t
end

-- 話しかけられる村人。pos は足元の中心。Torso に名札と ProximityPrompt（名前は "Prompt"）。
-- colors = { Shirt, Skin, Pants }（省くと既定の色）
local DEFAULT_SKIN = Color3.fromRGB(240, 200, 160)
local DEFAULT_PANTS = Color3.fromRGB(60, 50, 40)
function MapKit.npc(parent, name, pos, role, label, actionText, colors)
	local part, new, nameTag = MapKit.part, MapKit.new, MapKit.nameTag
	local shirt = colors.Shirt
	local skin = colors.Skin or DEFAULT_SKIN
	local pants = colors.Pants or DEFAULT_PANTS
	local m = Instance.new("Model")
	m.Name = name
	m:SetAttribute("Role", role)
	local function at(dx, dy)
		return Vector3.new(pos.X + dx, pos.Y + dy, pos.Z)
	end
	local torso = part(m, "Torso", { Size = Vector3.new(2, 2, 1), Position = at(0, 3.4), Color = shirt })
	part(m, "Head", { Size = Vector3.new(1.2, 1.2, 1.2), Position = at(0, 5), Color = skin })
	part(m, "LegL", { Size = Vector3.new(0.9, 2, 1), Position = at(-0.5, 1.4), Color = pants })
	part(m, "LegR", { Size = Vector3.new(0.9, 2, 1), Position = at(0.5, 1.4), Color = pants })
	part(m, "ArmL", { Size = Vector3.new(0.8, 2, 1), Position = at(-1.4, 3.4), Color = skin })
	part(m, "ArmR", { Size = Vector3.new(0.8, 2, 1), Position = at(1.4, 3.4), Color = skin })
	nameTag(torso, label, {
		size = UDim2.fromOffset(110, 30),
		offset = 3.4,
		maxDistance = 60,
		onTop = false,
		color = Color3.fromRGB(255, 235, 150),
		plate = true,
	})
	new("ProximityPrompt", {
		Name = "Prompt",
		ActionText = actionText,
		ObjectText = label,
		MaxActivationDistance = 12,
		HoldDuration = 0,
		RequiresLineOfSight = false,
	}, torso)
	m.PrimaryPart = torso
	m.Parent = parent
	return m
end

return MapKit
