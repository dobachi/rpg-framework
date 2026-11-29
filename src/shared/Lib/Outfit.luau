-- 装飾品（RPG らしい見た目）を部品の組み合わせで作り、キャラ（R15）の体に溶接して付ける。
-- 外部の品は使わない（docs/PLAN.md の V1a）。大きさは付ける体の部品の大きさに合わせる（ちびキャラの大きな頭にも合う）
--
-- 書き方（Data/Actors の Look.Outfit）: { { Kind = "Hair", Color = Color3 }, { Kind = "Cape", Color = Color3 }, … }
--   Hair 髪 / Headband はちまき / PointyHat とんがり帽子 / Helmet 兜 / Mitre 僧帽 /
--   Cape マント / Shoulders 肩当て / Belt ベルト / Robe ローブの裾
--   Color（主の色）と Color2（飾りの色）は省くと決まった色
local Outfit = {}

local FOLDER = "RPGOutfit"

local function part(parent, name, size, color, shape)
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.Color = color
	p.Material = Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if shape then
		p.Shape = shape
	end
	p.Anchored = false
	p.Massless = true
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.Parent = parent
	return p
end

-- 体の部品 body の位置から offset（body の向きで）ずらして置き、溶接する
local function attach(p, body, offset)
	p.CFrame = body.CFrame * offset
	local w = Instance.new("WeldConstraint")
	w.Part0 = body
	w.Part1 = p
	w.Parent = p
	return p
end

local function bodyPart(model, names)
	for _, n in ipairs(names) do
		local p = model:FindFirstChild(n)
		if p and p:IsA("BasePart") then
			return p
		end
	end
	return nil
end

local C = {
	hair = Color3.fromRGB(90, 55, 30),
	cloth = Color3.fromRGB(180, 40, 40),
	metal = Color3.fromRGB(170, 175, 185),
	gold = Color3.fromRGB(230, 190, 60),
	leather = Color3.fromRGB(110, 70, 40),
	white = Color3.fromRGB(240, 240, 245),
	purple = Color3.fromRGB(90, 50, 150),
}

-- 縦向きの円柱（Roblox の円柱は X が軸なので、Z で 90 度回す）
local UPRIGHT = CFrame.Angles(0, 0, math.rad(90))

local PIECES = {}

-- 髪: 頭の上と後ろを覆う
function PIECES.Hair(f, m, o)
	local head = bodyPart(m, { "Head" })
	if not head then
		return
	end
	local s = head.Size
	local col = o.Color or C.hair
	attach(
		part(f, "HairTop", Vector3.new(s.X * 1.08, s.Y * 0.4, s.Z * 1.08), col),
		head,
		CFrame.new(0, s.Y * 0.36, 0.03 * s.Z)
	)
	attach(
		part(f, "HairBack", Vector3.new(s.X * 1.08, s.Y * 0.75, s.Z * 0.3), col),
		head,
		CFrame.new(0, s.Y * 0.05, s.Z * 0.42)
	)
	attach(
		part(f, "Bangs", Vector3.new(s.X * 1.04, s.Y * 0.16, s.Z * 0.12), col),
		head,
		CFrame.new(0, s.Y * 0.3, -s.Z * 0.5)
	)
end

-- はちまき: 額の帯と、後ろに流れる 2 本
function PIECES.Headband(f, m, o)
	local head = bodyPart(m, { "Head" })
	if not head then
		return
	end
	local s = head.Size
	local col = o.Color or C.cloth
	attach(part(f, "Band", Vector3.new(s.X * 1.1, s.Y * 0.14, s.Z * 1.1), col), head, CFrame.new(0, s.Y * 0.18, 0))
	for _, x in ipairs({ -0.12, 0.12 }) do
		attach(
			part(f, "Tail", Vector3.new(s.X * 0.1, s.Y * 0.55, s.Z * 0.06), col),
			head,
			CFrame.new(s.X * x, -s.Y * 0.05, s.Z * 0.6) * CFrame.Angles(math.rad(-20), 0, math.rad(x * 80))
		)
	end
end

-- とんがり帽子: つばと、だんだん細くなる円柱を重ね、先を後ろへ曲げる
function PIECES.PointyHat(f, m, o)
	local head = bodyPart(m, { "Head" })
	if not head then
		return
	end
	local s = head.Size
	local col, band = o.Color or C.purple, o.Color2 or C.gold
	attach(
		part(f, "Brim", Vector3.new(s.Y * 0.08, s.X * 1.9, s.X * 1.9), col, Enum.PartType.Cylinder),
		head,
		CFrame.new(0, s.Y * 0.42, 0) * UPRIGHT
	)
	attach(
		part(f, "HatBand", Vector3.new(s.Y * 0.14, s.X * 1.12, s.X * 1.12), band, Enum.PartType.Cylinder),
		head,
		CFrame.new(0, s.Y * 0.52, 0) * UPRIGHT
	)
	local y = s.Y * 0.62
	for i, d in ipairs({ 1.08, 0.82, 0.58, 0.36, 0.18 }) do
		local h = s.Y * 0.26
		local tilt = CFrame.Angles(math.rad(-6 * i), 0, 0) -- 上ほど後ろへ傾ける
		attach(
			part(f, "Cone" .. i, Vector3.new(h, s.X * d, s.X * d), col, Enum.PartType.Cylinder),
			head,
			CFrame.new(0, y, s.Z * 0.04 * i * i * 0.3) * tilt * UPRIGHT
		)
		y += h * 0.9
	end
end

