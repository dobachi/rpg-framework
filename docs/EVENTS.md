# イベントの書き方

会話・クエストの受注・宿屋などは「イベント」として ゲームの `src/game/Data/Events.luau` に書く（基本部品の Events が読む）。
考え方は RPG ツクールと同じ（イベント → ページ → 出現条件 → コマンド）。コードを書かずにシナリオを足せる。

| ファイル | 書くもの |
|---|---|
| `src/game/Data/Events.luau` | イベント（だれに・どこで・何が起きるか） |
| `src/game/Data/CommonEvents.luau` | コモンイベント（いろいろなイベントから呼ぶ共通の流れ。例：宿屋） |
| `src/game/Data/Shops.luau` | お店の品ぞろえ |
| `src/game/Data/Quests.luau` | クエスト（題名・倒す敵と数・報酬） |
| `src/game/Data/Areas.luau` | 地域（Warp の行き先） |

道具・技・装備・状態・敵・地域の表の書き方は `DATABASE.md`。

## 1. イベント

```lua
Events.Sign = {                       -- キー（Sign）がイベントの Id。セルフフラグの持ち主にもなる
	Speaker = "",                     -- 会話窓に出す名前（"" なら名前なし）
	Trigger = "Talk",                 -- きっかけ（下の表）
	Target = "Scenery.SignBoard",     -- 話しかける相手（workspace からの道筋）
	Prompt = { Action = "読む", Object = "看板" },  -- 近づいたときの表示（省略可）
	Pages = {
		{ Commands = { { Text = "「この先、モンスター出没注意」" } } },
	},
}
```

### きっかけ（Trigger）

| Trigger | いつ始まるか | 必要なもの |
|---|---|---|
| `"Talk"` | 相手に近づいて「話す」（E キー・タップ） | `Target`。相手に ProximityPrompt が無ければ自動で付く |
| `"Touch"` | `Region` の範囲に入った瞬間（中にいる間は繰り返さない） | `Region = { Center = Vector3, Size = Vector3 }` |
| `"Autorun"` | 有効なページが変わったとき、自動で1回 | なし（ページの出現条件で決まる） |

戦闘中・エンディング中・全滅の復活待ち・別のイベント中は始まらない。イベントの間、プレイヤーは動けない。

## 2. ページと出現条件

`Pages` は上から 1, 2, 3… と番号が付く。**出現条件をすべて満たすページのうち、いちばん下のページ**が実行される（RPG ツクールと同じ）。
どのページも満たさなければ何も起きない。`Conditions` を省いたページは、いつでも満たす。

| 条件 | 意味 |
|---|---|
| `{ Flag = "名前" }` / `{ NotFlag = "名前" }` | フラグが ON / OFF |
| `{ Var = "名前", Min = 1, Max = 3 }` | 変数が Min 以上・Max 以下（片方だけでもよい） |
| `{ SelfFlag = "A" }` / `{ NotSelfFlag = "A" }` | このイベントのセルフフラグ（A〜D など）が ON / OFF |
| `{ Item = "Herb", Min = 2 }` | 持ち物（道具・武器・防具）を Min 個以上（省くと1個） |
| `{ Gold = 100 }` | お金が 100 以上 |
| `{ Level = 5 }` | レベルが 5 以上 |
| `{ Quest = "GoblinHunt", State = "active" }` | クエストの状態：`none` 受注前 / `active` 進行中 / `ready` 報告待ち / `done` 完了 |
| `{ Full = true }` / `{ NotFull = true }` | 主人公と仲間の HP と MP がみな満タンで、だれも状態（毒など）にかかっていない / そうでない |
| `{ InParty = "Mage" }` / `{ NotInParty = "Mage" }` | その人が仲間にいる / いない |
| `{ AnyDead = true }` | だれか（主人公か仲間）が戦闘不能 |
| `{ Result = 1 }` | 直前の選択肢で1番目を選んだ（`If` の中で使う） |

書き間違えた条件（知らないキー）は「満たさない」になる。

## 3. コマンド

上から順に実行する。

