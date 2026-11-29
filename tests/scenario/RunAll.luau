-- シナリオ検証をまとめて流す（Studio のテストプレイ中に Server で実行）。
--   return require(game.ServerStorage.ScenarioTests.RunAll)()            … 全部
--   return require(game.ServerStorage.ScenarioTests.RunAll)({ "Save" })  … 指定したものだけ
--   return require(game.ServerStorage.ScenarioTests.RunAll)(nil, { reverse = true })  … 逆の順番（順番に左右されないかを調べる）
-- 基本部品の検証（この ScenarioTests の中）と、ゲームの検証（ServerStorage.GameTests の中）を流す。
-- ゲームの検証は GameTests.Suites が { Order = { 名前… }, beforeEach = function(H) … end } を返す。
-- 結果は「n 項目中 FAIL m」と、FAIL の行の一覧（全行は出力ウィンドウ）
local ServerStorage = game:GetService("ServerStorage")

local Harness = require(script.Parent.Harness)

-- 基本部品の検証
local FRAMEWORK = { "EventsCore" }

local GameTests = ServerStorage:FindFirstChild("GameTests")
local GameSuites = GameTests and GameTests:FindFirstChild("Suites") and require(GameTests.Suites) or { Order = {} }

local ORDER = table.clone(FRAMEWORK)
for _, name in ipairs(GameSuites.Order) do
	table.insert(ORDER, name)
end

return function(names, opts)
	names = table.clone(names or ORDER)
	if opts and opts.reverse then
		for i = 1, math.floor(#names / 2) do
			names[i], names[#names + 1 - i] = names[#names + 1 - i], names[i]
		end
	end
	local total, fails, lines = 0, {}, {}
	local started = os.clock()
	for _, name in ipairs(names) do
		local suite = script.Parent:FindFirstChild(name) or (GameTests and GameTests:FindFirstChild(name))
		local H = Harness.new(name)
		-- 前の検証の影響を受けないように、世界と画面を元に戻し、はじめの状態にする
		H.clean()
		if GameSuites.beforeEach then
			GameSuites.beforeEach(H)
		end
		local ok, err = pcall(function()
			assert(suite, "検証 " .. name .. " が見つからない")
			require(suite)(H)
		end)
		if not ok then
			H.check("(suite error)", false, tostring(err))
		end
		for _, r in ipairs(H.results) do
			total += 1
			local line = (r.ok and "PASS " or "FAIL ") .. r.text
			table.insert(lines, line)
			if not r.ok then
				table.insert(fails, line)
			end
		end
		H.clean()
	end
	for _, l in ipairs(lines) do
		print("[Scenario] " .. l)
	end
	local summary = ("%d checks, %d FAIL (%.0fs)"):format(total, #fails, os.clock() - started)
	print("[Scenario] " .. summary)
	return summary .. (#fails > 0 and ("\n" .. table.concat(fails, "\n")) or "")
end
