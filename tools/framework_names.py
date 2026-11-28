#!/usr/bin/env python3
"""基本部品（framework）のコードに、ゲーム固有の名前が書かれていないかを調べる。

ゲームの Data（イベント・敵・アイテム・クエスト・お店）とマップから、Id・名前・地名を集め、
基本部品のコード（コメントを除く）に出てきたら NG。例外はゲーム側のファイルに「名前 理由」で書く。

  python3 tools/framework_names.py <基本部品の src> <ゲームの src/game> [例外のファイル]
  例（ゲームのリポジトリから）: python3 framework/tools/framework_names.py framework/src src/game scripts/framework-exceptions.txt
"""
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
# 基本部品とゲームのあいだで決めてある名前（ゲームの名前ではない）。
# workspace の敵のフォルダ名と、イベントのコマンド・条件の名前（ゲームの Id と同じ綴りでも、基本部品の言葉）
RESERVED = {
    "Enemies",
    "Text", "Choice", "If", "Then", "Else", "SetFlag", "SetVar", "AddVar", "SetSelfFlag",
    "GiveGold", "TakeGold", "GiveItem", "TakeItem", "GiveExp", "Heal", "StartQuest", "CompleteQuest",
    "OpenShop", "Common", "Ending", "Wait", "Warp", "SetRespawn",
    "Flag", "NotFlag", "Var", "SelfFlag", "NotSelfFlag", "Item", "Gold", "Level", "Quest", "Result", "Full", "NotFull",
}
FRAMEWORK = Path(sys.argv[1]) if len(sys.argv) > 1 else HERE.parent / "src"
GAME = Path(sys.argv[2]) if len(sys.argv) > 2 else None
EXCEPTIONS = Path(sys.argv[3]) if len(sys.argv) > 3 else None


def game_names():
    names = set()
    data = GAME / "Data"
    for path in data.glob("*.luau"):
        if path.stem == "Debug":
            continue  # デバッグのフェーズ名（start など）はありふれた言葉なので除く
        text = path.read_text(encoding="utf-8")
        if path.stem in ("Events", "CommonEvents"):
            names.update(re.findall(r'^\w+\.(\w+)\s*=\s*\{', text, re.M))  # Events.Elder = {
        if path.stem in ("Enemies", "Shops", "Skills", "Items", "Weapons", "Armors", "States"):
            names.update(re.findall(r'^\t(\w+)\s*=\s*\{', text, re.M))  # 敵・お店・技・道具・装備・状態の Id
        for key in ("Id", "Name", "DisplayName", "Title", "Giver", "Speaker"):
            names.update(re.findall(key + r'\s*=\s*"([^"]+)"', text))
        if path.stem == "Events":  # 話しかける相手の道筋（Village.Elder など）
            for v in re.findall(r'Target\s*=\s*"([^"]+)"', text):
                names.update(v.split("."))
    map_file = GAME / "Map.luau"
    if map_file.exists():
        text = map_file.read_text(encoding="utf-8")
        names.update(re.findall(r'\.Name\s*=\s*"(\w+)"', text))  # フォルダ名（Village など）
        names.update(re.findall(r'npc\(f,\s*"(\w+)"', text))  # 村人の名前
    return {n for n in names if len(n) >= 2}


def strip_comment(line):
    """行の -- 以降を消す（文字列の中の -- は残す）"""
    quote = None
    for i, ch in enumerate(line):
        if quote:
            if ch == quote and line[i - 1] != "\\":
                quote = None
        elif ch in "\"'":
            quote = ch
        elif line.startswith("--", i):
            return line[:i]
    return line


def main():
    exceptions = {}
    if GAME is None:
        print("使い方: framework_names.py <基本部品の src> <ゲームの src/game> [例外のファイル]")
        return 2
    exc_file = EXCEPTIONS
    if exc_file and exc_file.exists():
        for line in exc_file.read_text(encoding="utf-8").splitlines():
            line = line.strip()
            if line and not line.startswith("#"):
                name, _, why = line.partition(" ")
                exceptions[name] = why.strip()
    names = game_names() - set(exceptions) - RESERVED
    patterns = []
    for n in sorted(names):
        if re.fullmatch(r"\w+", n, re.A):
            patterns.append((n, re.compile(r"\b" + re.escape(n) + r"\b")))
        else:
            patterns.append((n, re.compile(re.escape(n))))
    found = 0
    for path in sorted(FRAMEWORK.rglob("*.luau")):
        for no, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            code = strip_comment(line)
            for n, pat in patterns:
                if pat.search(code):
                    print(f"NG  {path.relative_to(FRAMEWORK.parent)}:{no} ゲーム固有の名前「{n}」: {line.strip()}")
                    found += 1
    print(f"ゲーム固有の名前 {len(names)} 個を調べた。見つかった所 {found}・例外 {len(exceptions)}（{', '.join(exceptions)}）")
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
