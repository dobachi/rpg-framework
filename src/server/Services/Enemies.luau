-- フィールドの敵を扱う部品。
-- 触れたら戦闘を始める・倒されたら消して復活させる・ボスの崩れ落ち・雑魚のうろつき
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local S = require(script.Parent)
local RPG = ReplicatedStorage:WaitForChild("RPG")
local Config = require(RPG:WaitForChild("Config"))
local EnemyDefs = require(RPG:WaitForChild("Data"):WaitForChild("Enemies"))

local Enemies = {}
local folder -- workspace.Enemies（init で設定）

---------------------------------------------------------------- 表示の切り替え
-- 消す前の見た目を覚えておく（復活するときに戻すため）。一度だけ記録する
local function recordOriginals(enemy)
	for _, d in ipairs(enemy:GetDescendants()) do
		if d:IsA("BasePart") and d:GetAttribute("OrigTransparency") == nil then
			d:SetAttribute("OrigTransparency", d.Transparency)
			d:SetAttribute("OrigCollide", d.CanCollide)
		end
	end
end

function Enemies.setVisible(enemy, visible)
	recordOriginals(enemy)
	for _, d in ipairs(enemy:GetDescendants()) do
		if d:IsA("BasePart") then
			d.Transparency = visible and d:GetAttribute("OrigTransparency") or 1
			d.CanCollide = visible and d:GetAttribute("OrigCollide") or false
		elseif d:IsA("BillboardGui") then
			d.Enabled = visible
		end
	end
end

-- 倒されたままの敵を、すぐ元に戻す
function Enemies.revive(enemy)
	Enemies.setVisible(enemy, true)
	enemy:SetAttribute("Defeated", false)
	enemy:SetAttribute("Busy", false)
end

function Enemies.find(name)
	return folder:FindFirstChild(name)
end

-- ボスの最期：粒子を噴き出しながら傾いて沈み、透けて消える
local function collapseBoss(enemy, duration)
	recordOriginals(enemy)
	local origin = enemy:GetPivot()
	local body = enemy.PrimaryPart
	for _, d in ipairs(enemy:GetDescendants()) do
		if d:IsA("BillboardGui") then
			d.Enabled = false
		end
	end
	local att = Instance.new("Attachment")
	att.Parent = body
	local burst = Instance.new("ParticleEmitter")
	burst.Color = ColorSequence.new(Color3.fromRGB(255, 220, 120), Color3.fromRGB(140, 60, 220))
	burst.LightEmission = 1
	burst.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.5), NumberSequenceKeypoint.new(1, 0) })
	burst.Lifetime = NumberRange.new(1, 2)
	burst.Speed = NumberRange.new(10, 25)
	burst.SpreadAngle = Vector2.new(180, 180)
	burst.Rate = 0
	burst.Parent = att
	burst:Emit(80)

	local alpha = Instance.new("NumberValue")
	alpha.Changed:Connect(function(a)
		enemy:PivotTo(origin * CFrame.new(0, -a * 4, 0) * CFrame.Angles(0, 0, math.rad(a * 20)))
		for _, d in ipairs(enemy:GetDescendants()) do
			if d:IsA("BasePart") then
				local o = d:GetAttribute("OrigTransparency")
				d.Transparency = o + (1 - o) * a
			end
		end
	end)
	local tween = TweenService:Create(
		alpha,
		TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
		{ Value = 1 }
	)
	tween:Play()
	tween.Completed:Wait()
	Enemies.setVisible(enemy, false)
	enemy:PivotTo(origin) -- 見えないうちに元の位置へ戻しておく（復活時はそのまま表示すればよい）
	alpha:Destroy()
	task.delay(3, function()
		att:Destroy()
	end)
end

-- 倒された。logCount は戦闘の最後に流れるメッセージの行数（ボスはその表示が終わってから消え始める）
function Enemies.defeat(enemy, def, logCount)
	enemy:SetAttribute("Defeated", true)
	local extra = 0
	if def.Boss then
		local waitTime = (logCount or 0) * Config.MessageDelay + 1
		extra = waitTime + 2.5
		task.delay(waitTime, collapseBoss, enemy, 2.5)
	else
		Enemies.setVisible(enemy, false)
	end
	task.delay((def.RespawnTime or Config.RespawnTime) + extra, function()
		if enemy.Parent then
			Enemies.revive(enemy)
		end
	end)
