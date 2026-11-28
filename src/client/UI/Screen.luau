-- 画面のおおもと（ScreenGui "RPG"）と、画面の大きさの区分
local Players = game:GetService("Players")

local U = require(script.Parent)

local Screen = {}

-- 画面が小さい（スマホなど）ときは true。Layout が決める
Screen.compact = false

function Screen.init()
	-- ウィンドウは画面の安全領域（ノッチなどを避けた範囲）に置くが、
	-- 戦闘の暗い背景は画面の端まで塗りたいので、安全領域の外にも描けるようにしておく
	Screen.gui = U.Kit.make("ScreenGui", {
		Name = "RPG",
		ResetOnSpawn = false,
		IgnoreGuiInset = false,
		ClipToDeviceSafeArea = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	}, Players.LocalPlayer:WaitForChild("PlayerGui"))
end

-- 検証用に、出した演出の回数を数える（gui の属性 Fx_<名前>）
function Screen.countFx(name)
	local gui = Screen.gui
	gui:SetAttribute("Fx_" .. name, (gui:GetAttribute("Fx_" .. name) or 0) + 1)
end

return Screen
