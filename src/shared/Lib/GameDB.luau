-- ゲームのデータベース（Data/ の Actor・Items・Weapons・Armors・Skills・States）を読み込んで返す。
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
db.actor = require(Data:WaitForChild("Actor"))

for _, id in ipairs(db.duplicates) do
	warn(
		("[GameDB] 道具・武器・防具の Id「%s」が重なっている。持ち物では区別できない"):format(
			id
		)
	)
end

return db
