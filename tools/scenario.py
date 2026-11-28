#!/usr/bin/env python3
"""シナリオの検査と、話の地図（Mermaid）の作成。書き方は docs/SCENARIO_RULES.md。

  python3 tools/scenario.py check <シナリオのフォルダ>   規則（SCENARIO_RULES.md の 4.）を調べる。問題があれば終了コード 1
  python3 tools/scenario.py map   <シナリオのフォルダ>   check をしてから <フォルダ>/map/ に図を作る
シナリオのフォルダには world.md と chapters/*.md を置く
"""
import re
import sys
from pathlib import Path

ROOT = Path(".")
MATURITY = {"構想", "下書き", "確定"}
KINDS = {"本筋", "寄り道", "エンディング"}
REQUIRED = ["熟し具合", "種類", "前提", "結果"]
ID_RE = re.compile(r"^(\d+)-(\d{2})$")


def split_list(value):
    value = value.strip()
    if value in ("", "なし"):
        return []
    return [v.strip() for v in re.split(r"[、,]", value) if v.strip()]


def read_world():
    """world.md の表から、場所・登場人物・状態の名前を読む"""
    names = {"場所": set(), "登場人物": set(), "状態": set()}
    section = None
    for line in (ROOT / "world.md").read_text(encoding="utf-8").splitlines():
        m = re.match(r"^##\s+(.+)$", line)
        if m:
            section = m.group(1).strip()
            continue
        if section in names and line.startswith("|"):
            cell = line.strip("|").split("|")[0].strip()
            if cell and cell != "名前" and not set(cell) <= set("-: "):
                names[section].add(cell)
    return names


def read_scenes():
    """chapters/*.md の場面を読む"""
    scenes = []
    for path in sorted((ROOT / "chapters").glob("*.md")):
        cur = None
        for no, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            m = re.match(r"^##\s+(\S+)\s+(.+)$", line)
            if m and not line.startswith("###"):
                cur = {"id": m.group(1), "title": m.group(2).strip(), "fields": {}, "file": path.name, "line": no}
                scenes.append(cur)
                continue
            if line.startswith("###"):
                continue
            m = re.match(r"^-\s*([^:：]+)[:：]\s*(.*)$", line)
            if cur is not None and m and not cur.get("_body"):
                key = m.group(1).strip()
                if key in REQUIRED + ["場所", "登場", "分岐"]:
                    cur["fields"][key] = m.group(2).strip()
    return scenes


def parse_branches(value):
    out = []
    for item in split_list(value):
        m = re.match(r"^(.+?)\s*(?:→|->)\s*(\S+)$", item)
        out.append((m.group(1).strip(), m.group(2)) if m else (item, None))
    return out


def check(scenes, world):
    errors, warnings = [], []

    def err(s, rule, msg):
        errors.append(f"{rule} {s['file']}:{s['line']} {s['id']} {msg}")

    ids = {}
    for s in scenes:
        f = s["fields"]
        if not ID_RE.match(s["id"]):
            err(s, "R1", "番号は「章-2桁の番号」（例 1-03）")
        if s["id"] in ids:
            err(s, "R1", f"番号が重なっている（{ids[s['id']]['file']} にもある）")
        ids[s["id"]] = s
        for k in REQUIRED:
            if k not in f:
                err(s, "R1", f"「{k}」が無い")
        if f.get("熟し具合") and f["熟し具合"] not in MATURITY:
            err(s, "R1", f"熟し具合は {'/'.join(sorted(MATURITY))} のどれか（「{f['熟し具合']}」）")
        if f.get("種類") and f["種類"] not in KINDS:
            err(s, "R1", f"種類は {'/'.join(sorted(KINDS))} のどれか（「{f['種類']}」）")
        s["pre"] = split_list(f.get("前提", ""))
        s["post"] = split_list(f.get("結果", ""))
        s["branches"] = parse_branches(f.get("分岐", ""))
        for st in s["pre"] + s["post"]:
            if st not in world["状態"]:
                err(s, "R2", f"状態「{st}」が world.md の「状態」に無い")
        if f.get("場所") and f["場所"] not in world["場所"]:
            err(s, "R2", f"場所「{f['場所']}」が world.md に無い")
        for who in split_list(f.get("登場", "")):
            if who not in world["登場人物"]:
                err(s, "R2", f"登場人物「{who}」が world.md に無い")

    made = {st for s in scenes for st in s["post"]}
    used = {st for s in scenes for st in s["pre"]}
    for s in scenes:
        for st in s["pre"]:
            if st not in made:
                err(s, "R3", f"前提「{st}」を結果で作る場面が無い")
        if s["fields"].get("種類") != "エンディング":
            for st in s["post"]:
                if st not in used:
                    err(s, "R4", f"結果「{st}」を前提に使う場面が無い")
        for choice, target in s["branches"]:
            if target is None:
                err(s, "R6", f"分岐「{choice}」の行き先が「選択 → 番号」の形でない")
            elif target not in ids:
                err(s, "R6", f"分岐「{choice}」の行き先 {target} が無い")

    # R5: 状態を積み上げて、たどり着ける場面を調べる
    have, reached, changed = set(), set(), True
    while changed:
        changed = False
        for s in scenes:
            if s["id"] not in reached and all(st in have for st in s["pre"]):
                reached.add(s["id"])
                have.update(s["post"])
                changed = True
    for s in scenes:
        if s["id"] not in reached:
            err(s, "R5", "始まりからたどり着けない")
    if scenes and not any(s["fields"].get("種類") == "エンディング" for s in scenes):
        warnings.append("R5 エンディングの場面がまだ無い")
    for st in sorted(world["状態"] - made - used):
        warnings.append(f"R2 world.md の状態「{st}」はどの場面でも使われていない")
    return errors, warnings