end

---------------------------------------------------------------- 触れたら戦闘
local function onTouched(enemy, hit)
	local char = hit:FindFirstAncestorOfClass("Model")
	local player = char and Players:GetPlayerFromCharacter(char)
	if not player then
		return
	end
	if enemy:GetAttribute("Busy") or enemy:GetAttribute("Defeated") then
		return
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	if not hum or hum.Health <= 0 then
		return
	end
	S.Battle.tryStart(player, enemy)
end

local function hookTouch(enemy)
	for _, d in ipairs(enemy:GetDescendants()) do
		if d:IsA("BasePart") then
			d.Touched:Connect(function(hit)
				onTouched(enemy, hit)
			end)
		end
	end
end

---------------------------------------------------------------- うろつき（雑魚だけ。ボスは動かない）
-- 体以外の部品を体に溶接して、体だけ Anchored にする（体を Tween で動かすと全体が動く）
local function rig(enemy)
	local root = enemy.PrimaryPart
	for _, d in ipairs(enemy:GetDescendants()) do
		if d:IsA("BasePart") and d ~= root then
			local w = Instance.new("WeldConstraint")
			w.Part0 = root
			w.Part1 = d
			w.Parent = d
			d.Anchored = false
			d.Massless = true
		end
	end
	root.Anchored = true
end

local function canMove(enemy)
	return enemy.Parent ~= nil and not enemy:GetAttribute("Busy") and not enemy:GetAttribute("Defeated")
end

-- 敵ごとにループを1つ持ち、体（PrimaryPart）だけを Tween で動かす。戦闘中・倒された後は止まる
local function wander(enemy)
	local root = enemy.PrimaryPart
	local home = root.Position
	enemy:SetAttribute("Home", home) -- うろつきの中心（確認用）
	local rng = Random.new()
	while enemy.Parent do
		task.wait(rng:NextNumber(Config.WanderPause[1], Config.WanderPause[2]))
		if canMove(enemy) then
			-- 家（最初の位置）のまわりで、村側に入らない点を選ぶ
			local angle = rng:NextNumber(0, math.pi * 2)
			local dist = rng:NextNumber(3, Config.WanderRadius)
			local target = home + Vector3.new(math.cos(angle) * dist, 0, math.sin(angle) * dist)
			target = Vector3.new(target.X, root.Position.Y, math.min(target.Z, Config.WanderMaxZ))
			local from = root.Position
			local delta = target - from
			if delta.Magnitude > 0.5 then
				-- 進む向きに顔（-Z 面）を向けてから歩く
				local goal = CFrame.lookAt(target, target + delta.Unit)
				root.CFrame = CFrame.lookAt(from, from + delta.Unit)
				enemy:SetAttribute("Moving", true)
				local tween = TweenService:Create(
					root,
					TweenInfo.new(delta.Magnitude / Config.WanderSpeed, Enum.EasingStyle.Linear),
					{ CFrame = goal }
				)
				tween:Play()
				-- 歩いている途中で戦闘が始まったら、その場で止まる
				while tween.PlaybackState == Enum.PlaybackState.Playing do
					if not canMove(enemy) then
						tween:Cancel()
						break
					end
					task.wait(0.1)
				end
				enemy:SetAttribute("Moving", false)
			end
		end
	end
end

local function setup(enemy)
	if not enemy:IsA("Model") then
		return
	end
	hookTouch(enemy)
	local def = EnemyDefs[enemy:GetAttribute("EnemyType")]
	if enemy.PrimaryPart and def and not def.Boss then
		rig(enemy)
		task.spawn(wander, enemy)
	end
end

function Enemies.init()
	folder = workspace:WaitForChild("Enemies")
	for _, e in ipairs(folder:GetChildren()) do
		setup(e)
	end
	folder.ChildAdded:Connect(setup)
end

return Enemies
