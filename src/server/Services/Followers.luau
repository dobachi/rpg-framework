-- 仲間の姿をフィールドに出し、主人公の後ろをついて歩かせる部品（docs/PARTY.md の S15・S14b）。
--   姿: 主人公と同じ人型（R15）。Data/Actors の Look（Shirt・Pants・Skin）の色を HumanoidDescription に入れて作る
--   動き: 主人公の歩いた跡（足あと）を、一人ずつ間をあけてたどる。離れすぎたら主人公の後ろへ移す
--   ぶつからない・触れても戦闘にならない（敵は Players のキャラクターだけを相手にする）。戦闘不能の仲間は半分透ける
-- workspace.Followers.<プレイヤー名>.<仲間の Id> に置く（サーバーで動かすので、ほかのプレイヤーにも見える）
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local S = require(script.Parent)
local RPG = ReplicatedStorage:WaitForChild("RPG")
local Config = require(RPG:WaitForChild("Config"))
local Lib = RPG:WaitForChild("Lib")
local DB = require(Lib:WaitForChild("GameDB"))
local MapKit = require(Lib:WaitForChild("MapKit"))
local Outfit = require(Lib:WaitForChild("Outfit"))

local Followers = {}

local SPACING = 4 -- 前の人との間（スタッド。足あとに沿って）
local STEP = 0.1 -- 動かす間隔（秒）
local TRAIL_MAX = 200 -- 覚えておく足あとの数
-- 歩く・立つ動き（Roblox の R15 の標準の動き）
local WALK_ANIM = "rbxassetid://507777826"
local IDLE_ANIM = "rbxassetid://507766388"

local root -- workspace.Followers
local state = {} -- [player] = { folder, trail = { Vector3 }, models = { [id] = Model }, building = { [id] = true } }

local function rootOf(player)
	local char = player.Character
	return char and char:FindFirstChild("HumanoidRootPart")
end

local function st(player)
	local s = state[player]
	if not s then
		local folder = Instance.new("Folder")
		folder.Name = player.Name
		folder.Parent = root
		s = { folder = folder, trail = {}, models = {}, building = {}, tracks = {} }
		state[player] = s
	end
	return s
end

-- 仲間の姿を作る（人型。作れなければ村人と同じ形）
function Followers.build(id)
	local def = DB.actors[id] or {}
	local look = def.Look or {}
	local skin = look.Skin or Color3.fromRGB(240, 200, 160)
	local shirt = look.Shirt or Color3.fromRGB(90, 90, 160)
	local pants = look.Pants or Color3.fromRGB(60, 50, 40)
	local desc = Instance.new("HumanoidDescription")
	desc.HeadColor = skin
	desc.TorsoColor = shirt
	desc.LeftArmColor, desc.RightArmColor = shirt, shirt
	desc.LeftLegColor, desc.RightLegColor = pants, pants
	desc.Face = look.Face or 144075659 -- 顔（Look.Face で変えられる。初めは標準の笑顔）
	-- ちびキャラの体型（Config.Chibi）
	local chibi = Config.Chibi
	if chibi then
		desc.HeadScale = chibi.Head or 1
		desc.HeightScale = chibi.Height or 1
		desc.WidthScale = chibi.Width or 1
		desc.DepthScale = chibi.Depth or 1
	end
	if look.Hair then
		desc.HairAccessory = tostring(look.Hair) -- 髪（カタログのアクセサリーの Id。カンマ区切りで複数）
	end
	local ok, model = pcall(function()
		return Players:CreateHumanoidModelFromDescription(desc, Enum.HumanoidRigType.R15)
	end)
	if not ok or not model then
		local holder = Instance.new("Folder")
		model = MapKit.npc(holder, id, Vector3.zero, "Member", def.Name or id, "", {
			Shirt = shirt,
			Pants = pants,
			Skin = skin,
		})
		model.Parent = nil
		holder:Destroy()
		local prompt = model:FindFirstChildWhichIsA("ProximityPrompt", true)
		if prompt then
			prompt:Destroy()
		end
	end
	model.Name = id
	model.Archivable = true -- 戦闘の場所で写しを作れるように
	Outfit.apply(model, look.Outfit) -- 職業ごとの装飾品（部品の組み合わせ）
	model:SetAttribute("MemberId", id)
	local hum = model:FindFirstChildOfClass("Humanoid")
	if hum then
		hum.DisplayName = def.Name or id
		hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.Viewer
		hum.NameDisplayDistance = 40
		hum.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	end
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("BasePart") then
			d.CanCollide = false -- 主人公やほかの人にぶつからない
			d.CanTouch = false -- 敵や場所に触れても何も起きない
			d.CanQuery = false
		end
	end
	return model
