# 検証（テスト）の書き方

この基本部品には、検証の土台が 2 つある。

| 種類 | 何を確かめるか | 置き場所 | 流し方 |
|---|---|---|---|
| 単体テスト | 計算だけの部品（`shared/Lib`）。Roblox の世界を使わない | 基本部品 `tests/unit/Cases`（ゲーム固有の計算はゲーム側） | Studio の Edit でも Play でも |
| シナリオ検証 | 実際に遊んだときの流れ（戦闘・会話・お店・画面の配置など） | 基本部品 `tests/scenario`（土台と共通の検証）、ゲーム `tests/game/scenario`（ゲームの検証） | Studio のテストプレイ中に Server で |

Rojo の構成（ゲームの `default.project.json`）で、`ServerStorage.UnitTest`・`ServerStorage.ScenarioTests`・
`ServerStorage.GameTests` に置く。ServerStorage はプレイヤーに届かないので、公開したゲームでは動かない。
サーバー側の操作の入り口 `Services/TestHook` も Studio でしか動かない。

## 1. 単体テスト

```lua
-- tests/unit/Cases/Foo_Test.luau
return function(t)
	local Foo = require(game:GetService("ReplicatedStorage").RPG.Lib.Foo)
	local expect = t.expect
	t.test("adds two numbers", function()
		expect.equal(Foo.add(1, 2), 3)
	end)
end
```

- `expect.equal(実際, 期待)`・`expect.truthy(値)`・`expect.falsy(値)`
- 流す: `require(game.ServerStorage.UnitTest.RunUnitTest)(nil, 5)`（1 つ目は名前の絞り込み、2 つ目は 1 件の制限秒数）。
  出力ウィンドウに `[SUMMARY] n run, n passed, 0 failed`
- Edit で続けて流すと、`require` が前の中身を覚えていて新しいテストが流れないことがある。そのときはテストプレイの Server で流す

## 2. シナリオ検証

### 2.1 書き方

```lua
-- tests/game/scenario/Foo.luau（ゲームの検証）。function(H) を返す
return function(H)
	local p = H.player
	H.battleNear("Slime")                      -- スライムの近くに立って戦闘を始める
	H.client("fire", "attack")                 -- 検証係に「戦う」を押してもらう
	H.check("F1 enemy took damage", H.hook("state").enemyHP < 20)
	H.endBattle()
end
```

ゲームの `tests/game/scenario/Suites.luau` の `Order` に名前を足すと、まとめて流すときに入る。

### 2.2 H（検証の進め役、`Harness`）

| 使い方 | 中身 |
|---|---|
| `H.player` | 検証に使うプレイヤー（テストプレイの 1 人目） |
| `H.check(id, 条件, 補足)` | PASS / FAIL を記録する。id は PLAN のゴールの番号から始める（例 `"B1 tapping advances"`） |
| `H.hook(操作, ...)` | サーバーの操作（`Services/TestHook` の actions）を呼ぶ |
| `H.client(操作, ...)` | クライアントの検証係（`ClientAgent`）に頼んで、結果を受け取る |
| `H.reset()` | セーブを消して、はじめの状態で読みなおす |
| `H.clean()` | 後片づけ（下の 2.4）をしてから `H.reset()`。RunAll が検証の前後に呼ぶ |
| `H.battleNear(敵, ずらし)` | 敵の近くに立って戦闘を始め、コマンドを押せるまで待つ |
| `H.endBattle()` | 戦闘を逃げたことにして終え、画面が閉じるまで待つ |
| `H.waitBattleEnd(秒)` | サーバーの戦闘が終わるまで待つ |

### 2.3 よく使う操作

サーバー（`H.hook`）:

| 操作 | 中身 |
|---|---|
| `battle` / `endBattle` / `state` / `setEnemyHP` | 戦闘を始める・終える・様子・敵の HP を変える |
| `talk` / `startEvent` / `currentEvent` / `abortEvent` | 会話（イベント）を始める・様子・やめる |
| `registerEvent` / `unregisterEvent` / `setReplyTimeout` | 検証用のイベントを足す・消す・待ち時間 |
| `count` / `setItem` / `equip` / `addExp` | 持ち物の数・持たせる・装備・経験値 |
| `flag` / `setFlag` / `var` / `selfFlag` | フラグと変数 |
| `addState` / `hasState` / `testStates` / `setEnemyStat` | 状態（毒・眠り）と敵の強さ |
| `save` / `reload` / `wipe` / `saveRaw` / `saveMode` | セーブ |
| `phase` / `debugAction` | デバッグのフェーズと操作 |
| `reviveEnemy` / `homeEnemies` / `resetWorld` | 敵を復活させる・家に戻す・後片づけ |

クライアント（`H.client`）:

