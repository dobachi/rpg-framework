-- フィールドの敵を扱う部品。
-- 触れたら戦闘を始める・倒されたら消して復活させる・ボスの崩れ落ち・雑魚のうろつき・追いかける・逃げる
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
	-- うろつく敵は家（最初の位置）で復活する（追いかけた先で倒されても）
	local home = enemy:GetAttribute("Home")
	if home and enemy.PrimaryPart then
		local cur = enemy.PrimaryPart.CFrame
		enemy.PrimaryPart.CFrame = CFrame.new(home) * cur.Rotation
	end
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

-- 追いかける相手として選べるプレイヤーか（戦闘中・会話中・エンディング中・全滅の復活待ちは追わない）
local function canChase(player)
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	return player:GetAttribute("DataLoaded") == true
		and hum ~= nil
		and hum.Health > 0
		and not player:GetAttribute("InBattle")
		and not player:GetAttribute("InEvent")
		and not player:GetAttribute("InEnding")
		and not player:GetAttribute("Downed")
		and not player:GetAttribute("DebugNoEncounter") -- デバッグの「敵と戦わない」
end

-- いちばん近い、追いかけられるプレイヤーとその距離（横の距離だけで測る）
local function nearestPlayer(pos)
	local best, bestDist = nil, math.huge
	for _, p in ipairs(Players:GetPlayers()) do
		local root = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
		if root and canChase(p) then
			local d = Vector3.new(root.Position.X - pos.X, 0, root.Position.Z - pos.Z).Magnitude
			if d < bestDist then
				best, bestDist = p, d
			end
		end
	end
	return best, bestDist
end

-- 頭の上に「！」を少しのあいだ出す（追いかけ始めた合図）
local function alert(enemy)
	local root = enemy.PrimaryPart
	local old = root:FindFirstChild("Alert")
	if old then
		old:Destroy()
	end
	local bb = Instance.new("BillboardGui")
	bb.Name = "Alert"
	bb.Size = UDim2.fromScale(2, 2)
	bb.StudsOffset = Vector3.new(0, 4.5, 0)
	bb.AlwaysOnTop = true
	bb.MaxDistance = 80
	local t = Instance.new("TextLabel")
	t.Size = UDim2.fromScale(1, 1)
	t.BackgroundTransparency = 1
	t.Font = Enum.Font.SourceSansBold
	t.Text = "！"
	t.TextScaled = true
	t.TextColor3 = Color3.fromRGB(255, 70, 70)
	t.TextStrokeTransparency = 0
	t.Parent = bb
	bb.Parent = root
	task.delay(1.2, function()
		bb:Destroy()
	end)
end

local CATCH_DISTANCE = 3.5 -- 追いかけてこの距離まで近づいたら、追いついたことにする

-- 1歩ぶん動かす（向きを進む方へ。村の側には入らない）
local function step(root, toward, speed, dt)
	local pos = root.Position
	local flat = Vector3.new(toward.X - pos.X, 0, toward.Z - pos.Z)
	if flat.Magnitude < 0.05 then
		return
	end
	local dir = flat.Unit
	local nextPos = pos + dir * math.min(speed * dt, flat.Magnitude)
	nextPos = Vector3.new(nextPos.X, pos.Y, math.min(nextPos.Z, Config.WanderMaxZ))
	root.CFrame = CFrame.lookAt(nextPos, nextPos + dir)
end