-- 兜: 頭の上の板・後ろと横の板・てっぺんの赤い飾り（顔は出す）
function PIECES.Helmet(f, m, o)
	local head = bodyPart(m, { "Head" })
	if not head then
		return
	end
	local s = head.Size
	local col, crest = o.Color or C.metal, o.Color2 or C.cloth
	attach(part(f, "Top", Vector3.new(s.X * 1.14, s.Y * 0.3, s.Z * 1.14), col), head, CFrame.new(0, s.Y * 0.42, 0))
	attach(
		part(f, "Back", Vector3.new(s.X * 1.14, s.Y * 0.8, s.Z * 0.14), col),
		head,
		CFrame.new(0, s.Y * 0.08, s.Z * 0.56)
	)
	for _, x in ipairs({ -1, 1 }) do
		attach(
			part(f, "Cheek", Vector3.new(s.X * 0.12, s.Y * 0.65, s.Z * 0.8), col),
			head,
			CFrame.new(x * s.X * 0.56, s.Y * 0.08, s.Z * 0.12)
		)
	end
	attach(
		part(f, "Brow", Vector3.new(s.X * 1.14, s.Y * 0.1, s.Z * 0.12), col),
		head,
		CFrame.new(0, s.Y * 0.3, -s.Z * 0.55)
	)
	attach(
		part(f, "Crest", Vector3.new(s.X * 0.16, s.Y * 0.35, s.Z * 1.0), crest),
		head,
		CFrame.new(0, s.Y * 0.72, s.Z * 0.05)
	)
end

-- 僧帽: 高い白い帽子に、前の金の線
function PIECES.Mitre(f, m, o)
	local head = bodyPart(m, { "Head" })
	if not head then
		return
	end
	local s = head.Size
	local col, line = o.Color or C.white, o.Color2 or C.gold
	attach(part(f, "MitreBody", Vector3.new(s.X * 0.9, s.Y * 0.75, s.Z * 0.95), col), head, CFrame.new(0, s.Y * 0.8, 0))
	attach(part(f, "MitreTop", Vector3.new(s.X * 0.62, s.Y * 0.3, s.Z * 0.7), col), head, CFrame.new(0, s.Y * 1.25, 0))
	attach(
		part(f, "MitreLine", Vector3.new(s.X * 0.14, s.Y * 0.95, s.Z * 0.05), line),
		head,
		CFrame.new(0, s.Y * 0.88, -s.Z * 0.49)
	)
	attach(part(f, "MitreRim", Vector3.new(s.X * 1.0, s.Y * 0.1, s.Z * 1.04), line), head, CFrame.new(0, s.Y * 0.44, 0))
end

-- マント: 背中に垂らす
function PIECES.Cape(f, m, o)
	local torso = bodyPart(m, { "UpperTorso", "Torso" })
	if not torso then
		return
	end
	local s = torso.Size
	local col = o.Color or C.cloth
	attach(part(f, "Cape", Vector3.new(s.X * 1.05, s.Y * 2.2, 0.1), col), torso, CFrame.new(0, -s.Y * 0.55, s.Z * 0.58))
	attach(
		part(f, "Collar", Vector3.new(s.X * 1.1, s.Y * 0.18, s.Z * 1.1), o.Color2 or C.gold),
		torso,
		CFrame.new(0, s.Y * 0.45, 0)
	)
end

-- 肩当て: 両肩に金属の玉
function PIECES.Shoulders(f, m, o)
	local col = o.Color or C.metal
	for _, n in ipairs({ "LeftUpperArm", "RightUpperArm" }) do
		local arm = bodyPart(m, { n })
		if arm then
			local s = arm.Size
			local d = math.max(s.X, s.Z) * 1.5
			attach(
				part(f, "Pad", Vector3.new(d, d * 0.8, d), col, Enum.PartType.Ball),
				arm,
				CFrame.new(0, s.Y * 0.35, 0)
			)
		end
	end
end

-- ベルト: 腰の帯と前の金具
function PIECES.Belt(f, m, o)
	local waist = bodyPart(m, { "LowerTorso", "Torso" })
	if not waist then
		return
	end
	local s = waist.Size
	attach(
		part(f, "Belt", Vector3.new(s.X * 1.06, s.Y * 0.28, s.Z * 1.1), o.Color or C.leather),
		waist,
		CFrame.new(0, s.Y * 0.1, 0)
	)
	attach(
		part(f, "Buckle", Vector3.new(s.X * 0.25, s.Y * 0.24, 0.06), o.Color2 or C.gold),
		waist,
		CFrame.new(0, s.Y * 0.1, -s.Z * 0.57)
	)
end

-- ローブの裾: 腰からひざの下まで広がる布
function PIECES.Robe(f, m, o)
	local waist = bodyPart(m, { "LowerTorso", "Torso" })
	if not waist then
		return
	end
	local s = waist.Size
	attach(
		part(f, "RobeSkirt", Vector3.new(s.X * 1.25, s.Y * 3.2, s.Z * 1.3), o.Color or C.purple),
		waist,
		CFrame.new(0, -s.Y * 1.3, 0)
	)
end

-- 付ける（前に付けたものは外してから）。outfit は { { Kind, Color, Color2 } } の一覧
function Outfit.apply(model, outfit)
	local old = model:FindFirstChild(FOLDER)
	if old then
		old:Destroy()
	end
	if not outfit or #outfit == 0 then
		return nil
	end
	local f = Instance.new("Folder")
	f.Name = FOLDER
	f.Parent = model
	for _, o in ipairs(outfit) do
		local fn = PIECES[o.Kind]
		if fn then
			fn(f, model, o)
		else
			warn(("[Outfit] 知らない種類 %s"):format(tostring(o.Kind)))
		end
	end
	return f
end

-- 使える種類（検証・手引き用）
function Outfit.kinds()
	local out = {}
	for k in pairs(PIECES) do
		table.insert(out, k)
	end
	table.sort(out)
	return out
end

return Outfit
