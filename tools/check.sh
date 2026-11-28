#!/bin/bash
# 基本部品だけの検査（書式・静的チェック・道具の動き）。型チェックと Rojo の構成は、ゲームのリポジトリの check.sh で行う
set -u
cd "$(dirname "$0")/.." || exit 1
export PATH="$HOME/.rokit/bin:$PATH"
fails=0
if [ "${1:-}" = "--fix" ]; then stylua src tests && stylua src tests; fi
stylua --check src tests && echo "PASS  書式" || { echo "FAIL  書式"; fails=1; }
selene src >/dev/null && echo "PASS  静的チェック: src" || { selene src; echo "FAIL  静的チェック: src"; fails=1; }
(cd tests && selene . >/dev/null) && echo "PASS  静的チェック: tests" || { echo "FAIL  静的チェック: tests"; fails=1; }
python3 -m py_compile tools/*.py && echo "PASS  道具（Python）" || { echo "FAIL  道具（Python）"; fails=1; }
[ $fails -eq 0 ] && echo "すべて PASS" || echo "FAIL"
exit $fails
