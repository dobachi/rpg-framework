-- 地域（マップ）の組み立て。起動時に Map モジュールでマップを作る（すでにあるフォルダは作らない）
local ServerScriptService = game:GetService("ServerScriptService")

local World = {}

function World.init()
	local Map = require(ServerScriptService:WaitForChild("Map"))
	local built = Map.Build(workspace)
	if #built > 0 then
		print("[MapBuilder] 作成: " .. table.concat(built, ", "))
	end
end

return World