def node(sid):
    return "s" + sid.replace("-", "_")


def mermaid(scenes, title, only=None):
    """Mermaid の図。only を渡すとその場面だけ（ほかの章から来る矢印の元は薄く出す）"""
    shown = [s for s in scenes if only is None or s["id"] in only]
    lines = [f"# 話の地図：{title}", "", "自動で作った図（`tools/scenario.py map`）。手で直さない。", ""]
    lines += ["```mermaid", "flowchart TD", "  start((はじまり))"]
    extra = set()
    for s in shown:
        label = f"{s['id']} {s['title']}"
        if s["fields"].get("種類") == "エンディング":
            lines.append(f'  {node(s["id"])}[["{label}"]]')
        else:
            lines.append(f'  {node(s["id"])}["{label}"]')
    for s in shown:
        if not s["pre"]:
            lines.append(f"  start --> {node(s['id'])}")
        for st in s["pre"]:
            for a in scenes:
                if st in a["post"]:
                    if only is not None and a["id"] not in only:
                        extra.add(a["id"])
                    lines.append(f"  {node(a['id'])} -->|{st}| {node(s['id'])}")
        for choice, target in s["branches"]:
            if target:
                lines.append(f"  {node(s['id'])} -.->|{choice}| {node(target)}")
    for sid in sorted(extra):
        a = next(x for x in scenes if x["id"] == sid)
        lines.append(f'  {node(sid)}["{sid} {a["title"]}"]:::other')
    lines += [
        "  classDef fixed fill:#d8f0d8,stroke:#3a7a3a",
        "  classDef draft fill:#fff3c4,stroke:#a08000",
        "  classDef idea fill:#e6e6e6,stroke:#777,stroke-dasharray:4 3",
        "  classDef side stroke-dasharray:6 3",
        "  classDef other fill:#fff,stroke:#bbb,color:#999",
    ]
    cls = {"確定": "fixed", "下書き": "draft", "構想": "idea"}
    for s in shown:
        c = cls.get(s["fields"].get("熟し具合"))
        if c:
            lines.append(f"  class {node(s['id'])} {c}")
        if s["fields"].get("種類") == "寄り道":
            lines.append(f"  class {node(s['id'])} side")
    lines += ["```", "", "- 実線の矢印：その状態ができたら次へ ／ 点線：選択による分岐",
              "- 緑＝確定・黄＝下書き・灰＝構想 ／ 破線の枠＝寄り道 ／ 二重の枠＝エンディング", ""]
    return "\n".join(lines)


def main():
    global ROOT
    if len(sys.argv) < 3 or sys.argv[1] not in ("check", "map"):
        print(__doc__)
        return 2
    cmd = sys.argv[1]
    ROOT = Path(sys.argv[2])
    if not (ROOT / "world.md").exists():
        print(f"{ROOT} に world.md が無い")
        return 2
    world = read_world()
    scenes = read_scenes()
    errors, warnings = check(scenes, world)
    for w in warnings:
        print("注意", w)
    for e in errors:
        print("NG  ", e)
    if cmd == "map":
        out = ROOT / "map"
        out.mkdir(exist_ok=True)
        (out / "all.md").write_text(mermaid(scenes, "全体"), encoding="utf-8")
        for path in sorted((ROOT / "chapters").glob("*.md")):
            ids = {s["id"] for s in scenes if s["file"] == path.name}
            (out / path.name).write_text(mermaid(scenes, path.stem, ids), encoding="utf-8")
        print(f"図を作った: {out}")
    print(f"場面 {len(scenes)}・問題 {len(errors)}・注意 {len(warnings)}")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