| コマンド | 動き |
|---|---|
| `{ Text = "文章" }` | 会話窓に出して、送られるまで待つ。`Speaker = "名前"` でこの行だけ名前を変える（`""` で名前なし） |
| `{ Choice = { "はい", "いいえ" } }` | 直前の文章の下に選択肢を出す。選んだ番号は `{ Result = n }` で調べる |
| `{ If = { 条件… }, Then = { … }, Else = { … } }` | 条件分岐（条件の書き方は 2. と同じ） |
| `{ SetFlag = "名前" }` / `{ SetFlag = "名前", Value = false }` | フラグを ON / OFF |
| `{ SetVar = "名前", Value = 3 }` / `{ AddVar = "名前", Value = 1 }` | 変数に入れる / 足す（負の数で引く） |
| `{ SetSelfFlag = "A" }` | このイベントのセルフフラグを ON（`Value = false` で OFF） |
| `{ GiveGold = 10 }` | お金を渡す |
| `{ TakeGold = 10 }` | お金をもらう。足りなければもらわず、`Result` が 0 になる（足りれば 1） |
| `{ GiveItem = "Herb", Count = 2 }` | 道具・武器・防具を渡す（武器・防具は、何も装備していなければ装備する） |
| `{ TakeItem = "Herb", Count = 1 }` | もらう。足りなければもらわず、`Result` が 0 になる（足りれば 1） |
| `{ GiveExp = 30 }` | 経験値を渡す（レベルが上がれば文章が出る） |
| `{ Heal = true }` | 主人公と仲間の HP・MP を全回復し、状態も治す |
| `{ StartQuest = "Id" }` | クエストを受注（いまの順番のクエストで、受注前のときだけ） |
| `{ CompleteQuest = "Id" }` | クエストを報告して報酬を渡す（報告待ちのときだけ） |
| `{ OpenShop = "Village" }` | お店を開く（品ぞろえは `Data/Shops`） |
| `{ Common = "Inn" }` | コモンイベントを呼ぶ |
| `{ Ending = true }` | エンディングを始める（まだ見ていないときだけ） |
| `{ Wait = 1 }` | 秒数だけ待つ（10 秒まで） |
| `{ Warp = "Village" }` / `{ Warp = "Village.Inn" }` | 地域の出発点・名前を付けた場所へ移動（画面を暗くしてから移す） |
| `{ SetRespawn = "Village.Inn" }` | 全滅したときに戻る場所を決める（セーブする） |
| `{ AddMember = "Mage" }` | 仲間に加える（Data/Actors の Id）。満員・もういる・知らない Id なら加えず `Result = 0` |
| `{ RemoveMember = "Mage" }` | 仲間から外す（装備は持ち物に残る）。いなければ `Result = 0` |
| `{ Revive = true }` | 教会: 代金（一人あたり レベル × `Config.ReviveCostPerLevel`）を払って、戦闘不能の人を全員生き返らせる。だれもいない・お金が足りなければ `Result = 0`。文章の `{reviveCost}` に代金が入る |

知らないコマンド（書き間違い）があると、そこでイベントを終え、Studio の出力に警告を出す。

### 文章に入れられるもの

| 書き方 | 入るもの |
|---|---|
| `{name}` | プレイヤーの名前 |
| `{gold}` | 所持金 |
| `{var:名前}` | 変数の値 |
| `{progress:GoblinHunt}` | クエストの進み具合（例「ゴブリン退治　2/3」） |

日本語は単語の途中で折り返されるので、長い文章は `\n` で改行する（1行 25 文字まで）。1回の `Text` は 3 行くらいまでにし、長いときは `Text` を分ける。

## 4. フラグ・変数・セルフフラグ

| 種類 | 使いみち | 例 |
|---|---|---|
| フラグ | ゲーム全体の ON/OFF | 橋が直った・王様に会った |
| 変数 | 数 | 話しかけた回数・集めた数 |
| セルフフラグ | そのイベントだけの ON/OFF（イベント Id ごと） | 宝箱を開けた・一度だけの警告を出した |

どれもセーブされる。名前は 64 文字まで、それぞれ 500 個まで。

## 5. 例

### 一度だけの出来事（セルフフラグ）

```lua
Events.BossGate = {
	Speaker = "",
	Trigger = "Touch",
	Region = { Center = Vector3.new(0, 4, -141), Size = Vector3.new(14, 10, 4) },
	Pages = {
		{
			Conditions = { { NotSelfFlag = "A" } },
			Commands = {
				{ Text = "ただならぬ気配がする……。\nこの先に何かがいるようだ。" },
				{ SetSelfFlag = "A" },
			},
		},
	},
}
```

### 話の進み具合で変わる会話（ページ）

村長（`Events.Elder`）は、クエストの状態ごとにページを分けている。

```lua
Pages = {
	{ Conditions = { { Quest = "GoblinHunt", State = "none" } },   Commands = { 依頼 → 選択肢 → StartQuest } },
	{ Conditions = { { Quest = "GoblinHunt", State = "active" } }, Commands = { 「頼んだぞ（{progress:GoblinHunt}）」 } },
	{ Conditions = { { Quest = "GoblinHunt", State = "ready" } },  Commands = { お礼 → CompleteQuest } },
	…
	{ Conditions = { { Quest = "KingHunt", State = "done" } },     Commands = { 「村は平和になった」 } },
}
```

### 選択肢とお金（コモンイベント）

宿屋（`CommonEvents.Inn`）: 泊まるか聞く → 満タンなら断る → お金を取れたら全回復、足りなければ断る。

## 6. 足した後の確かめ方

1. ゲームのリポジトリの `scripts/check.sh`（書式・型）
2. テストプレイで話しかける。途中の状態から試すときはデバッグの「フェーズ」を使う
3. 自動の検証: `require(game.ServerStorage.ScenarioTests.RunAll)()`（`tests/README.md`）

検証では `H.hook("talk", "イベントId")` でイベントを実行できる（会話は検証係が自動で送る。選択肢は `H.client("dialogAuto", true, { 2 })` で選ぶ番号を決める）。
