-- ゲームのデータベース（Data/ の Actors・Items・Weapons・Armors・Skills・States）を読み込んで返す。
-- db.actors は主人公と仲間（Id → 定義）、db.leader は主人公の Id（Config.LeaderActor）、db.actor は主人公の定義
-- サーバーとクライアントの両方から使う。表をまたいで Id が重なっていたら警告する
local Database = require(script.Parent.Database)

local Data = script.Parent.Parent:WaitForChild("Data")

local function optional(name)
	local m = Data:FindFirstChild(name)
	return m and require(m) or {}
end

local db = Database.build({
	Items = optional("Items"),
	Weapons = optional("Weapons"),
	Armors = optional("Armors"),
	Skills = optional("Skills"),
	States = optional("States"),
}) :: any
-- 主人公と仲間
local Config = require(script.Parent.Parent:WaitForChild("Config"))
db.leader = Config.LeaderActor or "Hero"
db.actors = require(Data:WaitForChild("Actors"))
db.actor = db.actors[db.leader]
assert(db.actor, ("[GameDB] 主人公 %s が Data/Actors に無い"):format(db.leader))

for _, id in ipairs(db.duplicates) do
	warn(
		("[GameDB] 道具・武器・防具の Id「%s」が重なっている。持ち物では区別できない"):format(
			id
		)
	)
end

return db