-- 敵ごとにループを1つ持ち、体（PrimaryPart）だけを動かす。戦闘中・倒された後は止まる。
-- ふるまい: 待つ → 家のまわりを歩く。Chase があれば近くのプレイヤーを追いかけ、離れたらあきらめて家へ戻る。
-- Flee があり、プレイヤーのレベルが高ければ逃げる
local function wander(enemy)
	local root = enemy.PrimaryPart
	local home = root.Position
	enemy:SetAttribute("Home", home) -- うろつきの中心（確認用・復活の位置）
	local def = EnemyDefs[enemy:GetAttribute("EnemyType")] or {}
	local chase, flee = def.Chase, def.Flee
	local rng = Random.new()
	local mode = "idle" -- idle / walk / chase / return / flee
	local waitUntil = os.clock() + rng:NextNumber(Config.WanderPause[1], Config.WanderPause[2])
	local walkTarget = home
	local last = os.clock()
	while enemy.Parent do
		task.wait()
		local now = os.clock()
		local dt = math.min(now - last, 0.1)
		last = now
		if not canMove(enemy) then
			mode = "idle"
			enemy:SetAttribute("Moving", false)
			enemy:SetAttribute("Chasing", false)
			continue
		end
		local pos = root.Position
		local fromHome = Vector3.new(pos.X - home.X, 0, pos.Z - home.Z).Magnitude
		local player, dist = nearestPlayer(pos)
		local radius = chase and chase.Radius or (flee and 12) or 0
		local strong = flee and player and (player:GetAttribute("Level") or 1) >= flee.Level
		-- 戦闘の後のひと休み中は、追いかけも逃げもしない（歩くだけ）
		if (enemy:GetAttribute("RestUntil") or 0) > now then
			player = nil
		end
		-- だれを追う／だれから逃げるかを決める
		if player and dist <= radius and strong then
			mode = "flee"
		elseif chase and player and not strong then
			local leash = chase.Leash or 30
			if mode == "chase" then
				if dist > chase.Radius * 2 or fromHome > leash then
					mode = "return" -- あきらめる
				end
			elseif dist <= chase.Radius and fromHome <= leash and mode ~= "return" then
				mode = "chase"
				alert(enemy)
			end
		elseif mode == "chase" or mode == "flee" then
			mode = "return"
		end
		if mode == "flee" and (not player or dist > radius * 1.5) then
			mode = "return"
		end

		local proot = player and player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		if mode == "chase" and proot then
			step(root, proot.Position, chase.Speed or 7, dt)
			-- 追いついたら戦闘（体どうしの接触が取れないとき＝止まっているプレイヤーなどにも確実に）
			if dist <= CATCH_DISTANCE then
				S.Battle.tryStart(player, enemy)
			end
		elseif mode == "flee" and proot then
			local away = pos + Vector3.new(pos.X - proot.Position.X, 0, pos.Z - proot.Position.Z).Unit * 5
			-- 家から離れすぎない（Leash まで）
			if Vector3.new(away.X - home.X, 0, away.Z - home.Z).Magnitude <= (chase and chase.Leash or 30) then
				step(root, away, flee.Speed or 8, dt)
			end
		elseif mode == "return" then
			step(root, home, (chase and chase.Speed or Config.WanderSpeed) * 0.7, dt)
			if fromHome < 1 then
				mode = "idle"
				waitUntil = now + rng:NextNumber(Config.WanderPause[1], Config.WanderPause[2])
			end
		elseif mode == "walk" then
			step(root, walkTarget, Config.WanderSpeed, dt)
			if Vector3.new(walkTarget.X - pos.X, 0, walkTarget.Z - pos.Z).Magnitude < 0.3 then
				mode = "idle"
				waitUntil = now + rng:NextNumber(Config.WanderPause[1], Config.WanderPause[2])
			end
		elseif now >= waitUntil then
			-- 家（最初の位置）のまわりで、村側に入らない点を選んで歩きだす
			local angle = rng:NextNumber(0, math.pi * 2)
			local d = rng:NextNumber(3, Config.WanderRadius)
			local target = home + Vector3.new(math.cos(angle) * d, 0, math.sin(angle) * d)
			walkTarget = Vector3.new(target.X, pos.Y, math.min(target.Z, Config.WanderMaxZ))
			mode = "walk"
		end
		enemy:SetAttribute("Moving", mode ~= "idle")
		enemy:SetAttribute("Chasing", mode == "chase")
		enemy:SetAttribute("Fleeing", mode == "flee")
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
