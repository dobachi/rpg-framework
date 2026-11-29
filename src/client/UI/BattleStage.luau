-- 戦闘の場所（ステージ）。ゲームの Stages（ReplicatedStorage.RPG.Stages）の組み立て方で、
-- この画面の中だけに、フィールドから遠く離れた所へ場所を作る（ほかのプレイヤーには見えない）。
-- 主人公と敵の写しを置いて向かい合わせる。本物はフィールドに残り、戦闘が終わったら片づける
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RPG = ReplicatedStorage:WaitForChild("RPG")
local MapKit = require(RPG:WaitForChild("Lib"):WaitForChild("MapKit"))
local DB = require(RPG.Lib:WaitForChild("GameDB"))
local player = Players.LocalPlayer

local BattleStage = {}

local ORIGIN = CFrame.new(0, 600, 4000) -- ステージの中心（フィールドから遠い所）
local GAP = 6 -- 主人公と敵のあいだのすき間（スタッド）

local defs = nil
local current = nil -- { id, model, actor, enemy }

local function stageDefs()
	if defs == nil then
		local m = RPG:FindFirstChild("Stages")
		defs = m and require(m) or {}
	end
	return defs
end

-- 写しから、動くもの・名札・音を取り除いて固定する。
-- 人の形（Humanoid がある）は腰（HumanoidRootPart）だけを固定し、ほかは関節にまかせる。
-- 動き（Animator）を取り除き、関節の曲がり（Transform）を消すので、まっすぐ立った格好になる
local function freeze(m)
	local humanoid = m:FindFirstChildOfClass("Humanoid") ~= nil and m:FindFirstChild("HumanoidRootPart") ~= nil
	for _, d in ipairs(m:GetDescendants()) do
		if
			d:IsA("BaseScript")
			or d:IsA("BillboardGui")
			or d:IsA("ProximityPrompt")
			or d:IsA("ClickDetector")
			or d:IsA("Sound")
			or d:IsA("ForceField")
			or d:IsA("Animator")
		then
			d:Destroy()
		elseif d:IsA("BasePart") then
			d.Anchored = not humanoid or d.Name == "HumanoidRootPart"
			d.CanCollide = false
			d.CanTouch = false
			d.CanQuery = false
		elseif d:IsA("AnimationConstraint") or d:IsA("Motor6D") then
			d.Transform = CFrame.identity -- 歩いている途中の関節の曲がりを消す
		elseif d:IsA("Humanoid") then
			d.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		end
	end
end

local function copy(model)
	if not model or not model.Parent then
		return nil
	end
	local old = model.Archivable
	model.Archivable = true
	local c = model:Clone()
	model.Archivable = old
	if c then
		freeze(c)
	end
	return c
end

-- 横幅（向きによらない大きさ）
local function width(m)
	local _, size = m:GetBoundingBox()
	return math.max(size.X, size.Z)
end

-- ステージの x の位置に、lookX の方（+1 / -1）を向けて、足が床（高さ 0）に乗るように立たせる
local function stand(m, x, lookX)
	local at = ORIGIN * CFrame.new(x, 0, 0)
	m:PivotTo(CFrame.lookAt(at.Position, at.Position + ORIGIN:VectorToWorldSpace(Vector3.new(lookX, 0, 0))))
	local hum = m:FindFirstChildOfClass("Humanoid")
	local root = m:FindFirstChild("HumanoidRootPart")
	if hum and root then
		-- 人の形: 腰の高さは「腰の部品の半分 + 脚の長さ（HipHeight）」
		local cf = root.CFrame
		root.CFrame = cf + Vector3.new(0, ORIGIN.Y + root.Size.Y / 2 + hum.HipHeight - cf.Y, 0)
		return
	end
	local minY = math.huge
	for _, d in ipairs(m:GetDescendants()) do
		if d:IsA("BasePart") and d.Transparency < 1 then
			local cf, s = d.CFrame, d.Size / 2
			-- 部品の8つの角のうち、いちばん低いもの
			local low = math.huge
			for _, sx in ipairs({ -1, 1 }) do
				for _, sy in ipairs({ -1, 1 }) do
					for _, sz in ipairs({ -1, 1 }) do
						low = math.min(low, (cf * Vector3.new(sx * s.X, sy * s.Y, sz * s.Z)).Y)
					end
				end
			end
			minY = math.min(minY, low)
		end
	end
	if minY < math.huge then
		m:PivotTo(m:GetPivot() + Vector3.new(0, ORIGIN.Y - minY, 0))
	end
end

