-- クライアントの入口。画面の部品（UI）を読み込んで起動するだけ。
-- 画面は表示と入力だけを受け持ち、計算や判定はすべてサーバーが行う
require(script.Parent:WaitForChild("UI")).start()
