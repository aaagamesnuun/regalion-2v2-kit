"""測った札の強さ（study.json）を、ボットが山を組むときの点（design/sets/rates.txt）に書く。
  python3 tools/botlab/rates_from_study.py <study.json> [<study.json> …]     書いたあと python3 tools/sets_build.py build
点＝その札を山に1枚入れたときの勝率の動き（希少度をまたいだ、箱の中の強さ）を、前からある物差し（平均 0.4・ばらつき 1.5）に直した物。前の測り方はコストの帯ごとの差だったので、軽い札と重い札をくらべられなかった。"""
import json, os, re, statistics, sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))); F = os.path.join(ROOT, "design/sets/rates.txt"); L = open(F, encoding="utf8").read().splitlines()
for f in sys.argv[1:]:
    R = json.load(open(f, encoding="utf8")); v = {c["id"]: c["deck"] for c in R["card"]}; m, sd = statistics.mean(v.values()), statistics.pstdev(v.values()); new = {k: 0.4 + 1.5 * (x - m) / sd for k, x in v.items()}; hit = 0
    for i, ln in enumerate(L):
        a = ln.split("｜")
        if len(a) >= 2 and a[0] in new: L[i] = f"{a[0]}｜{new[a[0]]:.2f}｜{50 + v[a[0]] / R['pi']:.1f}｜{R.get('games', 0)}"; hit += 1
    print(R["name"], hit, "/", len(new), "枚を書いた")
L[0] = "# 札の点（ボットが山を組むときの物差し）。tools/botlab/rates_from_study.py か、前からの tools/rates_merge.py が書く。手で直さない。"
open(F, "w", encoding="utf8").write("\n".join(L) + "\n")
