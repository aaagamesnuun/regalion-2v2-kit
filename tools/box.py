#!/usr/bin/env python3
"""カードプール（箱）を作る道具。原稿は boxes/<id>.txt の1ファイルだけ。

  python3 tools/box.py new <id> [名前]     ひな形から boxes/<id>.txt を作る
  python3 tools/box.py check [<id>]        原稿を検査する（省けば全部）
  python3 tools/box.py build [<id>]        検査して、ゲームに入れる（省けば全部）
  python3 tools/box.py art <語> [<語>…]     絵を探す（名前・種類・id。--free はまだどの箱も使っていない絵だけ）

id は英小文字で始まる英小文字と数字（3〜12字）。書き方は docs/HOWTO.md。
"""
import collections, html, json, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import sets_build as S

ROOT = os.path.dirname(HERE)
BOXES = os.path.join(ROOT, "boxes")
SRC = os.path.join(ROOT, "src/tag")
COLORS = "赤青緑紫黄"
FLAGS = {"charge_wakes": True, "bot_eyes": True, "blood_rules": True, "sealed_slots": True, "touch_loop": True}
RULES = {"mana_first": 1, "personal_mana": 1, "life": 25, "second_mana": 0, "coins": 1, "hand_second": 3}
RULE_KEYS = {"王の体力": "life", "後攻の手札": "hand_second", "後攻のコイン": "coins"}


class Any(str):
    """箱ごとの言い回し（血盟・満潮・凶星）を、どの箱でも使えるようにする印。"""
    def __eq__(self, o):
        return o in ("k", "u", "s")
    def __ne__(self, o):
        return not self == o
    __hash__ = str.__hash__


def art():
    return {a["id"]: a for a in json.load(open(os.path.join(ROOT, "art/cards.json"), encoding="utf-8"))}


def ids():
    return sorted(f[:-4] for f in os.listdir(BOXES) if f.endswith(".txt") and not f.startswith("_"))


def num(s, what):
    if not re.fullmatch(r"\d+", s):
        raise S.Bad("%s が数字でない：%s" % (what, s or "（空）"))
    return int(s)


def body(p, where):
    """攻/体・呪・罠 → (kind, atk, hp)"""
    if p in ("呪", "罠"):
        return {"呪": "s", "罠": "t"}[p], 0, 0
    m = re.fullmatch(r"(\d+)/(\d+)", p)
    if not m or int(m.group(2)) < 1:
        raise S.Bad("攻撃力/体力 か 呪 か 罠 で書く：" + p)
    return "m", int(m.group(1)), int(m.group(2))


def load(box):
    """原稿を読む。(head, tokens, cards, 誤り)"""
    head, tokens, cards, errs, color = collections.defaultdict(list), {}, [], [], "無"
    for i, raw in enumerate(open(os.path.join(BOXES, box + ".txt"), encoding="utf-8-sig"), 1):
        ln = S.to_gold(raw.strip())
        if not ln or ln.startswith("#"):
            continue
        try:
            if ln.startswith("@"):
                color = ln[1:].split("｜")[0].strip()
                if color not in COLORS + "無" or len(color) != 1:
                    raise S.Bad("色は 赤・青・緑・紫・黄・無 のどれか")
                if "｜" in ln:
                    head["color"].append((color, ln.split("｜", 1)[1]))
                continue
            if ln.startswith("="):
                k, _, v = ln[1:].partition(" ")
                head[k].append(v.strip())
                continue
            p = [x.strip() for x in ln.split("|")]
            tok = p[0] == "T"
            if tok:
                p = ["T", p[1], p[2], "0"] + p[3:]
            if len(p) not in (7, 8):
                raise S.Bad("| の数が合わない（希少度|名前|絵|コスト|攻/体|キーワード|文|ひとこと）")
            if not tok and p[0] not in S.RAR:
                raise S.Bad("希少度は C・U・R・M のどれか：" + p[0])
            kind, atk, hp = body(p[4], i)
            c = {"box": Any("k"), "rar": p[0], "name": p[1], "ink": p[2], "cost": num(p[3], "コスト"), "kind": kind, "atk": atk, "hp": hp,
                 "kw": [k for k in p[5].split("・") if k], "text": p[6], "flavor": p[7] if len(p) == 8 else "", "color": "無" if tok else color, "line": i}
            if tok:
                c["token"], c["id"] = True, "%st%d" % (box, len({t["id"] for t in tokens.values()}) + 1)
                show = c["name"] + ("%d/%d" % (atk, hp) if kind == "m" else "")
                tokens[show] = c
                if c["kw"]:
                    tokens[show + "（" + "・".join(c["kw"]) + "）"] = c
            else:
                c["id"] = "%s%03d" % (box, len(cards) + 1)
                cards.append(c)
        except (S.Bad, IndexError) as e:
            errs.append("%d行目 %s" % (i, e))
    return head, tokens, cards, errs


