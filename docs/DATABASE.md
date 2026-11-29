# データベースの書き方

ゲームの中身（主人公・技・道具・装備・状態・敵・お店・地域）は、ゲームのリポジトリの `src/game/Data/` に表として書く。
考え方は RPG ツクールのデータベースと同じ。基本部品はこの表を読んで動く（コードを書かずに中身を足せる）。

| ファイル | 中身 |
|---|---|
| `Actors.luau` | 主人公と仲間：レベル1の能力値・レベルごとの増え方・経験値の曲線・覚える技・加わるときのレベルと装備 |
| `Skills.luau` | 技・呪文（主人公も敵も使う） |
| `Items.luau` | 道具（使うもの） |
| `Weapons.luau`・`Armors.luau` | 武器・防具 |
| `States.luau` | 状態（毒・眠りなど） |
| `Enemies.luau` | 敵 |
| `Shops.luau` | お店（店の人・品ぞろえ） |
| `Areas.luau` | 地域（名前・範囲・出発点・名前を付けた場所） |
| `Quests.luau` | クエスト（倒す敵と数・報酬・依頼人） |
| `Events.luau`・`CommonEvents.luau` | イベント（書き方は `EVENTS.md`） |

道具・武器・防具の Id は、表をまたいで重ならないようにする（持ち物は同じ表に入るため。重なると起動時に警告が出る）。

## 主人公と仲間（Actors）

キーが Id。主人公の Id は `Config.LeaderActor`。仲間はイベントの `AddMember` で加わる（決まりは `PARTY.md`）。

```lua
return {
	Hero = {
		Base = { MaxHP = 30, MaxMP = 10, Atk = 9, Def = 3 },   -- レベル1
		Growth = { MaxHP = 6, MaxMP = 2, Atk = 2, Def = 1 },   -- レベルが1上がるごとに足す
		ExpCurve = { Base = 10, Power = 1.5 },                -- 次のレベルまで = floor(Base × レベル ^ Power)
		Skills = { { Level = 1, Skill = "Fire" }, { Level = 3, Skill = "Heal" } },  -- 覚える技
	},
	Warrior = {
		Name = "見習い戦士",       -- 仲間の名前（主人公はプレイヤーの名前）
		Base = { … }, Growth = { … }, ExpCurve = { … },
		JoinLevel = 2,            -- 加わったときのレベル
		Weapon = "CopperSword",   -- 加わったときの装備（パーティの持ち物に足して付ける）
	},
}
```

`Config.PartyMax` がパーティの人数の上限（主人公を含む。初めは 4）。

## 技・呪文（Skills）

```lua
Heal = {
	Name = "ヒール", Desc = "HPを30回復",
	MpCost = 4,
	Occasion = "always",      -- "battle"（戦闘だけ）/ "field"（フィールドだけ）/ "always" / "never"
	Target = "self",          -- "self"（自分）/ "enemy"（相手）
	Effects = { { RecoverHP = 30 } },
	Fx = "heal",              -- 戦闘の演出: "fire" / "heal"（省くと当たり）
	EnemyText = "%sの%s！",   -- 敵が使ったときの文（省略可）
},
```

## 道具（Items）・武器（Weapons）・防具（Armors）

```lua
-- Items
Herb = { Name = "薬草", Desc = "HPを20回復", Price = 8, Max = 9, Occasion = "always", Effects = { { RecoverHP = 20 } } },
-- Weapons / Armors（Traits は装備している間の能力の増減。持てる数は 1）
IronSword = { Name = "鉄の剣", Desc = "攻撃 +9", Price = 90, Traits = { { Param = "Atk", Value = 9 } } },
```

道具の `Max` は持てる数（省くと 99）。`Occasion = "never"` は使えない大事なもの（鍵など）。

## 効果（Effects）と特徴（Traits）

| 効果 | 意味 |
|---|---|
| `{ Damage = "physical", Rate = 1 }` | 物理ダメージ（使う人の攻撃 × Rate − 相手の防御の半分、±15%） |
| `{ Damage = "magic", Base = 6, PerLevel = 3 }` | 呪文のダメージ（防御を無視。Base + PerLevel × レベル、±15%） |
| `{ RecoverHP = 20 }` / `{ RecoverMP = 5 }` | 回復（最大を超えない） |
| `{ AddState = "Poison" }` / `{ RemoveState = "Poison" }` | 状態をつける／治す |

| 特徴 | 意味 |
|---|---|
| `{ Param = "Atk", Value = 4 }` | 能力値に足す（Atk・Def・MaxHP・MaxMP。マイナスも可） |

フィールドでは、回復だけの効果で HP・MP が満タンなら使わない（減らない）。

## 状態（States）

```lua
Poison = {
	Name = "毒",
	TurnDamageRate = 0.1,       -- 戦闘で毎ターンの終わりに、最大 HP のこの割合のダメージ（最低 1）
	Turns = { 2, 4 },           -- 続くターン数（省くと治すまで続く）
	CannotAct = false,          -- true なら行動できない（眠りなど）
	RemoveAtBattleEnd = false,  -- true なら戦闘が終わると治る
	Traits = { { Param = "Def", Value = -2 } },  -- かかっている間の能力の増減
	AddText = "%sは%sにおかされた！",  -- 文（省略可。%s は名前と状態の名前）
	RemoveText = "%sの%sが消えた！",
},
```

全回復（宿屋・イベントの `Heal`）と全滅からの復活で治る。状態はセーブしない。

## 敵（Enemies）

```lua
Goblin = {
	DisplayName = "ゴブリン", MaxHP = 28, Atk = 10, Def = 4, Exp = 14, Gold = 10,
	Skills = { { Skill = "PoisonBite", Rate = 0.3 } },  -- この確率で技を使う（使わなければ通常の攻撃）
	Troop = { {}, { "Slime" } },  -- 群れ: 一緒に出てくる敵の組み合わせの候補（毎回ひとつ選ぶ。{} は 1 体だけ）
	-- ボス: Boss = true, NoRun = true, ChargeEvery = 3, ChargePower = 2.2,
	--       RequiresQuest = "KingHunt", LockedText = "…", RespawnTime = 60
},
```

## お店（Shops）・地域（Areas）

```lua
-- Shops
Village = { Name = "道具屋", Keeper = "Village.Shopkeeper", Items = { "Herb", "CopperSword" } },
-- Areas（重なるときは上に書いたものが優先）
{ Id = "Village", Name = "草原の村", Center = Vector3.new(0, 10, 15), Size = Vector3.new(110, 40, 60),
  Spawn = Vector3.new(0, 4, 0), Points = { Inn = Vector3.new(16, 4, 28) } },
```

イベントの `{ OpenShop = "Village" }` でお店を開き、`{ Warp = "Village.Inn" }` で移動、`{ SetRespawn = "Village.Inn" }` で全滅したときに戻る場所を決める。