-- 仲間の姿: フィールドについてきている姿（workspace.Followers.<自分>.<Id>）の写し。
-- 無ければ村人と同じ形（色は Data/Actors の Look = { Shirt, Pants, Skin }）
local function memberFigure(memberId)
	local folder = workspace:FindFirstChild("Followers")
	local mine = folder and folder:FindFirstChild(player.Name)
	local follower = mine and mine:FindFirstChild(memberId)
	if follower then
		local c = copy(follower)
		if c then
			return c
		end
	end
	local def = DB.actors[memberId] or {}
	local look = def.Look or {}
	local holder = Instance.new("Folder")
	local m = MapKit.npc(holder, memberId, Vector3.zero, "Member", def.Name or memberId, "", {
		Shirt = look.Shirt or Color3.fromRGB(90, 90, 160),
		Pants = look.Pants,
		Skin = look.Skin,
	})
	m.Parent = nil
	holder:Destroy()
	freeze(m)
	return m
end

-- ステージを作り、主人公（と仲間）と敵の写しを置く。作れなければ nil（フィールドのまま戦う）。
-- members は仲間の Id の一覧（主人公の後ろに並べる）。current.actor は味方全員を入れたモデル（カメラが全員を映す）
-- types は群れの敵の種類（1 体目はフィールドの敵）。2 体目からは、同じ種類のフィールドの敵の写し
-- （見つからなければ 1 体目の写し）を、敵の奥へずらして並べる。current.enemy は敵全員を入れたモデル
local function enemyTemplate(t, fallback)
	local folder = workspace:FindFirstChild("Enemies")
	for _, m in ipairs(folder and folder:GetChildren() or {}) do
		if m:GetAttribute("EnemyType") == t and not m:GetAttribute("Defeated") then
			return m
		end
	end
	return fallback
end

function BattleStage.enter(id, enemyModel, members, types)
	BattleStage.leave()
	local def = id and stageDefs()[id]
	local char = player.Character
	if not def or not char then
		if id then
			warn(("[BattleStage] 場所 %s が無い"):format(tostring(id)))
		end
		return nil
	end
	local model = Instance.new("Model")
	model.Name = "BattleStage"
	model:SetAttribute("Stage", id)
	local ok, err = pcall(def.Build, model)
	if not ok then
		warn(("[BattleStage] 場所 %s を作れない: %s"):format(id, tostring(err)))
		model:Destroy()
		return nil
	end
	model.WorldPivot = CFrame.identity
	model:PivotTo(ORIGIN)
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("BasePart") then
			d.Anchored = true
		end
	end
	local hero = copy(char)
	local first = copy(enemyModel)
	local enemy = nil
	if first then
		enemy = Instance.new("Model")
		enemy.Name = "Foes"
		first.Name = "E1"
		first.Parent = enemy
		enemy.PrimaryPart = first.PrimaryPart or first:FindFirstChildWhichIsA("BasePart", true)
	end
	local actor = Instance.new("Model")
	actor.Name = "Allies"
	actor.Parent = model
	if hero then
		hero.Name = "Hero"
		hero.Parent = actor
		actor.PrimaryPart = hero:FindFirstChild("HumanoidRootPart")
	end
	if enemy then
		enemy.Parent = model
	end
	local aw = hero and width(hero) or 2
	local ew = first and width(first) or 2
	local heroX = -(GAP / 2 + aw / 2)
	if hero then
		stand(hero, heroX, 1)
	end
	-- 仲間は主人公の斜め後ろ（-X 側・カメラから遠い -Z 側）に一人ずつずらして並べる（手前に来て大きく映らないように）
	for i, mid in ipairs(members or {}) do
		local fig = memberFigure(mid)
		fig.Parent = actor
		stand(fig, heroX - 2.6 * i, 1)
		fig:PivotTo(fig:GetPivot() + ORIGIN:VectorToWorldSpace(Vector3.new(0, 0, -2.4 * i)))
	end
	if not hero then
		actor = nil
	end
	if first then
		local ex = GAP / 2 + ew / 2
		stand(first, ex, -1)
		-- 群れの 2 体目から: 敵の奥（+X 側）へずらし、手前（+Z・カメラ側）と奥（-Z）へ交互に並べる（重なって隠れないように）
		for i = 2, #(types or {}) do
			local c = copy(enemyTemplate(types[i], enemyModel))
			if c then
				c.Name = "E" .. i
				c.Parent = enemy
				stand(c, ex + 2.8 * (i - 1) + (width(c) - ew) / 2, -1)
				local side = (i % 2 == 0) and 1 or -1
				c:PivotTo(
					c:GetPivot() + ORIGIN:VectorToWorldSpace(Vector3.new(0, 0, side * 3.2 * math.ceil((i - 1) / 2)))
				)
			end
		end
	end
	model.Parent = workspace
	current = { id = id, model = model, actor = actor, enemy = enemy }
	return current
end

-- 片づける
function BattleStage.leave()
	if current then
		current.model:Destroy()
		current = nil
	end
end

function BattleStage.current()
	return current
end

return BattleStage
