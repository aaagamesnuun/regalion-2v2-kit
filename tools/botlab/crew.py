"""selfplay.mjs を子として動かし、1行1つの JSON で頼む口（eye_train.py と box_study.py が使う）"""
import json, os, subprocess


class Players:
    def __init__(s, workers, bundle, decks="", patch="", node="node"):
        s.patch = patch; here = os.path.dirname(os.path.abspath(__file__))
        s.p = subprocess.Popen([node, "--max-old-space-size=16000", os.path.join(here, "selfplay.mjs"), f"--workers={workers}", f"--bundle={os.path.abspath(bundle)}", f"--decks={os.path.abspath(decks or 'none.json')}"],
                               stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, encoding="utf8", bufsize=1)

    def ask(s, **q):
        if s.patch and "patch" not in q: q["patch"] = s.patch
        s.p.stdin.write(json.dumps(q) + "\n"); s.p.stdin.flush()

    def answer(s):
        while True:
            l = s.p.stdout.readline()
            if not l: raise SystemExit("Error: 自己対戦が止まった")
            if l.startswith("{"):
                r = json.loads(l)
                if not r["ok"]: raise SystemExit("Error: " + r["error"])
                return r

    def do(s, **q): s.ask(**q); return s.answer()