def check(box):
    """(まとめ, 誤り, 注意)"""
    head, tokens, cards, errs = load(box)
    warns, pics = [], art()
    toks = {t["id"]: t for t in tokens.values()}
    names, inks = {}, {}
    for c in list(toks.values()) + cards:
        at = "%d行目《%s》 " % (c["line"], c["name"])
        c["kwid"] = [S.KW.get(k) for k in c["kw"]]
        for k in c["kw"]:
            if k not in S.KW:
                errs.append(at + "知らないキーワード「%s」（使えるのは %s）" % (k, "・".join(S.KW)))
        if c["kind"] != "m" and set(c["kw"]) - {"なだれ"}:
            errs.append(at + "呪文と罠が持てるキーワードは「なだれ」だけ")
        tx = S.Text(c, tokens)
        try:
            c["fx"] = tx.run()
        except S.Bad as e:
            errs.append(at + "読めない文：" + str(e))
            c["fx"] = {}
        if c["ink"] not in pics:
            errs.append(at + "絵が無い「%s」（探す：python3 tools/box.py art <語>）" % c["ink"])
        if c["name"] in names:
            errs.append(at + "同じ名前の札がある（%d行目）" % names[c["name"]])
        names[c["name"]] = c["line"]
        if c["ink"] in inks:
            warns.append(at + "絵が《%s》と同じ" % inks[c["ink"]])
        inks[c["ink"]] = c["name"]
        if not c.get("token") and len(c["text"].replace("／", "")) > S.LEN[c["rar"]]:
            warns.append(at + "文が長い（%d字。%sの目安は%d字まで）" % (len(c["text"].replace("／", "")), S.RAR_JP[c["rar"]], S.LEN[c["rar"]]))
    for a, z in S.upgrades(cards):
        warns.append("《%s》は《%s》の上位互換（同じコスト以下で、全部が同じか上）" % (a["name"], z["name"]))
    errs += S.mounts(cards)
    for k in ("name", "by", "tag"):
        if not head.get(k) or not head[k][0]:
            errs.append("=%s が無い" % k)
    n = collections.Counter(c["rar"] for c in cards)
    if len(cards) < 40:
        errs.append("札が%d枚。40枚は要る（二番勝負で遊ぶなら100枚くらい）" % len(cards))
    for r in "CURM":
        if not n[r]:
            errs.append("%s（%s）が1枚も無い。パックに要る" % (r, S.RAR_JP[r]))
    kw = {k for c in cards + list(toks.values()) for k in S.used_words([c], {})[0]}
    if len(kw) > 6:
        errs.append("キーワードが%d種（6種まで）：%s" % (len(kw), "・".join(S.KW_JP[k] for k in S.KW.values() if k in kw)))
    by, decks = {c["name"]: c for c in cards}, []
    for v in head.get("deck", []):
        p = [x.strip() for x in v.split("｜")]
        if len(p) != 3:
            errs.append("=deck は「名前｜遊び方｜札×枚数、…」：" + v[:30])
            continue
        got = []
        for it in p[2].split("、"):
            m = re.fullmatch(r"(.+?)(?:×(\d+))?", it.strip())
            if not m or m.group(1) not in by:
                errs.append("山「%s」に無い札：%s" % (p[0], it))
                continue
            k = int(m.group(2) or 1)
            if k > 2:
                errs.append("山「%s」の《%s》が%d枚（同じ札は2枚まで）" % (p[0], m.group(1), k))
            got += [by[m.group(1)]] * k
        if len(got) != 20:
            errs.append("山「%s」が%d枚（20枚ちょうど）" % (p[0], len(got)))
        if len({c["color"] for c in got} - {"無"}) > 2:
            errs.append("山「%s」の色が3つ以上（2色まで）" % p[0])
        decks.append((p[0], p[1], [c["id"] for c in got]))
    if len(decks) != 2:
        errs.append("=deck（はじめから使える山）が%d個。2個書く" % len(decks))
    if any("blood" in c["fx"] for c in cards) and any(c["color"] != "無" for c in cards):
        errs.append("「血をN払う」は、色の無い箱だけで使える")
    rules = dict(RULES)
    for v in head.get("rule", []):
        k, _, x = v.partition(" ")
        if k not in RULE_KEYS or not re.fullmatch(r"\d+", x):
            errs.append("=rule は「%s」と数字：%s" % ("・".join(RULE_KEYS), v))
        else:
            rules[RULE_KEYS[k]] = int(x)
    for v in head.get("word", []):
        if "｜" not in v:
            errs.append("=word は「言葉｜説明」：" + v)
    return {"id": box, "head": head, "toks": toks, "cards": cards, "decks": decks, "rules": rules, "count": n}, errs, warns


