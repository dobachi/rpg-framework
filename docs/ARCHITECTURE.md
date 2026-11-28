# RPG フレームワーク設計

長いシナリオを作っていくために、ゲームの「仕組み（フレームワーク）」と「中身（データ）」を分ける。
シナリオを書く人は、データ（イベント・会話・クエスト・アイテム・敵・マップ）を足すだけで新しい場面を作れるようにする。

**方針：独自の工夫より、世の中で定着している標準的な作り（ベストプラクティス）をまず採用する。**
ゲームの作りは RPG ツクールとポケモン（逆コンパイル版）の方式、Roblox の作りは公式ドキュメントと広く使われている道具に合わせる。

## 1. 既存のフレームワークを使うか（2026-11-28 調査）

| 候補 | 内容 | 判断 |
|---|---|---|
| Roblox 向け RPG フレームワーク各種（[Roblox-RPG-Framework](https://github.com/businesstafsm-wq/Roblox-RPG-Framework)、[voidmeld/play](https://github.com/voidmeld/play)、[openluau-toolkit](https://github.com/Domo-Interactive/openluau-toolkit)） | 戦闘・持ち物・クエスト・会話をまとめたもの | 使わない。作成から数週間・スター 0〜1 で実績がない。多くは MMORPG／アクション向け |
| [Knit](https://github.com/Sleitnick/Knit) | 部品の整理用フレームワーク | 使わない。2024 年にアーカイブ（保守終了） |
| [Nevermore](https://github.com/Quenty/NevermoreEngine) | 大規模な汎用ライブラリ群 | 使わない。巨大で RPG 固有の部品はない |
| [Dialogue Maker](https://github.com/DialogueMaker/plugin) | 会話を作るプラグイン | 使わない。Studio 上のインスタンスで会話を作る方式で、コードを正本にする方針と合わない |
| [ProfileStore](https://github.com/MadStudioRoblox/ProfileStore) | セーブ（セッションロック付き） | **公開するときに採用する**。ProfileService の作者が後継として勧めている定番 |

結論：RPG の仕組みは自作する。ただし**設計は下の標準的な作りに合わせ**、汎用の部品（セーブなど）は定番のものを取り込む。

## 2. 参考にする標準的な作り

### 2.1 シナリオとイベント（RPG ツクールのイベント方式）

RPG ツクール（[公式ヘルプ：イベントの設定](https://rpgmakerofficial.com/product/MZ_help-en/01_09_03.html)）とポケモン（[pokeemerald のスクリプト](https://github-wiki-see.page/m/pret/pokeemerald/wiki/The-Basics-of-Scripting)）は、ほぼ同じ考え方でシナリオを作っている。これに合わせる。

| 標準の考え方 | 内容 | このゲームでの名前 |
|---|---|---|
| スイッチ／フラグ | ゲーム全体で使う ON/OFF（例：橋が直った） | Flags（保存する） |
| 変数 | ゲーム全体で使う数（例：倒したゴブリンの数） | Vars（保存する） |
| セルフスイッチ | そのイベントだけの ON/OFF（例：この宝箱は開けた） | SelfFlags（イベントごと・保存する） |
| 一時変数 | 地域を移ると消える数（ポケモンの VAR_TEMP） | TempVars（保存しない） |
| イベントとページ | 1つのイベントに複数のページ。ページごとに出現条件があり、**条件を満たす中で一番番号の大きいページ**が有効になる | Event / Page |
| 出現条件 | スイッチ ON・変数が○以上・セルフスイッチ ON・アイテムを持っている…を **すべて満たす**（AND） | Conditions |
| きっかけ（トリガー） | 話しかける（決定キー）・触れる・自動で始まる・並行して動く | Trigger：Talk／Touch／Autorun／Parallel |
| イベントコマンド | 文章を表示・選択肢・条件分岐・スイッチ操作・変数操作・アイテム増減・お金増減・戦闘・回復・移動・待つ… | Commands |
| コモンイベント | どこからでも呼べる共通の命令の列 | CommonEvents |
| マップのスクリプト | 地域に入ったとき・読み込んだときに動く | Area の OnEnter |
| 座標イベント | その場所を**自分で歩いて踏んだ**ときに動く | 範囲トリガー（Region） |
| 選択肢の結果 | はい／いいえの結果を決まった変数に入れて、条件分岐で使う（ポケモンの VAR_RESULT） | Result |

会話の書き方は Yarn Spinner と同じく、「文章」と「ゲームへの命令（コマンド）」を分け、変数の保存はゲーム側が受け持つ形にする。

### 2.2 データベース（RPG ツクールのデータベース）

RPG ツクールは、ゲームの中身を種類ごとの表（データベース）で管理している（[公式ヘルプ：データベース](https://rpgmakerofficial.com/product/MZ_help-en/01_08.html)）。同じ分け方にする。

| 表 | 内容 |
|---|---|
| Actors（主人公）・Classes（職業） | 初期値と成長（レベルごとの能力値） |
| Skills（技・呪文） | 消費 MP・対象・効果・ダメージ計算式 |
| Items（道具）・Weapons（武器）・Armors（防具） | 値段・効果・装備したときの能力の増減 |
| Enemies（敵）・Troops（敵の群れ） | 能力・報酬・行動パターン、どの敵が一緒に出るか |
| States（状態異常） | 毒・眠り など |
| Terms（用語） | 画面に出す言葉（「戦う」「逃げる」など） |

能力の増減は、RPG ツクールの **Traits（特徴：装備や状態が持つ能力の補正）** と **Effects（使用効果：道具や技を使ったときの効果）** の形にそろえ、新しい種類を足しやすくする。

### 2.3 Roblox の作り（公式ドキュメントと定番の道具）

| 項目 | 標準的なやり方 | このゲームでの扱い |
|---|---|---|
| 信頼の置き方 | サーバーが正しい状態を持ち、クライアントから来たものは**すべて疑って確かめる**。回数制限もかける（[公式：クライアントとサーバーの境界](https://create.roblox.com/docs/scripting/security/client-server-boundary)、[公式：セキュリティ](https://create.roblox.com/docs/scripting/security/security-tactics)） | 今の方針を続ける。RemoteEvent の受け口で型・範囲・状況・回数を確かめる部品を用意する |
| RemoteEvent の向き | クライアント→サーバー用とサーバー→クライアント用を分ける（逆向きに使われたら不正の合図） | 名前と定義を分ける |
| スクリプトの構成 | Script と LocalScript は1つずつにして、残りは ModuleScript にする（シングルスクリプト構成）。1つのモジュールは1つの役目（[公式：コードの再利用](https://create.roblox.com/docs/scripting/module)） | Main.server / Main.client から部品を読み込む |
| 型 | Luau の型チェック（strict） | 新しく書く部品は `--!strict` にする |
| 道具 | Rojo（同期）・Rokit（道具のバージョン固定）・Selene（静的チェック）・StyLua（整形）・luau-lsp（型チェック）・Wally（パッケージ） | 段階 R0 で入れる |
| テスト | Jest-Lua（Roblox 社内で使われている）。Studio で動かすのに特別な設定が要る場合は、Roblox 公式スキルの組み込みテスト環境にする | 段階 R0 で決める |
| セーブ | ProfileStore（セッションロック） | 公開するときに SaveService の裏側を差し替える |

## 3. 層の分け方

```
ゲーム本体（ゲームごとのリポジトリ）
  データ（中身）   src/game/Data/       … データベース（主人公・技・道具・武器防具・敵・群れ・状態異常・用語）、
                                          イベント・会話・コモンイベント・クエスト・地域・フェーズ
                                          シナリオを書くときに触るのはここだけ
                   src/game/Config.luau … 調整用の数値
                   src/game/Map.luau    … マップの配置と組み立て
基本部品（このリポジトリ。ゲームから git submodule で取り込む）
  フレームワーク   src/shared/Lib/       … 純粋な計算と判定（能力値・ダメージ・条件・所持品）。単体テストする
                   src/server/Services/ … サーバーの部品（プレイヤー・セーブ・フラグ・イベント実行・戦闘・敵・地域…）
                   src/client/UI/       … 画面の部品（ウィンドウ・HUD・戦闘画面・会話窓・選択肢・メニュー…）
  組み立て         src/server/Main.server.luau / src/client/Main.client.luau … 部品を読み込んで起動するだけ
```

- 基本部品にはゲーム固有の名前（敵・人物・地名・セリフ）を書かない。`tools/framework_names.py` で調べる

- サーバーの部品は `Services` という登録簿を通して互いを呼ぶ（循環 require を避ける）
- 計算と判定は `Lib` の純粋関数にして単体テストで確かめる。シナリオ全体は今までどおり `tests/` の検証スクリプトで確かめる

## 4. 進め方（段階）

各段階はゴールをすべて満たしてから次へ進む。ゴールの詳細と結果は ゲームのリポジトリの `docs/PLAN.md` に書く。

0. **段階 R0：開発の道具をそろえる** … Rokit・Selene・StyLua・luau-lsp・テストの仕組み
1. **段階 R：構成の整理（動きは変えない）** … 部品に分け、データを `Data/` に移す。今までの検証がすべて PASS
2. **段階 B：イベントの仕組み** … Flags・Vars・SelfFlags、イベント（ページ・条件・トリガー）、コマンド、会話窓（名前・ページ送り・はい／いいえ）、コモンイベント。村長・道具屋・宿屋をイベントで作り直す
3. **段階 S：データベースと戦闘・世界** … 技・道具・武器防具・状態異常（特徴と使用効果）、敵と群れ、戦闘コマンドのメニュー、地域と移動・範囲トリガー