| 操作 | 中身 |
|---|---|
| `fire` / `driver` | 戦闘のコマンドを送る・自動で送り続ける |
| `waitBattleReady` / `waitIdle` / `waitBattleClosed` | コマンドを押せるまで・画面が出し終わるまで・閉じるまで待つ。秒数 0 なら今の様子だけ |
| `subMenu` / `skip` / `skipCount` | 呪文・道具の一覧、メッセージを先に進める |
| `battleView` / `tryStage` / `hpColors` / `fx` | 戦闘のカメラと場所の様子、HP の色、演出の回数 |
| `dialogAuto` / `dialogLog` / `dialogState` / `dialogReply` / `dialogForge` | 会話窓（自動送り・記録・手で送る・偽の返事） |
| `menuOpen` / `menuPress` / `menuClose` / `menuState` / `menuRaw` | フィールドのメニュー |
| `buy` / `shopVisible` / `closeShop` | お店 |
| `layout` | 見えている窓の重なり・はみ出し・ボタンの高さ・文字のはみ出し |
| `endingCheck` / `endingClosed` / `endingDone` | エンディング |
| `resetUI` | 画面の後片づけ |

### 2.4 後片づけ（検証が順番に左右されないように）

RunAll は、各検証の前と後に `H.clean()` を呼ぶ。基本部品が次のことを保証する。

- サーバー（`resetWorld`）: 戦闘を終える・会話を止める・お店を閉じる・倒された敵をすべて復活させて家に戻す・
  クールダウンと一時的な属性（Downed・Warping・InEnding・DebugNoEncounter）を消す・動けるようにする・スポーン地点へ戻す
- クライアント（`resetUI`）: メニュー・お店・一覧を閉じる・会話窓を自動送りに戻す・戦闘の画面が出し終わるのを待つ・
  残ったカメラと戦闘の場所を戻す
- セーブを消して、はじめの状態で読みなおす

ゲームだけの準備が要るときは、`Suites.luau` に `beforeEach = function(H) … end` を書く。

順番に左右されないかは、逆の順番で流して確かめる（下の 2.5）。

### 2.5 流し方

テストプレイを始めて（`start_stop_play`）、Server で:

```lua
return require(game.ServerStorage.ScenarioTests.RunAll)()                          -- 全部
return require(game.ServerStorage.ScenarioTests.RunAll)({ "Save", "Town" })        -- 指定したものだけ
return require(game.ServerStorage.ScenarioTests.RunAll)(nil, { reverse = true })   -- 逆の順番
```

結果は「n checks, m FAIL」と FAIL の行。全部の行は出力ウィンドウ（`[Scenario]`）。
全部だと 6 分ほどかかる。MCP の呼び出しは 2 分ほどで裏に回るので、終わりの知らせを待つ。

いつ何を流すか（全部は 6 分かかるので、流しすぎない）:

| とき | 流すもの |
|---|---|
| ふだんの作業（1 つ直すごと） | 変えた所に関係する検証だけ（1〜2 分）と単体テスト |
| タスクを締めてコミットする前 | 全部（ふつうの順番） |
| 基本部品の検証の土台（後片づけ・RunAll・Harness）を変えたとき | 全部を、ふつうの順番と逆の順番で |
| 画面の配置を変えたとき | 上に加えて、スマホ（Galaxy A06）で Layout と戦闘の画面の検証 |

全部を流しているあいだは、ほかの検証（単体テストも）を同時に流さない。前の流れが終わってから次を流す。

スマホの画面で確かめるときは、テストプレイの前（Edit）に Device Simulator を設定する:
`StudioDeviceSimulatorService:SetDeviceAsync("samsung_galaxy_a06")` → `SetOrientationAsync(LandscapeLeft)`。
終わったら `StopSimulationAsync()`。

## 3. 気をつけること

- **状態は H.hook で変える**: execute_luau から直接 `require` した部品は、ゲームが使っている部品と別のもの（表が別）。
  サーバーの状態は `TestHook` の操作で変える
- **画面の部品は検証係から**: クライアントの execute_luau からは画面の部品に届かない。`H.client` を使う
- **待つ**: 戦闘の画面はサーバーより遅れて出る（切り替わりの演出・1 行ずつのメッセージ）。
  コマンドは `waitBattleReady` の後に送る。続けて判定するときは `waitIdle`
- **数字は幅を持たせる**: 自然回復・乱数でぴったりにならないものは「減った」「以上」で判定する
- **ステータスは直接書きかえない**: 再計算で戻る。`addExp` やデバッグの「最強モード」を使う
- **敵の近くで調べない**: 敵が寄ってくる（追いかける）ので、戦闘と関係ない検証は敵から離れた場所で行う。
  離れられないときは `player:SetAttribute("DebugNoEncounter", true)`（デバッグの「敵と戦わない」）。後片づけで戻る
- **見た目**: 数値で判定できないもの（並び・色合い）は `screen_capture` で確かめる