def emit(b):
    """src/tag/pools/<id>.gd を書く。"""
    g, cards, toks, head = S.gd, b["cards"], b["toks"], b["head"]
    kw, trig = S.used_words(cards, toks)
    everyone = cards + list(toks.values())
    if any("rise" in c["fx"] for c in everyone):
        trig.append("rise")
    colored = any(c["color"] != "無" for c in cards)
    words = dict(v.split("｜", 1) for v in head.get("word", []))
    rules, flags = dict(b["rules"]), dict(FLAGS)
    if colored:
        rules["colors"] = 2
        flags.pop("blood_rules")
        flags["bot_eyes"] = True
    table = lambda name, f, rows: ["const %s := {" % name] + ["\t%s: %s," % (g(c["id"]), g(f(c))) for c in rows] + ["}"]
    o = ["extends RefCounted", "## 箱「%s」。tools/box.py が boxes/%s.txt から書き出す。手で直さない。" % (head["name"][0], b["id"]), ""]
    for k, v in [("ID", b["id"]), ("NAME", head["name"][0]), ("BY", head["by"][0]), ("NOTE", head["tag"][0]), ("KW", kw), ("TRIG", trig), ("RULES", rules), ("BUILD_RULES", {}), ("FLAGS", flags),
                 ("WORDS", words), ("WORD_RE", {k: v for k, v in S.WORD_RE.items() if k in words}), ("COLOR_MARK", {}), ("COLOR_NOTE", {S.COL[c]: t for c, t in head.get("color", []) if S.COL[c]}),
                 ("PRESET_NAME", {"ab"[i]: d[0] for i, d in enumerate(b["decks"])}), ("PRESET_NOTE", {"ab"[i]: d[1] for i, d in enumerate(b["decks"])}),
                 ("PRESET", {"ab"[i]: d[2] for i, d in enumerate(b["decks"])}), ("TABA", []), ("PACK", S.PACK if colored else S.BLOOD_PACK), ("BOT_CURVE", S.CURVE), ("PAIR_NOTE", {})]:
        o.append("const %s := %s" % (k, g(v)))
    o += table("RARITY", lambda c: c["rar"], cards)
    o += table("COLOR", lambda c: S.COL[c["color"]], cards if colored else [])
    o += table("FLAVOR", lambda c: c["flavor"].replace("／", "\n"), [c for c in everyone if c["flavor"]])
    o += ["", "", "static func build(add: Callable) -> void:"]
    for c in everyone:
        fx = dict(c["fx"], **({"token": True} if c.get("token") else {}))
        o.append("\tadd.call(%s, %s, %s, %s, %d, %d, %d, %s, %s, %s)" % (g(c["id"]), g(c["name"]), g(c["ink"]), g(c["kind"]), c["cost"], c["atk"], c["hp"], g(c["kwid"]), g(c["text"].replace("／", "\n")), g(fx)))
    open(os.path.join(SRC, "pools/box_%s.gd" % b["id"]), "w", encoding="utf-8", newline="\n").write("\n".join(o) + "\n")
    names = [S.KW_JP[k] for k in kw] + list(words)
    return '\t{"id": %s, "name": %s, "pool": %s, "rules": {}, "by": %s, "kws": %s, "note": %s, "builds": ["swap", "preset", "sealed"], "status": "ok"},' % (
        g(b["id"]), g(head["name"][0]), g(b["id"]), g(head["by"][0]), g(names[:3]), g(head["tag"][0]))


