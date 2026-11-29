-- サーバーの部品の登録簿。Main.server.luau が start() を呼ぶ。
-- 各部品は `local S = require(script.Parent)` でこの表を受け取り、ほかの部品を S.<名前> で呼ぶ
-- （部品同士で直接 require し合うと循環してしまうため、実際に呼ぶときに引く）
local Services = {}

-- 読み込みと起動の順番。前の部品が作ったもの（マップなど）を後の部品が使う
local ORDER = {
	"World", -- マップを組み立てる
	"SaveService",
	"GameState", -- フラグ・変数・セルフフラグ
	"PlayerData",
	"Party", -- 仲間（顔ぶれ・加える・外す。docs/PARTY.md）
	"Followers", -- 仲間の姿をフィールドに出し、主人公の後ろをついて歩かせる
	"Areas", -- 地域（名前・移動・全滅したときに戻る場所）
	"States", -- 状態（毒・眠りなど）
	"Abilities", -- 技と道具を使う（戦闘・フィールド）
	"Enemies",
	"Battle",
	"Quests",
	"Story",
	"Town",
	"FieldMenu", -- フィールドのメニュー（道具・呪文・装備）
	"EquipLooks", -- 装備の見た目をキャラに付ける
	"HeroLook", -- 主人公の見た目（ちびキャラの体型・装飾品）
	"Events", -- イベント（会話・依頼・お店・宿屋など。中身は Data/Events）
	"Debug",
	"TestHook",
}

function Services.start()
	for _, name in ipairs(ORDER) do
		Services[name] = require(script:WaitForChild(name))
	end
	for _, name in ipairs(ORDER) do
		local service = Services[name]
		if type(service) == "table" and service.init then
			service.init()
		end
	end
end

return Services
