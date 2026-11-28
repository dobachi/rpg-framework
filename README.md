# rpg-framework

Roblox でコマンド選択式の RPG を作るための基本部品。RPG ツクールと同じ考え方で、ゲームの中身（イベント・敵・アイテム・クエスト）をデータとして書き、この部品がそれを動かす。

- データベース（主人公・技・道具・武器・防具・状態・敵・お店・地域。効果と特徴の形）と持ち物・装備
- 戦闘（戦う・呪文・道具・防御・逃げる、敵の技、状態、ボスのため攻撃、全滅と復活）・セーブ（補正つき）・レベルと能力値
- フィールドのメニュー（道具・呪文・装備・強さ）、地域の名前と移動
- イベント（ページと出現条件・Talk/Touch/Autorun・コマンド・コモンイベント・フラグ／変数／セルフフラグ）と会話窓
- 画面（HUD・クエスト表示・お店・お知らせ・エンディング・小さい画面への対応）
- デバッグ（途中のフェーズから遊ぶ・最強モード）と検証の仕組み（単体テスト・シナリオの検証）
- シナリオを人と AI で育てる書き方のルールと、検査・話の地図の道具

ゲームの名前やセリフはここに書かない（`tools/framework_names.py` で調べる）。

## 中身

| パス | 内容 |
|---|---|
| `src/shared/Lib/` | 純粋な計算と判定（単体テストあり） |
| `src/server/` | サーバーの入口と部品（`Services/`） |
| `src/client/` | クライアントの入口と画面の部品（`UI/`） |
| `tests/unit/` | 単体テスト（Roblox 公式スキルの組み込みテスト環境） |
| `tests/scenario/` | 検証の仕組み（Harness・ClientAgent・RunAll）とイベントの仕組みの検証 |
| `docs/` | 設計（ARCHITECTURE.md）・データベースの書き方（DATABASE.md）・イベントの書き方（EVENTS.md）・シナリオの書き方のルール（SCENARIO_RULES.md） |
| `tools/` | `check.sh`（この部品の検査）・`framework_names.py`（ゲーム固有の名前の検査）・`scenario.py`（シナリオの検査と話の地図） |

## ゲームでの使い方

ゲームのリポジトリに git submodule で取り込み（例 `framework/`）、Rojo の `default.project.json` で次のように配置する。

| Studio 上の場所 | 基本部品 | ゲームが用意するもの |
|---|---|---|
| `ReplicatedStorage.RPG.Lib` | `src/shared/Lib` | |
| `ReplicatedStorage.RPG.Config` | | 数値（ModuleScript） |
| `ReplicatedStorage.RPG.Data` | | Actor・Skills・Items・Weapons・Armors・States・Enemies・Shops・Areas・Quests・Events・CommonEvents・Story・Debug（書き方は docs/DATABASE.md・EVENTS.md） |
| `ReplicatedStorage.RPG.Remotes` | | RemoteEvent（BattleStart・BattleCommand・BattleUpdate・BattleEnd・ShopOpen・ShopBuy・Notice・Ending・EndingDone・DebugJump・DebugAction・EventMessage・EventReply）と RemoteFunction（MenuAction） |
| `ServerScriptService.Main`・`Services` | `src/server/Main.server.luau`・`src/server/Services` | |
| `ServerScriptService.Map` | | `Build(parent)` でマップを作るモジュール。敵は workspace の `Enemies` フォルダに置く |
| `StarterPlayerScripts.Main`・`UI` | `src/client/Main.client.luau`・`src/client/UI` | |
| `ServerStorage.UnitTest`・`ScenarioTests` | `tests/unit`・`tests/scenario` | |
| `ServerStorage.GameTests` | | ゲームの検証。`Suites.luau` が `{ Order = {…}, beforeEach = function(H) … end }` を返す |

実際の例は [roblox-rpg](https://github.com/dobachi/roblox-rpg) を参照。

## 直すとき

ゲームのリポジトリの `framework/` で直してコミット・プッシュし、ゲーム側で submodule の版を進めてコミットする。
直した後は、ゲーム側で `scripts/check.sh`・単体テスト・`RunAll` を通す。

## ライセンス

MIT License（`LICENSE`）