def register(lines):
    """いま boxes/ にある箱を、一覧の2つのファイルの印の間に書く。lines＝作り直した箱の行"""
    def put(file, rows):
        path = os.path.join(SRC, file)
        s = open(path, encoding="utf-8").read()
        a, z = "\t# >>> boxes（tools/box.py が書く。手で直さない）\n", "\t# <<< boxes\n"
        i, j = s.index(a) + len(a), s.index(z)
        old = {m.group(1): ln for ln in s[i:j].splitlines() if (m := re.search(r'"id": "(\w+)"|pools/box_(\w+)\.gd', ln))}
        open(path, "w", encoding="utf-8", newline="\n").write(s[:i] + "".join((rows.get(b) or old.get(b, "")) + "\n" for b in ids() if rows.get(b) or old.get(b)) + s[j:])
    put("patterns.gd", lines)
    for f in os.listdir(os.path.join(SRC, "pools")):      # 原稿を消した箱は、ゲームからも消す
        m = re.fullmatch(r"box_(\w+)\.gd(\.uid)?", f)
        if m and m.group(1) not in ids():
            os.remove(os.path.join(SRC, "pools", f))
    have = [b for b in ids() if os.path.exists(os.path.join(SRC, "pools/box_%s.gd" % b))]
    put("pool_list.gd", {b: '\tpreload("pools/box_%s.gd"),' % b for b in have})


def pages():
    """みんなの箱を、札の絵つきのページにする（docs/boxes/。GitHub でそのまま見える）。誤りのある箱も、誤りつきで出す。"""
    out, pics, rows = os.path.join(ROOT, "docs/boxes"), art(), []
    os.makedirs(out, exist_ok=True)
    h = lambda x: re.sub(r"([\\`*_\[\]|~#])", lambda m: "&#%d;" % ord(m.group(1)), html.escape(str(x), quote=True))
    for f in os.listdir(out):
        if f.endswith(".md"):
            os.remove(os.path.join(out, f))
    for box in ids():
        b, errs, warns = check(box)
        head = lambda k: (b["head"].get(k) or [""])[0]
        n = b["count"]
        rows.append("| [%s](%s.md) | %s | %d | %s | %s |" % (h(head("name") or box), box, h(head("by")), len(b["cards"]), h(head("tag")), "直す所 %d" % len(errs) if errs else "遊べる"))
        o = ["# " + h(head("name") or box), "", h(head("tag")), "", "作った人：%s　／　%d枚（コモン%d・アンコモン%d・レア%d・神話%d）　／　[原稿](../../boxes/%s.txt)　／　[みんなの箱](README.md)" % (h(head("by")), len(b["cards"]), n["C"], n["U"], n["R"], n["M"], box), ""]
        if errs:
            o += ["## 直す所", ""] + ["- " + h(e) for e in errs] + [""]
        if head("word"):
            o += ["## この箱の言葉", ""] + ["- " + h(w.replace("｜", "：", 1)) for w in b["head"]["word"]] + [""]
        if b["decks"]:
            names = {c["id"]: c["name"] for c in b["cards"]}
            o += ["## はじめから使える山", ""] + ["- **%s**：%s（%s）" % (h(d[0]), h(d[1]), h("、".join("%s×%d" % (names[i], k) for i, k in collections.Counter(d[2]).items()))) for d in b["decks"]] + [""]
        for r, name in [("C", "コモン"), ("U", "アンコモン"), ("R", "レア"), ("M", "神話"), ("T", "効果で出る駒")]:
            cs = [c for c in b["cards"] + list(b["toks"].values()) if c["rar"] == r]
            if not cs:
                continue
            o += ["## %s（%d枚）" % (name, len(cs)), "", "<table>"]
            for i in range(0, len(cs), 4):
                o.append("<tr>")
                for c in cs[i:i + 4]:
                    pic = '<img src="../../art/thumbs/%s" width="150" loading="lazy"><br>' % pics[c["ink"]]["thumb"] if c["ink"] in pics else ""
                    info = [] if r == "T" else ["コスト%d" % c["cost"]]
                    info += ["%d/%d" % (c["atk"], c["hp"]) if c["kind"] == "m" else {"s": "呪文", "t": "罠"}[c["kind"]]] + ([c["color"]] if c["color"] != "無" else [])
                    text = ["・".join(c["kw"])] + c["text"].split("／")
                    o.append('<td valign="top" width="200">%s<b>%s</b><br>%s%s%s</td>' % (pic, h(c["name"]), "・".join(info), "".join("<br>" + h(t) for t in text if t), "<br><sub>%s</sub>" % h(c["flavor"].replace("／", " ")) if c["flavor"] else ""))
                o.append("</tr>")
            o += ["</table>", ""]
        if warns:
            o += ["<details><summary>注意 %d件（直さなくてもよい）</summary>" % len(warns), ""] + ["- " + h(w) for w in warns] + ["", "</details>", ""]
        open(os.path.join(out, box + ".md"), "w", encoding="utf-8", newline="\n").write("\n".join(o))
    top = ["# みんなの箱", "", "友達が作ったカードプールの一覧です。`boxes/` に原稿が入るたび、自動で作り直されます。", "", "| 箱 | 作った人 | 札 | 一言 | いま |", "|---|---|---|---|---|"]
    open(os.path.join(out, "README.md"), "w", encoding="utf-8", newline="\n").write("\n".join(top + rows) + "\n")