end

-- 主人公の後ろの、i 番目の位置
local function behind(player, i)
	local r = rootOf(player)
	if not r then
		return nil
	end
	return r.Position - r.CFrame.LookVector * (SPACING * i)
end

-- 足あとに沿って、新しい方から dist だけ戻った位置
local function alongTrail(trail, dist)
	local n = #trail
	if n == 0 then
		return nil
	end
	local left = dist
	for k = n, 2, -1 do
		local seg = (trail[k] - trail[k - 1]).Magnitude
		if seg >= left then
			return trail[k]:Lerp(trail[k - 1], left / math.max(seg, 1e-3))
		end
		left -= seg
	end
	return trail[1]
end

local function setTransparent(model, dead)
	if model:GetAttribute("Dead") == dead then
		return
	end
	model:SetAttribute("Dead", dead)
	for _, d in ipairs(model:GetDescendants()) do
		if (d:IsA("BasePart") and d.Name ~= "HumanoidRootPart") or d:IsA("Decal") then
			d.Transparency = dead and 0.6 or 0
		end
	end
end

local function playAnim(s, id, model, moving)
	local hum = model:FindFirstChildOfClass("Humanoid")
	local animator = hum and hum:FindFirstChildOfClass("Animator")
	if not animator then
		return
	end
	local t = s.tracks[id]
	if not t then
		local walk, idle = Instance.new("Animation"), Instance.new("Animation")
		walk.AnimationId, idle.AnimationId = WALK_ANIM, IDLE_ANIM
		local ok1, w = pcall(function()
			return animator:LoadAnimation(walk)
		end)
		local ok2, i = pcall(function()
			return animator:LoadAnimation(idle)
		end)
		t = { walk = ok1 and w or nil, idle = ok2 and i or nil, moving = nil }
		s.tracks[id] = t
	end
	if t.moving == moving then
		return
	end
	t.moving = moving
	if moving then
		if t.idle then
			t.idle:Stop(0.2)
		end
		if t.walk then
			t.walk:Play(0.2)
		end
	else
		if t.walk then
			t.walk:Stop(0.2)
		end
		if t.idle then
			t.idle:Play(0.2)
		end
	end
end

-- 仲間の顔ぶれに合わせて、姿を出す・消す（Party が顔ぶれを変えたときに呼ぶ）
function Followers.refresh(player)
	if not player.Parent or not root then
		return
	end
	local s = st(player)
	local want = {}
	for _, m in ipairs(S.Party.list(player)) do
		want[m.Id] = true
	end
	for id, model in pairs(s.models) do
		if not want[id] then
			model:Destroy()
			s.models[id] = nil
			s.tracks[id] = nil
		end
	end
	for i, m in ipairs(S.Party.list(player)) do
		if not s.models[m.Id] and not s.building[m.Id] then
			s.building[m.Id] = true
			task.spawn(function()
				local model = Followers.build(m.Id) -- 作るのに少し時間がかかる（待つ）
				s.building[m.Id] = nil
				if not player.Parent or not S.Party.has(player, m.Id) or s.models[m.Id] then
					model:Destroy()
					return
				end
				local pos = behind(player, i) or Vector3.new(0, 5, 0)
				model:PivotTo(CFrame.new(pos))
				model.Parent = s.folder
				local r = model:FindFirstChild("HumanoidRootPart")
				if r then
					pcall(function()
						r:SetNetworkOwner(nil) -- サーバーで動かす
					end)
				end
				s.models[m.Id] = model
			end)
		end
	end
