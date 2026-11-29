-- 戦闘の画面づくり: 切り替わりの演出（光ってから幕が閉じて開く）、戦闘のカメラ（横から二人を映す）、
-- 背景のぼかし（被写界深度）。戦闘が終わると元のカメラに戻す
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

local U = require(script.Parent)
local player = Players.LocalPlayer

local BattleCamera = {}

local active = false
local dof = nil
local flash, topBar, bottomBar
local home = nil -- 戦闘のカメラの位置（寄った後に戻る先）
local target = nil -- カメラが見ている点（敵）
local actorPoint = nil -- 主人公の位置
local extents = nil -- 二人の高さと位置（検証用）

-- 切り替わりの演出。幕が閉じきったところで onCovered を呼び（幕の裏で画面を切り替える）、幕を開けて戻る（約 1 秒）。
-- ボス戦（boss = true）は、赤く 2 回光り、カメラが揺れてから、ゆっくり幕が閉じる（約 1.8 秒）
function BattleCamera.transition(onCovered, boss)
	U.Screen.countFx(boss and "encounterBoss" or "encounter")
	flash.Visible = true
	if boss then
		flash.BackgroundColor3 = Color3.fromRGB(200, 20, 20)
		local cam = workspace.CurrentCamera
		for _ = 1, 2 do
			flash.BackgroundTransparency = 0.25
			TweenService:Create(flash, TweenInfo.new(0.22), { BackgroundTransparency = 1 }):Play()
			for _ = 1, 4 do
				-- カメラを小さく揺らす（フィールドのカメラ。Custom のままなので次の描画で元に戻る）
				cam.CFrame *= CFrame.new(math.random(-10, 10) / 40, math.random(-10, 10) / 40, 0)
				task.wait(0.05)
			end
			task.wait(0.06)
		end
	else
		flash.BackgroundColor3 = Color3.new(1, 1, 1)
		flash.BackgroundTransparency = 0.1
		TweenService:Create(flash, TweenInfo.new(0.25), { BackgroundTransparency = 1 }):Play()
		task.wait(0.12)
	end
	topBar.Visible, bottomBar.Visible = true, true
	local closed = UDim2.new(1, 600, 0.5, 300)
	local info = TweenInfo.new(boss and 0.5 or 0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	TweenService:Create(topBar, info, { Size = closed }):Play()
	local t = TweenService:Create(bottomBar, info, { Size = closed })
	t:Play()
	t.Completed:Wait()
	onCovered()
	task.wait(0.15)
	local open = UDim2.new(1, 600, 0, 300)
	local info2 = TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	TweenService:Create(topBar, info2, { Size = open }):Play()
	t = TweenService:Create(bottomBar, info2, { Size = open })
	t:Play()
	t.Completed:Wait()
	topBar.Visible, bottomBar.Visible, flash.Visible = false, false, false
end

-- 二人を映す範囲（画面の割合）。上の窓（敵の名前・メッセージ）の下から、下の窓（ステータス・コマンド）の上まで
local function freeArea()
	local gui = U.Screen.gui
	local y0, h = gui.AbsolutePosition.Y, math.max(gui.AbsoluteSize.Y, 1)
	local B = U.BattleScreen
	local top, bottom = 0, h
	for _, w in ipairs({ B.message, B.enemyWin }) do
		top = math.max(top, w.AbsolutePosition.Y + w.AbsoluteSize.Y - y0)
	end
	for _, w in ipairs({ B.commands, U.Hud.panel }) do
		bottom = math.min(bottom, w.AbsolutePosition.Y - y0)
	end
	top, bottom = top / h + 0.01, bottom / h - 0.01
	if bottom - top < 0.25 then -- 窓が大きすぎる画面では、窓に少し重なっても真ん中に映す
		top, bottom = 0.2, 0.75
	end
	return top, bottom
end

-- 戦闘のカメラにする。enemy は敵のモデル、actor は主人公のモデル（無ければ自分のキャラクター）。
-- 二人を横から（少し主人公側・少し上から）映し、画面の真ん中（左右）・窓のあいだ（上下）に大きく収める
function BattleCamera.start(enemy, actor)
	actor = actor or player.Character
	local root = actor and (actor:FindFirstChild("HumanoidRootPart") or actor.PrimaryPart)
	if not root then
		return
	end
	local cam = workspace.CurrentCamera
	local acf, asize = actor:GetBoundingBox()
	local p = acf.Position
	local e, esize
	if enemy and enemy.Parent then
		local cf, ext = enemy:GetBoundingBox()
		e, esize = cf.Position, ext
	else
		e, esize = p + root.CFrame.LookVector * 10, Vector3.new(4, 4, 4)
	end
	local flat = Vector3.new(e.X - p.X, 0, e.Z - p.Z)
	local dir = flat.Magnitude > 0.01 and flat.Unit or root.CFrame.LookVector
	local right = dir:Cross(Vector3.yAxis)
	-- 二人の大きさ: 横は二人の端から端、縦は高いほう
	local aw = math.max(asize.X, asize.Z)
	local ew = math.max(esize.X, esize.Z)
	local pairW = flat.Magnitude + (aw + ew) / 2
	local pairH = math.max(asize.Y, esize.Y)
	-- 二人の足もとと頭の真ん中を見る
	local footY = math.min(p.Y - asize.Y / 2, e.Y - esize.Y / 2)
	local mid = Vector3.new((p.X + e.X) / 2, footY + pairH / 2, (p.Z + e.Z) / 2)
	local top, bottom = freeArea()
	local vp = cam.ViewportSize
	local tanV = math.tan(math.rad(cam.FieldOfView / 2))
	local tanH = tanV * (vp.X / math.max(vp.Y, 1))
	-- 離れる距離: 縦は映す範囲の 6 割、横は画面の 5 割に収まるように
	local dV = pairH / (2 * tanV * (bottom - top) * 0.6)
	local dH = pairW / (2 * tanH * 0.5)
	local dist = math.max(dV, dH, 8)
	local pos = mid + right * dist - dir * (dist * 0.3) + Vector3.yAxis * (dist * 0.12)
	-- 二人を画面のどこに映すか（横・縦の割合）
	local sx, sy = 0.5, (top + bottom) / 2
	-- 真ん中を見る向きから、二人がその点に来るように、左右（ヨー）と上下（ピッチ）だけ回す（傾けない）
	local look = CFrame.lookAt(pos, mid).LookVector
	local yaw = math.atan2(-look.X, -look.Z) + math.atan((sx - 0.5) * 2 * tanH)
	local pitch = math.asin(math.clamp(look.Y, -1, 1)) - math.atan((0.5 - sy) * 2 * tanV)
	home = CFrame.new(pos) * CFrame.fromEulerAnglesYXZ(pitch, yaw, 0)
	target = e
	actorPoint = p
	extents = { actor = asize.Y, enemy = esize.Y, actorPos = p, enemyPos = e }
	cam.CameraType = Enum.CameraType.Scriptable
	cam.CFrame = home
	if not dof then
		dof = Instance.new("DepthOfFieldEffect")
		dof.Name = "BattleBlur"
		dof.NearIntensity = 0
		dof.FarIntensity = 0.5
		dof.Parent = Lighting
	end
	dof.InFocusRadius = pairW / 2 + 6
	dof.FocusDistance = (home.Position - mid).Magnitude
	active = true
end

-- 攻撃・呪文のとき、カメラを少し敵に寄せて戻す
function BattleCamera.punch()
	if not active or not home or not target then
		return
	end
	U.Screen.countFx("cameraPunch")
	local cam = workspace.CurrentCamera
	local toward = (target - home.Position).Unit
	local near = home + toward * 1.2
	local t = TweenService:Create(cam, TweenInfo.new(0.12, Enum.EasingStyle.Quad), { CFrame = near })
	t:Play()
	t.Completed:Connect(function()
		if active then
			TweenService:Create(cam, TweenInfo.new(0.3, Enum.EasingStyle.Quad), { CFrame = home }):Play()
		end
	end)
end

-- 元のカメラに戻す
function BattleCamera.stop()
	active = false
	home, target, actorPoint, extents = nil, nil, nil, nil
	if dof then
		dof:Destroy()
		dof = nil
	end
	local cam = workspace.CurrentCamera
	if cam.CameraType == Enum.CameraType.Scriptable then
		cam.CameraType = Enum.CameraType.Custom
	end
end

-- 画面上の位置（画面の割合）と、隠している窓の名前（隠れていなければ false）
local function project(worldPos)
	local cam = workspace.CurrentCamera
	local gui = U.Screen.gui
	local v, inView = cam:WorldToViewportPoint(worldPos)
	local pt = Vector2.new(v.X, v.Y) - gui.AbsolutePosition
	local hidden = false :: any
	local battle = U.BattleScreen.frame
	for _, w in ipairs({ battle.Message, battle.Commands, battle.EnemyWin, U.Hud.panel }) do
		if w.Visible then
			local a, s = w.AbsolutePosition - gui.AbsolutePosition, w.AbsoluteSize
			if pt.X >= a.X and pt.X <= a.X + s.X and pt.Y >= a.Y and pt.Y <= a.Y + s.Y then
				hidden = w.Name
			end
		end
	end
	return { x = pt.X / gui.AbsoluteSize.X, y = pt.Y / gui.AbsoluteSize.Y, onScreen = inView, hidden = hidden }
end

-- 画面の高さに対する、映っている高さの割合
local function screenHeight(center, height)
	local a = project(center + Vector3.new(0, height / 2, 0))
	local b = project(center - Vector3.new(0, height / 2, 0))
	return math.abs(b.y - a.y)
end

-- いまの様子（検証用）: カメラの種類・敵の方を向いているか（向きの内積）・ぼかし・
-- 敵と主人公が画面のどこに映っているか、戦闘の窓や HUD に隠れていないか、大きさ・戦闘の場所
function BattleCamera.state()
	local cam = workspace.CurrentCamera
	local enemy, actor = nil, nil
	local onScreen, hidden = false, false :: any
	local point = { x = 0, y = 0 }
	local dot = 0
	if target then
		enemy = project(target)
		onScreen, hidden, point = enemy.onScreen, enemy.hidden, { x = enemy.x, y = enemy.y }
		dot = cam.CFrame.LookVector:Dot((target - cam.CFrame.Position).Unit)
	end
	if actorPoint then
		actor = project(actorPoint)
	end
	local stage = U.BattleStage.current()
	return {
		active = active,
		cameraType = cam.CameraType.Name,
		lookDot = dot,
		blur = Lighting:FindFirstChild("BattleBlur") ~= nil,
		onScreen = onScreen,
		hidden = hidden, -- 敵を隠している窓の名前（隠れていなければ false）
		point = point, -- 敵が映っている位置（画面の割合）
		actor = actor, -- 主人公が映っている位置と隠れているか
		enemyHeight = extents and screenHeight(extents.enemyPos, extents.enemy) or 0,
		actorHeight = extents and screenHeight(extents.actorPos, extents.actor) or 0,
		roll = math.abs(cam.CFrame.RightVector.Y), -- 傾き（0 なら水平）
		compact = U.Screen.compact == true, -- 小さい画面の配置か
		stage = stage and stage.id or nil, -- 戦っている場所（無ければ nil）
		stageExists = workspace:FindFirstChild("BattleStage") ~= nil,
		copies = stage and (stage.actor ~= nil and stage.enemy ~= nil) or false,
		allies = (stage and stage.actor) and #stage.actor:GetChildren() or 0, -- 並んでいる味方の数
		foes = (stage and stage.enemy) and #stage.enemy:GetChildren() or 0, -- 並んでいる敵の数
		alliesWithOutfit = (function() -- 装飾品（RPGOutfit）が付いている味方の数
			local n = 0
			for _, m in ipairs((stage and stage.actor) and stage.actor:GetChildren() or {}) do
				if m:FindFirstChild("RPGOutfit") then
					n += 1
				end
			end
			return n
		end)(),
		humanoidAllies = (function() -- そのうち人型（Humanoid がある）の数
			local n = 0
			for _, m in ipairs((stage and stage.actor) and stage.actor:GetChildren() or {}) do
				if m:FindFirstChildOfClass("Humanoid") then
					n += 1
				end
			end
			return n
		end)(),
	}
end

function BattleCamera.init()
	local Kit = U.Kit
	local gui = U.Screen.gui
	local function bar(name, anchorY, posY)
		return Kit.make("Frame", {
			Name = name,
			AnchorPoint = Vector2.new(0, anchorY),
			Position = UDim2.new(0, -300, posY, posY == 0 and -300 or 300),
			Size = UDim2.new(1, 600, 0, 300),
			BackgroundColor3 = Color3.new(0, 0, 0),
			BorderSizePixel = 0,
			Visible = false,
			ZIndex = 95,
		}, gui)
	end
	topBar = bar("EncounterTop", 0, 0)
	bottomBar = bar("EncounterBottom", 1, 1)
	flash = Kit.make("Frame", {
		Name = "EncounterFlash",
		Size = UDim2.new(1, 600, 1, 600),
		Position = UDim2.fromOffset(-300, -300),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 96,
	}, gui)
end

return BattleCamera
