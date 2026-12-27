#!/usr/bin/env python3
"""「マナ」→「ゴールド」（2026-12-26 本人「マナじゃなくてゴールドという名前にして」）。
画面・札・出力に出る文だけを直す。コードの中の名前（mana・pmana・gift）とコメントは変えない＝記録や部屋の互換もそのまま。

  python3 tools/words_gold.py          # 残っている所を出す（あれば終了コード 1）
  python3 tools/words_gold.py --fix    # 直す。ほかの枝を取りこんだあとに、もう一度かければよい（何度かけても同じ）
"""
import glob, os, re, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CODE = ["src/**/*.gd", "tests/**/*.gd", "tools/**/*.gd"]      # "…" の中だけ
TEXT = ["design/sets/?.txt", "design/sets/flavor_*.txt", "design/ketsumei/cards.*", "design/pools/colors.json",
        "tools/balance/ops.json", "docs/RULES.md", "docs/formats/*.md", "README.md"]      # 丸ごと
RULES = [
    (r"マナ(\d+)を", r"\1ゴールドを"),            # 相方にマナ2を渡す → 相方に2ゴールドを渡す
    (r"マナ", "ゴールド"),
]


KEEP = ["0マナ1マナみたいな"]      # 作者の声の引用（原文のまま）


def gold(s):
    if any(k in s for k in KEEP):
        return s
    for a, b in RULES:
        s = re.sub(a, b, s)
    return s


def code_line(line):
    """GDScript の1行。コメントは触らず、文字列の中だけを直す。"""
    out, i, start, q = [], 0, 0, ""
    while i < len(line):
        ch = line[i]
        if q:
            if ch == "\\":
                i += 1
            elif ch == q:
                out.append(gold(line[start:i]))
                start, q = i, ""
        elif ch in "\"'":
            out.append(line[start:i])
            start, q = i, ch
        elif ch == "#":
            break
        i += 1
    rest = line[start:]
    out.append(gold(rest) if q else rest)
    return "".join(out)


def files(pats):
    return sorted({f for p in pats for f in glob.glob(os.path.join(ROOT, p), recursive=True) if os.path.isfile(f)})


def main():
    fix, left = "--fix" in sys.argv, 0
    for pats, conv in ((CODE, code_line), (TEXT, gold)):
        for f in files(pats):
            with open(f, encoding="utf-8") as h:
                old = h.read()
            if "マナ" not in old:
                continue
            lines = old.split("\n")
            new = [conv(x) for x in lines]
            hit = [i for i, (a, b) in enumerate(zip(lines, new)) if a != b]
            if not hit:
                continue
            left += len(hit)
            if fix:
                with open(f, "w", encoding="utf-8") as h:
                    h.write("\n".join(new))
            for i in hit:
                print("%s:%d: %s" % (os.path.relpath(f, ROOT), i + 1, (new if fix else lines)[i].strip()[:150]))
    print("WORDS_GOLD %s %d 行" % ("直した" if fix else ("残り" if left else "ok"), left))
    sys.exit(1 if left and not fix else 0)


if __name__ == "__main__":
    main()
