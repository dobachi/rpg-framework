-- クエストの進み具合を扱う部品（受注・報告はイベントのコマンド StartQuest・CompleteQuest から呼ぶ）
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local S = require(script.Parent)
local QuestDefs = require(ReplicatedStorage:WaitForChild("RPG"):WaitForChild("Data"):WaitForChild("Quests"))

local Quests = {}

local indexById = {}
for i, q in ipairs(QuestDefs) do
	indexById[q.Id] = i
end

-- クエストの順番（1から）。知らない Id なら nil
function Quests.indexOf(questId)
	return indexById[questId]
end

-- そのクエストを受注済み（または完了済み）か
function Quests.isUnlocked(player, questId)
	local idx = indexById[questId]
	if not idx then
		return true
	end
	local cur = player:GetAttribute("QuestIndex")
	return cur > idx or (cur == idx and player:GetAttribute("QuestState") ~= "none")
end

-- クエストの状態: "none" 受注前 / "active" 進行中 / "ready" 報告待ち / "done" 完了
function Quests.stateOf(player, questId)
	local idx = indexById[questId]
	if not idx then
		return "none"
	end
	local cur = player:GetAttribute("QuestIndex")
	if idx < cur then
		return "done"
	elseif idx == cur then
		return player:GetAttribute("QuestState")
	end
	return "none"
end

-- 受注する（いまの順番のクエストで、受注前のときだけ）。受けたらクエストの定義を返す
function Quests.start(player, questId)
	local idx = indexById[questId]
	if not idx or idx ~= player:GetAttribute("QuestIndex") or player:GetAttribute("QuestState") ~= "none" then
		return nil
	end
	player:SetAttribute("QuestCount", 0)
	player:SetAttribute("QuestState", "active")
	return QuestDefs[idx]
end

-- 報告する（報告待ちのときだけ）。報酬を渡して次のクエストへ進め、出す文章の行を返す
function Quests.complete(player, questId)
	local idx = indexById[questId]
	if not idx or idx ~= player:GetAttribute("QuestIndex") or player:GetAttribute("QuestState") ~= "ready" then
		return nil
	end
	local q = QuestDefs[idx]
	local lines = {}
	if q.RewardGold > 0 then
		S.PlayerData.setGold(player, player:GetAttribute("Gold") + q.RewardGold)
		table.insert(lines, ("%d ゴールドをもらった！"):format(q.RewardGold))
	end
	if q.RewardExp > 0 then
		table.insert(lines, ("経験値を %d もらった！"):format(q.RewardExp))
		S.PlayerData.addExp(player, q.RewardExp, lines)
	end
	player:SetAttribute("QuestIndex", idx + 1)
	player:SetAttribute("QuestState", "none")
	player:SetAttribute("QuestCount", 0)
	return lines
end

-- 敵を倒したとき。進行中のクエストの目標なら数を進め、達成したら log に一行足す
function Quests.onEnemyDefeated(player, enemyType, log)
	local q = QuestDefs[player:GetAttribute("QuestIndex")]
	if q and player:GetAttribute("QuestState") == "active" and q.Target == enemyType then
		local count = math.min(q.Count, player:GetAttribute("QuestCount") + 1)
		player:SetAttribute("QuestCount", count)
		if count >= q.Count then
			player:SetAttribute("QuestState", "ready")
			table.insert(
				log,
				("クエスト「%s」達成！ %sに報告しよう。"):format(q.Title, q.Giver or "依頼人")
			)
		end
	end
end

return Quests
