#!/bin/bash
# 全スクリプトの構文と型を調べる（画面は出さない）。何も出ずに CHECK_DONE だけなら合格。
#   bash tools/check.sh            全部
#   bash tools/check.sh src/looks/cel.gd   そのファイルだけ
cd "$(dirname "$0")/.."
FILES="$@"
[ -z "$FILES" ] && FILES="$(ls src/throne/*.gd src/battle/*.gd src/tag/*.gd src/splat/*.gd src/*.gd src/looks/*.gd tests/*.gd tools/*.gd 2>/dev/null)"
for f in $FILES; do
  out=$(perl -e 'alarm shift; exec @ARGV' 60 godot --headless --path . --check-only --script res://$f 2>&1 | grep -E "Parse Error|Compile Error|at: GDScript" | grep -v "depended scripts" | head -12)
  [ -n "$out" ] && echo "== $f" && echo "$out"
done
echo CHECK_DONE