end

-- 主人公の後ろに並べなおす（ワープ・全滅からの復活・遠く離れたとき）
function Followers.snap(player)
	local s = state[player]
	local r = rootOf(player)
	if not s or not r then
		return
	end
	s.trail = { r.Position }
	for i, m in ipairs(S.Party.list(player)) do
		local model = s.models[m.Id]
		local pos = behind(player, i)
		if model and pos then
			model:PivotTo(CFrame.lookAt(pos, Vector3.new(r.Position.X, pos.Y, r.Position.Z)))
		end
	end
end

-- 動かす（STEP 秒ごと）
local function step(player)
	local s = state[player]
	local r = rootOf(player)
	if not s or not r then
		return
	end
	-- 足あと（1 スタッド動くごとに 1 つ）
	local trail = s.trail
	local last = trail[#trail]
	if not last or (r.Position - last).Magnitude >= 1 then
		table.insert(trail, r.Position)
		if #trail > TRAIL_MAX then
			table.remove(trail, 1)
		end
	end
	local busy = player:GetAttribute("InBattle") or player:GetAttribute("Downed")
	local far = Config.FollowTeleport or 40
	local leaderHum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	for i, m in ipairs(S.Party.list(player)) do
		local model = s.models[m.Id]
		local hum = model and model:FindFirstChildOfClass("Humanoid")
		local mr = model and model:FindFirstChild("HumanoidRootPart")
		if model and hum and mr then
			setTransparent(model, (m.HP or 1) <= 0)
			if (mr.Position - r.Position).Magnitude > far then
				Followers.snap(player)
				return
			end
			local target = alongTrail(trail, SPACING * i) or behind(player, i)
			local d = target
					and (Vector3.new(target.X, 0, target.Z) - Vector3.new(mr.Position.X, 0, mr.Position.Z)).Magnitude
				or 0
			if busy or not target or d < 1.2 then
				hum:Move(Vector3.zero)
				playAnim(s, m.Id, model, false)
			else
				-- 遅れているほど速く（主人公の速さが基準）
				local base = leaderHum and leaderHum.WalkSpeed or 16
				hum.WalkSpeed = d > 6 and base * 1.5 or base
				hum:MoveTo(target)
				playAnim(s, m.Id, model, true)
			end
		end
	end
end

-- 検証用: その人の仲間の姿 { [Id] = Model }
function Followers.models(player)
	return state[player] and state[player].models or {}
end

function Followers.init()
	root = Instance.new("Folder")
	root.Name = "Followers"
	root.Parent = workspace
	-- キャラクターが作りなおされたら（リセットなど）、後ろに並べなおす
	local function hook(player)
		player.CharacterAdded:Connect(function()
			task.wait(0.5)
			Followers.refresh(player)
			Followers.snap(player)
		end)
	end
	Players.PlayerAdded:Connect(hook)
	for _, p in ipairs(Players:GetPlayers()) do
		hook(p)
		Followers.refresh(p)
	end
	Players.PlayerRemoving:Connect(function(player)
		local s = state[player]
		if s then
			s.folder:Destroy()
			state[player] = nil
		end
	end)
	task.spawn(function()
		while true do
			task.wait(STEP)
			for _, p in ipairs(Players:GetPlayers()) do
				local ok, err = pcall(step, p)
				if not ok then
					warn("[Followers] " .. tostring(err))
				end
			end
		end
	end)
end

return Followers
