-- プレイヤーデータの保存と読み込み（DataStore）。
-- DataStore が使えない環境（未公開の place、Studio の API アクセスがオフ）では、
-- メモリ上の保存先に切り替える。この場合はサーバーが終わると消える。
local DataStoreService = game:GetService("DataStoreService")

local SaveService = {}

local STORE_NAME = "PlayerData_v1"
local MAX_RETRIES = 3

-- 保存する属性と、その型
SaveService.Fields = {
	Level = "number",
	Exp = "number",
	Gold = "number",
	Weapon = "string",
	Armor = "string",
	Respawn = "string", -- 全滅したときに戻る場所
	QuestIndex = "number",
	QuestState = "string",
	QuestCount = "number",
	Kills = "number", -- 倒した敵の数
	Cleared = "boolean", -- エンディングを見たか
}

local store = nil -- DataStore（使えないときは nil）
local memory = {} -- 代わりの保存先
SaveService.Mode = "memory"

do
	local ok, result = pcall(function()
		local ds = DataStoreService:GetDataStore(STORE_NAME)
		-- 実際に1回読んで使えるか確かめる（未公開の place ではここで失敗する）
		ds:GetAsync("__probe")
		return ds
	end)
	if ok then
		store = result
		SaveService.Mode = "datastore"
	else
		warn(
			"[SaveService] DataStore が使えないため、メモリに保存します（サーバー終了で消えます）: "
				.. tostring(result)
		)
	end
end

local function keyFor(userId)
	return "u_" .. tostring(userId)
end

local function withRetry(fn)
	local lastErr
	for i = 1, MAX_RETRIES do
		local ok, result = pcall(fn)
		if ok then
			return true, result
		end
		lastErr = result
		task.wait(i) -- 1秒、2秒…と待って再試行
	end
	return false, lastErr
end

-- プレイヤーの属性から保存用のテーブルを作る
function SaveService.Snapshot(player)
	local data = { Version = 1 }
	for field, typ in pairs(SaveService.Fields) do
		local v = player:GetAttribute(field)
		if typeof(v) == typ then
			data[field] = v
		end
	end
	return data
end

-- 読み込み。データが無ければ nil を返す。失敗したら false, エラー を返す
function SaveService.Load(userId)
	local key = keyFor(userId)
	if not store then
		local d = memory[key]
		return true, d and table.clone(d) or nil
	end
	return withRetry(function()
		return store:GetAsync(key)
	end)
end

function SaveService.Save(userId, data)
	local key = keyFor(userId)
	if not store then
		memory[key] = table.clone(data)
		return true
	end
	return withRetry(function()
		store:UpdateAsync(key, function()
			return data
		end)
	end)
end

-- 検証用: 保存データを消す
function SaveService.Wipe(userId)
	local key = keyFor(userId)
	if not store then
		memory[key] = nil
		return true
	end
	return withRetry(function()
		store:RemoveAsync(key)
	end)
end

return SaveService
