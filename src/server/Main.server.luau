-- サーバーの入口。部品（Services）を読み込んで起動するだけ
local ServerScriptService = game:GetService("ServerScriptService")

require(ServerScriptService:WaitForChild("Services")).start()
