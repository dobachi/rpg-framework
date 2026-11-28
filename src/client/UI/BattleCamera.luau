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
local target = nil -- カメラが見ている点

-- 切り替わりの演出。幕が閉じきったところで onCovered を呼び（幕の裏で画面を切り替える）、幕を開けて戻る（約 1 秒）
function BattleCamera.transition(onCovered)
	U.Screen.countFx("encounter")
	flash.Visible = true
	flash.BackgroundTransparency = 0.1
	TweenService:Create(flash, TweenInfo.new(0.25), { BackgroundTransparency = 1 }):Play()
	task.wait(0.12)
	topBar.Visible, bottomBar.Visible = true, true
	local closed = UDim2.new(1, 600, 0.5, 300)
	local info = TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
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

-- 戦闘のカメラにする。enemy は敵のモデル（無ければ前を映す）
function BattleCamera.start(enemy)
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not root then
		return
	end
	local cam = workspace.CurrentCamera
	local p = root.Position
	local e, size
	if enemy and enemy.Parent then
		local cf, ext = enemy:GetBoundingBox()
		e, size = cf.Position, math.max(ext.X, ext.Y, ext.Z)
	else
		e, size = p + root.CFrame.LookVector * 10, 4
	end
	local flat = Vector3.new(e.X - p.X, 0, e.Z - p.Z)
	local dir = flat.Magnitude > 0.01 and flat.Unit or root.CFrame.LookVector
	local right = dir:Cross(Vector3.yAxis)
	-- 横から（少し主人公側・少し上から）二人を映す。主人公は画面の左、敵は右に来る。
	-- 二人の真ん中を見るので、上の HUD と下の戦闘の窓のあいだに収まる
	local mid = (p + e) / 2 + dir * 0.8
	local compact = U.Screen.compact
	local dist = (14 + size * 1.6) * (compact and 1.3 or 1) -- 離れて映し、頭が上の HUD に隠れないようにする
	local pos = mid + right * dist - dir * (dist * 0.35) + Vector3.yAxis * (1.5 + size * 0.25)
	-- 二人を画面のどこに映すか（横・縦の割合）。広い画面は HUD と戦闘の窓のあいだ（真ん中）。
	-- 小さい画面はそのあいだがほとんど無いので、空いている右上に映す
	local sx, sy = 0.5, 0.52
	if compact then
		sx, sy = 0.72, 0.24
	end
	local vp = cam.ViewportSize
	local tanV = math.tan(math.rad(cam.FieldOfView / 2))
	local tanH = tanV * (vp.X / math.max(vp.Y, 1))
	-- 真ん中を見る向きから、二人がその点に来るように、左右（ヨー）と上下（ピッチ）だけ回す（傾けない）
	local look = CFrame.lookAt(pos, mid).LookVector
	local yaw = math.atan2(-look.X, -look.Z) + math.atan((sx - 0.5) * 2 * tanH)
	local pitch = math.asin(math.clamp(look.Y, -1, 1)) - math.atan((0.5 - sy) * 2 * tanV)
	home = CFrame.new(pos) * CFrame.fromEulerAnglesYXZ(pitch, yaw, 0)
	target = e
	cam.CameraType = Enum.CameraType.Scriptable
	cam.CFrame = home
	if not dof then
		dof = Instance.new("DepthOfFieldEffect")
		dof.Name = "BattleBlur"
		dof.NearIntensity = 0
		dof.FarIntensity = 0.7
		dof.InFocusRadius = 10 + size
		dof.Parent = Lighting
	end
	dof.FocusDistance = (home.Position - e).Magnitude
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
	home, target = nil, nil
	if dof then
		dof:Destroy()
		dof = nil
	end
	local cam = workspace.CurrentCamera
	if cam.CameraType == Enum.CameraType.Scriptable then
		cam.CameraType = Enum.CameraType.Custom
	end
end

-- いまの様子（検証用）: カメラの種類・敵の方を向いているか（向きの内積）・ぼかし・
-- 敵の位置が画面の中にあるか、戦闘の窓や HUD に隠れていないか
function BattleCamera.state()
	local cam = workspace.CurrentCamera
	local onScreen, hidden = false, false :: any
	local point = Vector2.zero
	if target then
		local v, inView = cam:WorldToViewportPoint(target)
		onScreen = inView
		local gui = U.Screen.gui
		local pt = Vector2.new(v.X, v.Y) - gui.AbsolutePosition
		point = Vector2.new(pt.X / gui.AbsoluteSize.X, pt.Y / gui.AbsoluteSize.Y)
		local battle = U.BattleScreen.frame
		for _, w in ipairs({ battle.Message, battle.Commands, battle.EnemyWin, U.Hud.panel }) do
			if w.Visible then
				local a, s = w.AbsolutePosition - gui.AbsolutePosition, w.AbsoluteSize
				if pt.X >= a.X and pt.X <= a.X + s.X and pt.Y >= a.Y and pt.Y <= a.Y + s.Y then
					hidden = w.Name
				end
			end
		end
	end
	local dot = 0
	if target then
		dot = cam.CFrame.LookVector:Dot((target - cam.CFrame.Position).Unit)
	end
	return {
		active = active,
		cameraType = cam.CameraType.Name,
		lookDot = dot,
		blur = Lighting:FindFirstChild("BattleBlur") ~= nil,
		onScreen = onScreen,
		hidden = hidden, -- 隠している窓の名前（隠れていなければ false）
		point = { x = point.X, y = point.Y }, -- 敵が映っている位置（画面の割合）
		roll = math.abs(cam.CFrame.RightVector.Y), -- 傾き（0 なら水平）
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
