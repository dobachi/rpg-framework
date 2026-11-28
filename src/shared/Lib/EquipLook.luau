-- 装備の見た目（データの Look から 3D のモデルを作る）。キャラに付けるのにも、メニューの絵にも使う
--   { Kind = "sword", Color = Color3, Length = 3 }   剣: 握り・つば・刃。刃は Handle の -Z 方向に伸びる
--   { Kind = "shield", Color = Color3, Size = 1.8 }  盾: 丸い板と、真ん中の飾り。面は Handle の -X 方向を向く
local EquipLook = {}

local function part(model, name, props)
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = false
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false -- 敵に触れても戦闘のきっかけにならないように
	p.Massless = true
	p.CastShadow = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	for k, v in pairs(props) do
		p[k] = v
	end
	p.Parent = model
	return p
end

-- 部品同士をつなぐ（Handle を動かすと全体が動く）
local function weld(a, b)
	local w = Instance.new("WeldConstraint")
	w.Part0 = a
	w.Part1 = b
	w.Parent = a
end

-- 見た目のモデルを作る。作れなければ nil
function EquipLook.build(look): Model?
	if typeof(look) ~= "table" then
		return nil
	end
	local m = Instance.new("Model")
	local color = look.Color or Color3.fromRGB(200, 200, 210)
	if look.Kind == "sword" then
		local len = look.Length or 3
		local handle = part(m, "Handle", {
			Size = Vector3.new(0.25, 0.25, 0.8),
			CFrame = CFrame.new(),
			Color = Color3.fromRGB(90, 60, 35),
			Material = Enum.Material.Wood,
		})
		local guard = part(m, "Guard", {
			Size = Vector3.new(1, 0.18, 0.18),
			CFrame = CFrame.new(0, 0, -0.45),
			Color = Color3.fromRGB(210, 180, 90),
			Material = Enum.Material.Metal,
		})
		local blade = part(m, "Blade", {
			Size = Vector3.new(0.3, 0.08, len),
			CFrame = CFrame.new(0, 0, -0.55 - len / 2),
			Color = color,
			Material = Enum.Material.Metal,
			Reflectance = 0.15,
		})
		weld(handle, guard)
		weld(handle, blade)
		m.PrimaryPart = handle
	elseif look.Kind == "shield" then
		local size = look.Size or 1.8
		local handle = part(m, "Handle", {
			Shape = Enum.PartType.Cylinder, -- 円柱の軸が X 方向 = 面が ±X を向く
			Size = Vector3.new(0.2, size, size),
			CFrame = CFrame.new(),
			Color = color,
			Material = Enum.Material.Wood,
		})
		local boss = part(m, "Boss", {
			Shape = Enum.PartType.Ball,
			Size = Vector3.new(0.45, 0.45, 0.45),
			CFrame = CFrame.new(-0.12, 0, 0),
			Color = Color3.fromRGB(200, 200, 210),
			Material = Enum.Material.Metal,
		})
		weld(handle, boss)
		m.PrimaryPart = handle
	else
		m:Destroy()
		return nil
	end
	return m
end

-- メニューの絵: 見た目のモデルを映した ViewportFrame を作る（作れなければ空の枠）
function EquipLook.viewport(look, size: UDim2): ViewportFrame
	local vf = Instance.new("ViewportFrame")
	vf.Name = "Icon"
	vf.Size = size
	vf.BackgroundColor3 = Color3.fromRGB(30, 30, 60)
	vf.BackgroundTransparency = 0
	vf.Ambient = Color3.fromRGB(200, 200, 200)
	vf.LightColor = Color3.fromRGB(255, 255, 255)
	vf.LightDirection = Vector3.new(-1, -1, -1)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = vf
	local m = EquipLook.build(look)
	if not m then
		return vf
	end
	for _, p in ipairs(m:GetDescendants()) do
		if p:IsA("BasePart") then
			p.Anchored = true
		end
	end
	-- 剣は斜めに立てて、盾は正面から映す
	if look.Kind == "sword" then
		m:PivotTo(CFrame.Angles(math.rad(-90), 0, math.rad(45)))
	else
		m:PivotTo(CFrame.Angles(0, math.rad(-90), 0))
	end
	m.Parent = vf
	local cf, ext = m:GetBoundingBox()
	local radius = ext.Magnitude / 2
	local cam = Instance.new("Camera")
	cam.FieldOfView = 40
	cam.CFrame = CFrame.lookAt(cf.Position + Vector3.new(0, 0, radius / math.tan(math.rad(20)) + 0.2), cf.Position)
	cam.Parent = vf
	vf.CurrentCamera = cam
	return vf
end

return EquipLook