def find(words):
    free = "--free" in words
    words = [w for w in words if w != "--free"]
    used = collections.defaultdict(list)
    for b in ids():
        for c in load(b)[2]:
            used[c["ink"]].append(b)
    hit = [a for a in art().values() if all(w in " ".join([a["id"], a["name"], a["type"], a["kind"], a["note"]]) for w in words) and not (free and (used[a["id"]] or a["used"]))]
    for a in hit[:60]:
        print("%-5s %s〔%s・%s〕%s  art/thumbs/%s%s" % (a["id"], a["name"], a["kind"], a["type"], a["note"][:44], a["thumb"], "  使用中：" + "・".join(a["used"] + used[a["id"]]) if a["used"] or used[a["id"]] else ""))
    print("%d件%s" % (len(hit), "（先頭60件だけ）" if len(hit) > 60 else ""))


def main():
    a = sys.argv[1:]
    if not a or a[0] not in ("new", "check", "build", "art"):
        print(__doc__)
        return 1
    if a[0] == "art":
        find(a[1:])
        return 0
    if a[0] == "new":
        if len(a) < 2 or not re.fullmatch(r"[a-z][a-z0-9]{2,11}", a[1]):
            print("id は英小文字で始まる英小文字と数字（3〜12字）")
            return 1
        path = os.path.join(BOXES, a[1] + ".txt")
        taken = re.findall(r'"id": "(\w+)"', open(os.path.join(SRC, "patterns.gd"), encoding="utf-8").read())
        if os.path.exists(path) or a[1] in taken:
            print("もうある id：" + a[1])
            return 1
        s = open(os.path.join(BOXES, "_template.txt"), encoding="utf-8").read()
        open(path, "w", encoding="utf-8", newline="\n").write(s.replace("（箱の名前）", a[2] if len(a) > 2 else a[1]))
        print("作った：boxes/%s.txt　→ 札を書いたら python3 tools/box.py build %s" % (a[1], a[1]))
        return 0
    want, bad, lines = a[1:] or ids(), 0, {}
    for box in want:
        if box not in ids():
            print("boxes/%s.txt が無い" % box)
            bad += 1
            continue
        b, errs, warns = check(box)
        cost = collections.Counter(min(c["cost"], 7) for c in b["cards"])
        kinds = collections.Counter(c["kind"] for c in b["cards"])
        print("== %s「%s」 %d枚  C%d U%d R%d M%d  駒%d 呪文%d 罠%d  コスト %s" % (box, (b["head"].get("name") or ["?"])[0], len(b["cards"]), *(b["count"][r] for r in "CURM"), kinds["m"], kinds["s"], kinds["t"],
              " ".join("%s:%d" % ("7+" if k == 7 else k, cost[k]) for k in sorted(cost))))
        for w in warns:
            print("  注意 " + w)
        for e in errs:
            print("  × " + e)
        bad += len(errs)
        if a[0] == "build" and not errs:
            lines[box] = emit(b)
    if a[0] == "build":
        register(lines)
        pages()
    print("BOX %s 誤り%d%s" % ("ok" if not bad else "NG", bad, "（ゲームに入れた：%s）" % "・".join(lines) if lines else ""))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
