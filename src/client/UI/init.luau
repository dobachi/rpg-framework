-- 画面の部品の登録簿。Main.client.luau が start() を呼ぶ。
-- 各部品は `local U = require(script.Parent)` でこの表を受け取り、ほかの部品を U.<名前> で呼ぶ
local UI = {}

-- 起動の順番。前の部品が作った画面（HUD など）を後の部品が使う
local ORDER = {
	"Kit", -- 部品づくりの道具（起動処理なし）
	"Screen", -- 画面のおおもと（ScreenGui）
	"Hud",
	"QuestTracker",
	"BattleStage", -- 戦闘の場所（ゲームの Stages を画面の中だけに作る）
	"BattleCamera", -- 戦闘の切り替わりの演出・カメラ・背景のぼかし
	"BattleScreen",
	"Notice",
	"Shop",
	"MessageWindow", -- 会話窓（イベント）
	"MenuScreen", -- フィールドのメニュー（道具・呪文・装備・強さ）
	"AreaBanner", -- 地域の名前と、移動のときの暗転
	"Layout",
	"DebugPanel",
	"Ending",
}

function UI.start()
	for _, name in ipairs(ORDER) do
		UI[name] = require(script:WaitForChild(name))
	end
	for _, name in ipairs(ORDER) do
		local part = UI[name]
		if type(part) == "table" and part.init then
			part.init()
		end
	end
end

return UI
