#!/usr/bin/env python3
"""五夜の箱（design/sets/a〜e.txt）を読み、札の文を効果に直し、検査し、一覧と箱のファイルを書き出す。
  python3 tools/sets_build.py check [a b …]   文の読み取り・字数・配分・重複・上位互換
  python3 tools/sets_build.py build [a b …]   検査のうえで design/sets/build/*.json と src/tag/pools/night_*.gd を書く
原稿の1行：希少度|名前|絵|コスト|攻/体 か 呪 か 罠|キーワード・キーワード|文（改行は ／）
文は決まった言い回しだけ。読めない文は誤りとして止める（＝札の文と効果がずれない）。
"""
import json, os, re, sys, collections
from words_gold import gold as to_gold      # 原稿に「マナ」と書いてあっても「ゴールド」で書き出す

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "design/sets")
INK = os.path.join(ROOT, "art/cards.json")
BOXES = "abcdemkus"          # m＝「看取られた太陽」（1箱だけの独立した箱。設計は design/mitori/）
SOLO = "mkus"               # 五夜とは別の箱。五夜と同じ性能や、準備中の絵の番号も受け付ける。
RAR = {"C": 0, "U": 1, "R": 2, "M": 3}
RAR_JP = {"C": "コモン", "U": "アンコモン", "R": "レア", "M": "神話"}
WANT = {"C": 64, "U": 42, "R": 32, "M": 12}
LEN = {"C": 28, "U": 42, "R": 52, "M": 44}           # 文の字数の上限（キーワードは数えない）
SCORE = {"C": 3.5, "U": 5.5, "R": 6.5, "M": 5.5}      # 読む量の点の上限

KW = {"突撃": "charge", "守護": "guard", "飛行": "fly", "猛毒": "poison", "不屈": "tough", "連撃": "twin",
      "貫通": "pierce", "吸血": "drain", "騎乗": "ride", "なだれ": "nadare"}
KW_JP = {v: k for k, v in KW.items()}

# ---- 対象の言葉。pick＝人が選ぶ
T = {
    "敵の駒1体": "pick_enemy_unit", "敵の駒か王": "pick_enemy", "味方の駒1体": "pick_ally", "相方の駒1体": "pick_mate",
    "傷ついた敵の駒1体": "pick_enemy_hurt", "攻撃力5以上の敵の駒1体": "pick_enemy_big", "攻撃力4以上の敵の駒1体": "pick_enemy_atk4",
    "攻撃力3以下の敵の駒1体": "pick_enemy_weak3",
    "飛行を持つ敵の駒1体": "pick_enemy_fly", "守護を持つ敵の駒1体": "pick_enemy_guard", "駒1体": "pick_any",
    "コスト3以下の敵の駒1体": "pick_enemy_cost3",
    "その駒": "picked", "この駒": "self", "ほかの味方の駒すべて": "ally_units", "味方の駒すべて": "all_allies",
    "敵の駒すべて": "enemy_units", "ほかの駒すべて": "other_units", "すべての駒": "all_units",
    "相方の駒すべて": "mate_units", "でたらめな敵の駒1体": "rand_enemy_unit", "でたらめな敵の駒2体": "rand_enemy_unit2",
    "でたらめな敵": "rand_enemy", "でたらめなほかの味方の駒1体": "rand_ally_other",
    "でたらめな駒1体": "rand_unit",
    "攻撃力がいちばん高い敵の駒": "top_enemy", "飛行を持たない敵の駒すべて": "enemy_ground",
    "傷ついた敵の駒すべて": "enemy_hurt_all", "攻撃力2以下の敵の駒すべて": "enemy_weak2_all", "攻撃力3以下の敵の駒すべて": "enemy_weak3_all",
    "攻撃力5以上の敵の駒すべて": "enemy_big_all", "攻撃力2以下の味方の駒すべて": "ally_small",
    "守護を持つほかの味方の駒すべて": "ally_guards", "飛行を持つ味方の駒すべて": "ally_flyers",
    "敵の王": "enemy_king", "味方の王": "my_king",
}
TRE = "|".join(sorted(map(re.escape, T), key=len, reverse=True))
KRE = "|".join(KW)
COUNT = {  # 数える言葉
    "その数": "omen", "この手番に味方が出した札の数": "played", "味方の駒の数": "allies", "この手番に倒れた駒の数": "fallen",
    "味方でいちばん高い攻撃力": "top_atk", "その駒の攻撃力": "picked_atk",
    "この対戦で倒れた味方の駒の数": "grave", "味方の罠の数": "traps", "この手番に味方の目配せが起きた数": "gazes", "この対戦で味方が使った宝の数": "loot",
}
CRE = "|".join(sorted(map(re.escape, COUNT), key=len, reverse=True))
ITEM = {"飴玉": "candy", "宝": "gold"}

# 行の頭（いつ起きるか）
HEAD = {
    "出たとき": "on", "倒れたとき": "die", "攻撃するとき": "attack", "味方の手番の始め": "start", "味方の手番の終わり": "end",
    "連携": "link", "戴冠": "crowned", "弔い": "mourn", "敵が王冠を持っていれば": "usurp",
    "敵の駒を倒すたび": "each_kill", "敵の王にダメージを与えるたび": "each_face", "ダメージを受けるたび": "each_hurt",
    "相方が駒を出すたび": "each_mate_unit", "相方が札を出すたび": "each_mate_play", "味方が札を出すたび": "each_play",
    "味方が駒を出すたび": "each_unit", "味方が呪文を使うたび": "each_spell", "相方が呪文を使うたび": "each_mate_spell",
    "味方が王冠を取るたび": "each_crown", "敵が王冠を取るたび": "each_uncrown",
    "ほかの味方の駒が倒れるたび": "each_ally_die", "ほかの駒が倒れるたび": "each_die", "味方が駒を捧げるたび": "each_offer",
    "味方が飴玉を使うたび": "each_candy", "味方が宝を使うたび": "each_gold", "味方の罠が開くたび": "each_trap",
    "目配せ": "gaze", "数え1": "count1", "数え2": "count2", "数え3": "count3", "数え4": "count4", "数え5": "count5", "味方の目配せが起きるたび": "each_gaze",
    "味方が血を払うたび": "each_blood", "味方がめくるたび": "each_omen", "土壇場": "brink",
    "敵が攻撃したとき": "trap:attack", "敵が呪文を使ったとき": "trap:spell", "敵が駒を出したとき": "trap:summoned",
}
HRE = "|".join(sorted(map(re.escape, HEAD), key=len, reverse=True))
CONDS = {"link", "brink", "crowned", "mourn", "usurp", "gaze", "count1", "count2", "count3", "count4", "count5"}


class Bad(Exception):
    pass


class Text:
    """1枚の札の文を読む。"""

    def __init__(self, card, tokens):
        self.c, self.tokens, self.fx, self.sent = card, tokens, {}, []
        self.last_token = None

    def tok(self, name):
        t = self.tokens.get(name)
        if not t:
            raise Bad("出す駒が決まっていない：" + name)
        self.last_token = t["id"]
        return t["id"]

    def target(self, w):
        t = T[w]
        if self.c["kind"] == "t" and t == "picked":
            return "ctx_unit"
        if self.c["kind"] != "m":
            if t in ("self",):
                raise Bad("呪文に「この駒」")
        return t

    def run(self):
        text = self.c["text"]
        if not text:
            if self.c["kind"] != "m":
                raise Bad("文が無い")
            return {}
        for line in text.split("／"):
            m = re.match(r"^(%s)：(.+)$" % HRE, line)
            n = re.match(r"^にぎわい(\d)：(.+)$", line)
            rise = re.fullmatch(r"浮上：(.+)", line) if self.c["box"] == "u" else None
            if rise:
                if self.c["kind"] != "m":
                    raise Bad("浮上は駒だけ：" + line)
                key, body = "rise", rise.group(1)
            elif self.c["box"] == "u" and line.startswith("離れたとき："):
                key, body = "leave", line.split("：", 1)[1]
            elif self.c["box"] == "u" and line == "相方が札を出すたび：この駒を起こす（1手番に2回まで）。":
                key, body = "tide_bite", "この駒を起こす（1手番に2回まで）。"
            elif self.c["box"] == "u" and line == "味方の浮上は、場に出たときにも起きる。":
                self.fx["rise_on_entry"] = [["tide_call", ""]]
                continue
            elif self.c["box"] == "s" and line == "味方のめくった数は2倍になる。":
                self.fx["omen_twice"] = [["omen_on", ""]]
                continue
            elif n:
                key, body = "busy%s" % n.group(1), n.group(2)
            elif m:
                key, body = HEAD[m.group(1)], m.group(2)
            else:
                if self.c["kind"] == "m":
                    raise Bad("いつ起きるかが無い：" + line)
                key, body = "on", line
            if key.startswith("trap:"):
                if self.c["kind"] != "t":
                    raise Bad("罠でない札に罠の時")
                self.fx["when"] = key[5:]
                key = "trap"
            if self.c["box"] == "k" and key == "on":
                blood = re.match(r"^血を([1-9]\d*)払う。", body)
                if blood:
                    if "blood" in self.fx:
                        raise Bad("血を払う文が2つ")
                    self.fx["blood"] = int(blood.group(1))
                    body = body[blood.end():]
            ops = self.body(body, key)
            if key in self.fx:
                self.fx[key] += ops
            else:
                self.fx[key] = ops
        if self.c["kind"] == "t" and "trap" not in self.fx:
            raise Bad("罠の時が無い")
        self.fix_picks()
        return self.fx

    def fix_picks(self):
        """選ぶ対象は1枚に1つ。2回目からは picked。条件の側だけで選ぶ形はそのまま。"""
        order = ["on"] + [k for k in self.fx if k in CONDS or k.startswith("busy")]
        seen = None
        for k in order:
            for op in self._flat(self.fx.get(k, [])):
                if len(op) > 1 and isinstance(op[1], str) and op[1].startswith("pick_"):
                    if seen is None:
                        seen = (k, op[1])
                    elif op[1] == seen[1]:
                        op[1] = "picked"
                    else:
                        raise Bad("選ぶ対象が2つ：%s と %s" % (seen[1], op[1]))
        for k, v in self.fx.items():
            if k in ("blood", "rise_on_entry", "omen_twice"):
                continue
            if k in ("die", "start", "end", "attack", "trap", "rise") or k.startswith("each_"):
                for op in self._flat(v):
                    if len(op) > 1 and isinstance(op[1], str) and op[1].startswith("pick_") and k != "trap":
                        raise Bad("自動で起きる効果（%s）が対象を選んでいる" % k)

    def _flat(self, ops):
        for op in ops:
            yield op
            for x in op:
                if isinstance(x, list) and x and isinstance(x[0], list):
                    for y in self._flat(x):
                        yield y

    def body(self, body, key):
        ops = []
        for s in re.findall(r"[^。]+。", body):
            self.sent.append(s)
            ops += self.sentence(s[:-1], key)
        rest = re.sub(r"[^。]+。", "", body)
        if rest:
            raise Bad("「。」で終わっていない：" + rest)
        return ops

    def sentence(self, s, key):
        M = lambda p: re.match("^" + p + "$", s)
        if self.c["box"] == "u":
            tide_ops = {
                ("each_mate_unit", "その駒の写しを1体出す"): ["tide_copy", "picked"],
                ("on", "ほかの味方の駒すべてを飲み、攻撃力と体力を得る"): ["tide_eat", "ally_units"],
                ("leave", "中身を出す"): ["tide_release", ""],
                ("die", "この札を相方の手札に加える"): ["rehand", "mate"],
                ("tide_bite", "この駒を起こす（1手番に2回まで）"): ["tide_ready", "self"],
                ("on", "つぎの敵の手番、敵がはじめに出す駒は、味方の場に出る"): ["tide_mouth", ""],
                ("on", "最後に倒れた味方の駒を自分の手札に加える"): ["regrave", "mine", "hand", "last", 1],
                ("rise", "敵の王と敵の駒すべてに2ダメージ"): [["dmg", "enemy_units", 2], ["dmg", "enemy_king", 2]],
                ("on", "この手番、相方のゴールド+2"): ["gift", "mate", 2],
                ("link", "さらに自分と相方は1枚ずつ引く"): ["draw", "both", 1],
                ("rise", "自分と相方の山札の、いちばん上の駒を1体ずつ場に出す"): ["recruit", "both", 99, 1],
                ("on", "つぎの味方の手番の始めに、敵の駒すべてを倒し、敵の王に6ダメージ"): ["tide_wave", "", 6],
                ("on", "つぎの味方の手番の始めに、敵の駒すべてを倒し、敵の王に4ダメージ"): ["tide_wave", "", 4],
                ("on", "この手番のあと、もう一度味方の手番になる"): ["tide_again", ""],
                ("on", "味方の駒すべてと敵の駒すべてを入れかえる"): ["tide_trade", ""],
                ("on", "すべての駒の攻撃力と体力を入れかえる"): ["tide_invert", "all_units"],
            }
            if (key, s) in tide_ops:
                ops = tide_ops[key, s]
                return ops if isinstance(ops[0], list) else [ops]
        # --- 凶星（箱 s。src/tag/ext/omen.gd）
        if self.c["box"] == "s":
            m = M(r"(?:(自分|自分と相方)の山札を)?めくる")
            if m:
                self.omen = {"自分": "me", "自分と相方": "both"}.get(m.group(1), "mate")
                return [["omen", self.omen]]
            m = M(r"(\d+)(以上|以下)なら、(.+)")
            if m:
                return [["omenif" if m.group(2) == "以上" else "omenless", "", int(m.group(1)), self.sentence(m.group(3), key)]]
            if M("駒なら、場に出す"):
                return [["omencast", self.omen]]
            if M("その札を山札の下へ送る"):
                return [["omendown", self.omen]]
            if M("この手番、味方の札はすべて「なだれ」になる"):
                return [["tilt", ""]]
            if M("この手番、相方の札はすべて「なだれ」になる"):
                return [["tilt", "mate"]]
            m = M(r"味方の王の体力を(\d+)にする")
            if m:
                return [["lifeto", "me", int(m.group(1))]]
            m = M(r"でたらめな敵に(\d+)ダメージを、その数だけ")
            if m:
                return [["omenrain", "rand_enemy", int(m.group(1))]]
            m = M(r"この手番、相方のゴールド\+(\d)")
            if m:
                return [["gift", "mate", int(m.group(1))]]
        # --- 途中の条件
        m = M(r"(戴冠|弔い|連携|目配せ|にぎわい\d|数え\d)なら、(.+)")
        if m:
            cond = {"戴冠": "crowned", "弔い": "mourn", "連携": "link", "目配せ": "gaze"}.get(m.group(1), ("count" if m.group(1)[0] == "数" else "busy") + m.group(1)[-1])
            return [["if", cond, self.sentence(m.group(2), key)]]
        # --- 捧げる
        m = M(r"(味方の駒1体|相方の駒1体)を捧げて、(.+)")
        if m:
            return [["offer", T[m.group(1)], self.sentence(m.group(2), key)]]
        m = M(r"(味方の駒1体|相方の駒1体)を捧げる")
        if m:
            return [["offer", T[m.group(1)], []]]
        m = M(r"味方の駒すべてを捧げて、1体につき、?(.+)")
        if m:
            return [["offerall", "", self.sentence(m.group(1), key)]]
        # --- 数だけ
        m = M(r"(%s)に、?(%s)(だけ|ぶん)(の)?ダメージ" % (TRE, CRE))
        if m:
            return [["dmgx", self.target(m.group(1)), COUNT[m.group(2)], 1]]
        m = M(r"(%s)に、?(%s)×(\d)ダメージ" % (TRE, CRE))
        if m:
            return [["dmgx", self.target(m.group(1)), COUNT[m.group(2)], int(m.group(3))]]
        m = M(r"(%s)に、?(%s)だけ\+(\d)/\+(\d)" % (TRE, CRE))
        if m:
            return [["buffx", self.target(m.group(1)), COUNT[m.group(2)], int(m.group(3)), int(m.group(4))]]
        m = M(r"味方の王を、?(%s)(だけ|ぶん)回復" % CRE)
        if m:
            return [["healx", "me", COUNT[m.group(1)], 1]]
        m = M(r"(%s)だけ引く" % CRE)
        if m:
            return [["drawx", "me", COUNT[m.group(1)], 1]]
        m = M(r"(.+\d/\d(?:（.+?）)?)を、?(%s)だけ出す" % CRE)
        if m:
            return [["summonx", self.tok(m.group(1)), COUNT[m.group(2)], 1]]
        # --- ダメージ
        m = M(r"敵の王と駒すべてに(\d+)ダメージ")
        if m:
            return [["dmg", "enemy_units", int(m.group(1))], ["dmg", "enemy_king", int(m.group(1))]]
        m = M(r"敵の駒1体に(\d+)ダメージ、余りは敵の王に")
        if m:
            return [["dmgover", "pick_enemy_unit", int(m.group(1))]]
        m = M(r"(%s)に(?:も)?(\d+)ダメージ" % TRE)
        if m:
            return [["dmg", self.target(m.group(1)), int(m.group(2))]]
        m = M(r"さらに(\d+)ダメージ")
        if m:
            return [["dmg", "picked", int(m.group(1))]]
        m = M(r"でたらめな敵に1ダメージを(\d+)回")
        if m:
            return [["pings", "rand_enemy", int(m.group(1))]]
        m = M(r"さいころを(\d)つ振り、敵の(王|駒か王)に合計ダメージ")
        if m:
            return [["dice", "enemy_king" if m.group(2) == "王" else "pick_enemy", int(m.group(1))]]
        # --- 強化・弱体
        m = M(r"(%s)に([+-]\d+)/([+-]\d+)" % TRE)
        if m:
            return [["buff", self.target(m.group(1)), int(m.group(2)), int(m.group(3))]]
        m = M(r"さらに\+(\d+)/\+(\d+)")
        if m:
            return [["buff", "picked", int(m.group(1)), int(m.group(2))]]
        m = M(r"(%s)の攻撃力([+-]\d+)" % TRE)
        if m:
            return [["buff", self.target(m.group(1)), int(m.group(2)), 0]]
        m = M(r"(%s)の体力\+(\d+)" % TRE)
        if m:
            return [["buff", self.target(m.group(1)), 0, int(m.group(2))]]
        m = M(r"(%s)の攻撃力と体力を2倍にする" % TRE)
        if m:
            return [["double", self.target(m.group(1)), 1]]
        m = M(r"(%s)の攻撃力を2倍にする" % TRE)
        if m:
            return [["double", self.target(m.group(1)), 0]]
        # --- キーワード
        m = M(r"(%s)に\+(\d+)/\+(\d+)と(%s)(?:と(%s))?を与える" % (TRE, KRE, KRE))
        if m:
            t = self.target(m.group(1))
            t2 = "picked" if t.startswith("pick_") else t
            out = [["buff", t, int(m.group(2)), int(m.group(3))], ["kw", t2, KW[m.group(4)]]]
            if m.group(5):
                out.append(["kw", t2, KW[m.group(5)]])
            return out
        m = M(r"(%s)に(%s)(?:と(%s))?を与える" % (TRE, KRE, KRE))
        if m:
            t = self.target(m.group(1))
            out = [["kw", t, KW[m.group(2)]]]
            if m.group(3):
                out.append(["kw", "picked" if t.startswith("pick_") else t, KW[m.group(3)]])
            return out
        m = M(r"(?:この駒は|さらに)(%s)(?:と(%s))?を得る" % (KRE, KRE))
        if m:
            return [["kw", "self", KW[k]] for k in m.groups() if k]
        m = M(r"(%s)のキーワードをすべて消す" % TRE)
        if m:
            return [["strip", self.target(m.group(1))]]
        # --- 回復・引く
        m = M(r"味方の王を(\d+)回復")
        if m:
            return [["heal", "me", int(m.group(1))]]
        if M(r"味方の王の体力を全回復する"):
            return [["heal", "me", 99]]
        if M(r"その攻撃力ぶん、味方の王を回復"):
            return [["healx", "me", "picked_atk", 1]]
        m = M(r"(?:もう)?(\d)枚引く")
        if m:
            return [["draw", "me", int(m.group(1))]]
        m = M(r"相方は(\d)枚引く")
        if m:
            return [["draw", "mate", int(m.group(1))]]
        m = M(r"自分と相方は(\d)枚ずつ引く")
        if m:
            return [["draw", "both", int(m.group(1))]]
        m = M(r"自分と相方は、手札が(\d)枚になるまで引く")
        if m:
            return [["fill", "both", int(m.group(1))]]
        if M(r"山札から、いちばんコストの高い駒を引く"):
            return [["fetch", "me", "high"]]
        # --- 出す
        m = M(r"(.+\d/\d(?:（.+?）)?)を(\d)体出す")
        if m:
            return [["summon", self.tok(m.group(1)), int(m.group(2))]]
        m = M(r"もう(\d)体出す")
        if m:
            if not self.last_token:
                raise Bad("「もう…体出す」の前に駒が無い")
            return [["summon", self.last_token, int(m.group(1))]]
        m = M(r"(.+\d/\d(?:（.+?）)?)を、場がいっぱいになるまで出す")
        if m:
            return [["summon", self.tok(m.group(1)), 7]]
        m = M(r"この駒の写しを(\d)体出す")
        if m:
            return [["clone", "self", int(m.group(1))]]
        if M(r"味方の駒すべての写しを出す"):
            return [["clone", "all_allies"]]
        m = M(r"この駒の攻撃力と体力を、(%s)と同じにする" % TRE)
        if m:
            return [["copy", self.target(m.group(1))]]
        m = M(r"(%s)の写しを(?:味方に)?出す" % TRE)
        if m:
            return [["clone", self.target(m.group(1))]]
        m = M(r"(%s)を(.+\d/\d)に変える" % TRE)
        if m:
            return [["morph", self.target(m.group(1)), self.tok(m.group(2))]]
        if M(r"自分と相方の山札から、駒を1体ずつ出す"):
            return [["recruit", "both", 99, 1]]
        m = M(r"山札から、コスト(\d)以下の駒を(\d)体出す")
        if m:
            return [["recruit", "me", int(m.group(1)), int(m.group(2))]]
        # --- 看取られた太陽（箱 m。src/tag/ext/mitori.gd）
        m = M(r"(%s)を石にする" % TRE)
        if m:
            return [["stone", self.target(m.group(1))]]
        m = M(r"(%s)を居なかったことにする" % TRE)
        if m:
            return [["vanish", self.target(m.group(1))]]
        if M(r"この手番、味方の駒を1体多く数える"):
            return [["countplus", "me", 1]]
        if M(r"この手番、味方の目配せと数えはいつでも起きる"):
            return [["always", "me"]]
        if M(r"この手番、味方の駒は、敵の駒を倒すたびに起きる"):
            return [["rampage", "me"]]
        if M(r"自分と相方の手札を入れ替える"):
            return [["swaphands", ""]]
        m = M(r"(相方に|自分は|自分と相方は)?(.+?)を(\d)(?:つ|枚)(?:ずつ)?(渡す|得る)")
        if m and m.group(2) not in ITEM and m.group(2) in self.tokens and self.tokens[m.group(2)]["kind"] == "s":
            who = {"相方に": "mate", "自分と相方は": "both"}.get(m.group(1), "me")
            return [["give", who, self.tokens[m.group(2)]["id"], int(m.group(3))]]
        # --- 倒す・戻す・止める・起こす
        m = M(r"(%s)を倒す" % TRE)
        if m:
            return [["destroy", self.target(m.group(1))]]
        m = M(r"(%s)を持ち主の手札に戻す" % TRE)
        if m:
            return [["bounce", self.target(m.group(1))]]
        m = M(r"(%s)は次の手番動けない" % TRE)
        if m:
            return [["sleep", self.target(m.group(1))]]
        m = M(r"(%s)を起こす" % TRE)
        if m:
            return [["ready", self.target(m.group(1))]]
        m = M(r"(%s)の体力を(\d)にする" % TRE)
        if m:
            return [["sethp", self.target(m.group(1)), int(m.group(2))]]
        m = M(r"攻撃力がいちばん高い味方の駒が、(%s)と戦う" % TRE)
        if m:
            return [["champ", self.target(m.group(1))]]
        m = M(r"(%s)と戦う" % TRE)
        if m:
            return [["fight", self.target(m.group(1))]]
        m = M(r"(%s)を奪う" % TRE)
        if m:
            target = self.target(m.group(1))
            if self.c["box"] in "kus" and target == "pick_enemy_unit":
                target = "pick_enemy_take"
            return [["steal", target]]
        # --- 倒れた駒
        if M(r"この札を手札に加える"):
            return [["rehand", "self"]]
        if M(r"この札を相方の手札に加える"):
            return [["toss", "mate"]]
        m = M(r"最後に倒れた(味方|相方)の駒を手札に加える")
        if m:
            return [["regrave", "mine" if m.group(1) == "味方" else "mate", "hand", "last", 1]]
        m = M(r"最後に倒れた味方の駒を場に出す")
        if m:
            return [["regrave", "mine", "field", "last", 1]]
        m = M(r"倒れた味方の駒を、コストの高い順に(\d)体場に出す")
        if m:
            return [["regrave", "mine", "field", "high", int(m.group(1))]]
        m = M(r"倒れた敵の駒を、コストの高い順に(\d)体味方に出す")
        if m:
            return [["regrave", "foe", "field", "high", int(m.group(1))]]
        if M(r"この手番に倒れた味方の駒をすべて場に出す"):
            return [["regrave", "mine", "field", "turn", 9]]
        if M(r"この手番に倒れた駒をすべて味方に出す"):
            return [["regrave", "any", "field", "turn", 9]]
        if M(r"この対戦で倒れた自分の駒をすべて手札に加える"):
            return [["regrave", "me", "hand", "all", 9]]
        # --- マナ・手番
        m = M(r"この手番、相方に(\d)ゴールドを渡す")
        if m:
            return [["gift", "mate", int(m.group(1))]]
        m = M(r"この手番、味方のゴールド\+(\d+)")
        if m:
            return [["mana", "me", int(m.group(1))]]
        # --- 王冠
        if M(r"王冠を得る"):
            return [["crown", "me"]]
        if M(r"相方が王冠を得る"):
            return [["crown", "mate"]]
        if M(r"その持ち主が王冠を得る"):
            return [["crown", "picked"]]
        if M(r"王冠を持っていないチームの駒をすべて倒す"):
            return [["judge", ""]]
        if M(r"これから、王冠で引く枚数が2枚になる"):
            return [["crownup", "", 2]]
        # --- 飴玉・宝
        m = M(r"(飴玉|宝)を(\d)つ得る")
        if m:
            return [["give", "me", ITEM[m.group(1)], int(m.group(2))]]
        m = M(r"相方に(飴玉|宝)を(\d)つ渡す")
        if m:
            return [["give", "mate", ITEM[m.group(1)], int(m.group(2))]]
        m = M(r"自分と相方は(飴玉|宝)を(\d)つずつ得る")
        if m:
            return [["give", "both", ITEM[m.group(1)], int(m.group(2))]]
        m = M(r"(飴玉|宝)を、手札がいっぱいになるまで得る")
        if m:
            return [["give", "me", ITEM[m.group(1)], 9]]
        # --- 王
        if M(r"味方の王と敵の王の体力を入れかえる"):
            return [["swaplife", ""]]
        if M(r"敵の王の体力を半分にする"):
            return [["halve", "enemy_king"]]
        if M(r"次の味方の手番まで、味方の王はダメージを受けない"):
            return [["ward", "me"]]
        if M(r"味方の王は、つぎに倒れるとき体力10で立ち上がる"):
            return [["phoenix", "me", 10]]
        # --- 罠
        if M(r"その攻撃を止める"):
            return [["cancel", ""]]
        if M(r"その呪文を打ち消す"):
            return [["cancel", ""]]
        if M(r"もう一度行う"):
            return [["repeat", ""]]
        raise Bad("読めない文：「%s」" % s)


def load(box):
    path = os.path.join(SRC, box + ".txt")
    head, tokens, cards, group = {}, {}, [], None
    n = 0
    if box in "kus":
        group = "無"
    for i, raw in enumerate(open(path, encoding="utf-8"), 1):
        ln = to_gold(raw.strip())
        if not ln or ln.startswith("#"):
            continue
        if ln.startswith("@"):               # @赤 組の名前｜遊び方
            m = re.match(r"^@(\S)\s+([^｜]+)｜(.+)$", ln)
            group = m.group(1)
            head.setdefault("groups", {})[group] = {"name": m.group(2), "note": m.group(3)}
            continue
        if ln.startswith("="):               # =キー 値
            k, v = ln[1:].split(" ", 1)
            head.setdefault(k, []).append(v)
            continue
        p = [x.strip() for x in ln.split("|")]
        if p[0] == "T":                      # T|名前|id|絵|攻/体 か 呪|キーワード|文
            name = p[1]
            kws = [k for k in p[5].split("・") if k]
            show = name + p[4] if "/" in p[4] else name
            t = {"id": p[2], "name": name, "ink": p[3], "kind": "m" if "/" in p[4] else "s", "kw": kws, "text": p[6] if len(p) > 6 else "",
                 "cost": 0, "token": True, "line": i, "box": box, "rar": "T", "color": "無"}
            if "/" in p[4]:
                t["atk"], t["hp"] = map(int, p[4].split("/"))
            else:
                t["atk"] = t["hp"] = 0
            tokens[show] = t
            if kws:
                tokens[show + "（" + "・".join(kws) + "）"] = t
            continue
        if len(p) != 7:
            raise SystemExit("%s:%d 区切りの数が違う（%d）：%s" % (path, i, len(p), ln))
        n += 1
        kind = {"呪": "s", "罠": "t"}.get(p[4], "m")
        c = {"id": "%s%03d" % ("n" + box, n), "box": box, "no": n, "rar": p[0], "name": p[1], "ink": p[2], "cost": int(p[3]), "kind": kind,
             "atk": 0, "hp": 0, "kw": [k for k in p[5].split("・") if k], "text": p[6], "color": group, "line": i}
        if kind == "m":
            c["atk"], c["hp"] = map(int, p[4].split("/"))
        cards.append(c)
    return head, tokens, cards


def score(c, tx):
    """読む量の点：キーワード 0.5、文 1、いつ起きるか（条件・たび）0.5〜1、選ぶ 0.5、全体に及ぶ 0.5。"""
    v = 0.5 * len(c["kw"])
    fx = c["fx"]
    for k, ops in fx.items():
        if k == "blood":
            v += 0.75
            continue
        if k == "when":
            continue
        if k in CONDS or k.startswith("busy"):
            v += 0.5
        elif k.startswith("each_"):
            v += 1.0
        elif k in ("start", "end"):
            v += 0.75
        elif k in ("die", "attack", "trap"):
            v += 0.5
        for op in ops:
            if op[0] == "if":
                v += 0.5
            v += 0.75
            if len(op) > 1 and isinstance(op[1], str) and op[1].startswith("pick_"):
                v += 0.25
            if len(op) > 1 and op[1] in ("enemy_units", "ally_units", "all_units", "other_units", "all_allies"):
                v += 0.25
    return round(v, 2)


def fxkey(c):
    return json.dumps(c["fx"], ensure_ascii=False, sort_keys=True)


def upgrades(cards):
    """同じ種類で、コストが軽いか同じ・数字が同じか上・キーワードと効果を全部含む＝完全な上位互換。"""
    out = []
    def eff(c):
        s = set()
        for k, ops in c["fx"].items():
            if k == "blood":
                continue
            if k == "when":
                s.add(("when", ops))
                continue
            for op in ops:
                s.add((k, json.dumps(op, ensure_ascii=False)))
        return s
    es = {c["id"]: eff(c) for c in cards}
    bad = ("my_king", '["crown", "picked"]', "rand_unit")
    for a in cards:
        for b in cards:
            if a is b or a["kind"] != b["kind"] or a["cost"] > b["cost"] or a["fx"].get("blood", 0) > b["fx"].get("blood", 0):
                continue
            if a["kind"] == "m" and (a["atk"] < b["atk"] or a["hp"] < b["hp"]):
                continue
            if not set(b["kw"]) <= set(a["kw"]) or not es[b["id"]] <= es[a["id"]]:
                continue
            if any(x in e[1] for e in es[a["id"]] - es[b["id"]] for x in bad):
                continue          # 余分な効果が損（味方の王へのダメージ）なら上位互換とは言わない
            out.append((a, b))
    return out


# ---------------------------------------------------------------- 箱のファイル（src/tag/pools/night_<箱>.gd）を書き出す
COL = {"赤": "r", "青": "u", "緑": "g", "紫": "p", "黄": "y", "無": ""}
BY = "6.3 astra＋Opus 5.6"
PACK = {"packs": 8, "size": 5, "slots": [{"C": 100}, {"C": 100}, {"C": 100}, {"U": 100}, {"U": 12, "R": 63, "M": 25}], "limit": {"R": [3, 7], "M": [1, 3]}}
BLOOD_PACK = {"packs": 6, "size": 5, "slots": [{"C": 100}, {"C": 100}, {"C": 60, "U": 40}, {"U": 100}, {"R": 78, "M": 22}],
              "limit": {"R": [3, 6], "M": [0, 2]}, "fixed_slots": True}
BLOOD_RULES = {"mana_first": 1, "personal_mana": 1, "life": 25, "second_mana": 0, "coins": 1, "hand_second": 3}
# どの作り方でも、後攻は手札3枚（先攻と同じ）＋チームでコイン1枚。
# 12-27 に4枚も測ったが、入れない：二番勝負（800戦ずつ）で先攻の勝ちが 56.3% → 37.5% に落ちる。「4枚が良い」（61.0→47.2%）は、くじで組んだ山だけの数字だった。
BLOOD_BUILD_RULES = {}
# 満潮のコインは、これ以外の決まりを血盟と共有し、作り方ごとに測った値を使う。
TIDE_RULES = {**BLOOD_RULES, "hand_second": 4}      # 満潮は後攻の手札4枚＋コイン1枚（MS 3周目・最強ボットどうし：先攻は用意された山 48.7%・二番勝負 50.0%。手札3枚＋コイン1枚だと 63.6・61.2）
TIDE_BUILD_RULES = {}
STAR_RULES = {**BLOOD_RULES}
STAR_BUILD_RULES = {}
# 作り方ごとの決まり：後攻が強すぎた所は、後攻の最初の手札を先攻と同じ 3 枚に（コインは1枚のまま。12-26：1手読み〜最強の3段のボットで、五分をまたぐ決まり）
H3 = {"hand_second": 3}
BUILD_RULES = {**{b: {"preset": H3, "swap": H3, "sealed": H3} for b in "acde"}, "m": {"preset": H3}}
CURVE = [5, 11, 4]
RATES = os.path.join(ROOT, "design/sets/rates.txt")      # ボットの物差し（tools/rates.gd の測定 → tools/rates_merge.py）
FLAGS = {"b": {"charge_wakes": True, "crown_open": True, "bot_eyes": True}}
# 札の文にこの形があれば、札の説明にその言葉を出す（書いていない言葉は、言葉そのもの）
WORD_RE = {"血を払う": r"血を\d+払う", "攻撃回数": "起こす", "捧げる": "捧げ", "〜たび": "たび：", "倒れた駒": "倒れた(駒|味方の駒|敵の駒|自分の駒|相方の駒)"}
KNOWN = {"連携", "戴冠", "弔い", "罠", "目配せ"} | set(KW)


def gd(x):
    return json.dumps(x, ensure_ascii=False)


def mounts(cards):
    """騎乗の札は、出たとき・連携に「選ぶ対象」を持てない（重ねる相手を選ぶので、対象が2つになる）。ほかの効果欄も持てない（重なった駒は元の札の効果で動く）。"""
    out = []
    for c in cards:
        if "騎乗" not in c["kw"]:
            continue
        for k, ops in c["fx"].items():
            if k not in ("on", "link"):
                out.append("%s 騎乗の札に %s は置けない" % (c["name"], k))
            elif '"pick_' in json.dumps(ops):
                out.append("%s 騎乗の札が対象を選んでいる" % c["name"])
    return out


def side_files(boxes, errs):
    """pairs.txt（色の組のひとこと）と decks.txt（用意された山）を読む。"""
    pairs, decks = collections.defaultdict(dict), collections.defaultdict(list)
    path = os.path.join(SRC, "pairs.txt")
    for ln in open(path, encoding="utf-8") if os.path.exists(path) else []:
        if ln.count("|") != 2 or ln.startswith("#"):
            continue
        b, two, note = ln.strip().split("|")
        key = "".join(sorted((COL[x] for x in two), key="rugpy".index))
        if len(note) > 30:
            errs.append("%s %s のひとことが %d字（30字まで）" % (b, two, len(note)))
        pairs[b][key] = note
    path = os.path.join(SRC, "decks.txt")
    for ln in open(path, encoding="utf-8") if os.path.exists(path) else []:
        f = ln.strip().split("|")
        if len(f) != 5 or ln.startswith("#") or f[0] not in boxes:
            continue
        by_name = {c["name"]: c for c in boxes[f[0]][2]}
        ids = []
        for it in f[4].split("、"):
            nm, n = it.rsplit("×", 1)
            if nm not in by_name:
                errs.append("%s 山「%s」：札が無い %s" % (f[0], f[2], nm))
                continue
            c = by_name[nm]
            if c["color"] != "無" and c["color"] not in f[3]:
                errs.append("%s 山「%s」：色がちがう %s" % (f[0], f[2], nm))
            ids += [c["id"]] * int(n)
        if len(ids) != 20:
            errs.append("%s 山「%s」が %d枚" % (f[0], f[2], len(ids)))
        two = "".join(sorted((COL[x] for x in f[3]), key="rugpy".index))
        decks[f[0]].append((f[2], two, ids))
    for b in ("k", "u", "s"):
        if b not in boxes:
            continue
        head, _, cards = boxes[b]
        ids = {c["id"] for c in cards}
        for line in head.get("preset", []):
            name, note, nums = line.split("｜")
            deck = ["n" + b + n for n in nums.split()]
            if len(deck) != 20 or not set(deck) <= ids or any(n > 2 for n in collections.Counter(deck).values()):
                errs.append("%s 山「%s」：20枚・同じ札2枚まで・箱の札だけ" % (b, name))
            decks[b].append((name, note, deck))
    for b in boxes:
        if b not in "kus" and len(pairs[b]) != 10:
            errs.append("%s 色の組のひとことが %d個（10個）" % (b, len(pairs[b])))
        if len(decks[b]) != 2:
            errs.append("%s 用意された山が %d個（2個）" % (b, len(decks[b])))
    return pairs, decks


NG_FLAVOR = ["という。", "静かに", "ひっそり", "だけが残った", "だけが知っている", "かもしれない", "のようだった。", "――", "…"]


def flavor(b, cards, toks, errs, warns):
    """flavor_<箱>.txt：名前｜文（改行は ／）。無い箱は何もしない。字数・言い回し・重なりを見る。"""
    path = os.path.join(SRC, "flavor_%s.txt" % b)
    out = {}
    if not os.path.exists(path):
        return out
    by = {c["name"]: c for c in cards + list(toks.values())}
    ends = collections.Counter()
    for i, ln in enumerate(open(path, encoding="utf-8"), 1):
        ln = ln.strip()
        if not ln or ln.startswith("#"):
            continue
        nm, tx = ln.split("｜")[:2]
        if nm not in by:
            errs.append("flavor_%s:%d 札が無い：%s" % (b, i, nm))
            continue
        if by[nm]["id"] in out:
            errs.append("flavor_%s:%d 同じ札に2つ：%s" % (b, i, nm))
        n = len(tx.replace("／", ""))
        if n > 58:
            warns.append("flavor_%s:%d %s %d字（58字まで）" % (b, i, nm, n))
        for w in NG_FLAVOR:
            if w in tx:
                warns.append("flavor_%s:%d %s 言い回し「%s」" % (b, i, nm, w))
        ends[tx[-5:]] += 1
        out[by[nm]["id"]] = tx.replace("／", "\n")
    for c in by.values():
        if c["id"] not in out:
            warns.append("フレーバーが無い：" + c["name"])
    for e, n in ends.items():
        if n > 4:
            warns.append("文の終わりが %d枚で同じ：「%s」" % (n, e))
    return out


def used_words(cards, toks):
    """箱で使うキーワード（効果で与える物も）と、条件つきの効果のキー。"""
    kw, trig = set(), set()
    for c in cards + list(toks.values()):
        kw |= set(c["kwid"])
        for k in c["fx"]:
            if k in CONDS or k.startswith("busy"):
                trig.add(k)
        for m in re.findall(r'"kw", "[^"]*", "(\w+)"', json.dumps(c["fx"])):
            kw.add(m)
    order = list(KW.values())
    return [k for k in order if k in kw], sorted(trig, key=lambda t: (not t.startswith("link"), t))


def emit(b, head, toks, cards, pairs, decks, flav=None):
    kw, trig = used_words(cards, toks)
    blood = b == "k"
    tide = b == "u"
    star = b == "s"
    uncolored = blood or tide or star
    if tide:
        kw = sorted(kw, key=["charge", "guard", "pierce", "twin"].index)
        trig.append("rise")
    if star:
        kw = sorted(kw, key=["charge", "guard", "nadare"].index)
    if blood:
        kw = sorted(kw, key=["charge", "guard", "drain", "tough"].index)
    words = {}
    for w in head.get("word", []):
        nm, desc = w.split("｜", 1)
        if nm not in KNOWN and not re.fullmatch(r"(にぎわい|数え)\d", nm):
            words[nm] = desc
    o = []
    o.append("extends RefCounted")
    if blood:
        o.append("## 箱「血盟」。tools/sets_build.py が design/sets/k.txt から書き出す。手で直さない。")
    elif star:
        o.append("## 箱「凶星」。tools/sets_build.py が design/sets/s.txt から書き出す。手で直さない。")
    elif tide:
        o.append("## 箱「満潮」。tools/sets_build.py が design/sets/u.txt から書き出す。手で直さない。")
    else:
        o.append("## 箱「%s」（%s・五夜の箱の %s）。このファイルは tools/sets_build.py が design/sets/%s.txt から書き出す。手で直さない（直すのは原稿のほう）。" % (head["name"][0], "night_" + b, head["night"][0], b))
        o.append("## 原案 Opus 5.6・見直しと最終判断 6.3 astra。方針は design/sets/README.md。効果は src/tag/ext/（crown・fair・feast・ride・night）。")
    o.append("")
    o.append("const ID := %s" % gd("night_" + b))
    o.append("const NAME := %s" % gd(head["name"][0]))
    o.append("const BY := %s" % gd("Claude Code" if tide or star else "Opus 5.6" if uncolored else BY))
    o.append("const NOTE := %s" % gd(head["tag"][0]))
    o.append("const KW := %s" % gd(kw))
    o.append("const TRIG := %s" % gd(trig))
    o.append("const RULES := %s" % gd(STAR_RULES if star else TIDE_RULES if tide else BLOOD_RULES if blood else {"personal_mana": 1, "colors": 2}))
    if uncolored or b in BUILD_RULES:
        o.append("const BUILD_RULES := %s" % gd(STAR_BUILD_RULES if star else TIDE_BUILD_RULES if tide else BLOOD_BUILD_RULES if blood else BUILD_RULES[b]))
    o.append("const FLAGS := %s" % gd({"charge_wakes": True, "bot_eyes": True, "blood_rules": True, "touch_loop": True} if blood else {"charge_wakes": True, "bot_eyes": True, "art_pending": True, "sealed_slots": True, "uncolored": True, "touch_loop": True} if tide or star
        else FLAGS.get(b, {"charge_wakes": True, "bot_eyes": True})))
    o.append("## キーワードでも条件でもない、この箱の言葉。WORD_RE＝札の文にこの形があれば説明に出す（無い言葉は、言葉そのもの）。")
    o.append("const WORDS := %s" % gd(words))
    word_re = {**WORD_RE, "戦う": "戦う", "奪う": "奪う", "効果で出た駒": r"(場に出す|を[12１２]体出す|写し)"} if tide else WORD_RE
    o.append("const WORD_RE := %s" % gd({k: v for k, v in word_re.items() if k in words}))
    o.append("const COLOR_MARK := %s" % gd({} if uncolored else {"y": "光"}))
    o.append("## 色のひとこと（原稿の「@色 組の名前｜遊び方」。色えらびで紋に触れたとき）。")
    o.append("const COLOR_NOTE := %s" % gd({COL[c]: "%s：%s" % (g["name"], g["note"]) for c, g in head.get("groups", {}).items() if COL[c]}))
    names, notes, pre = {}, {}, {}
    for i, (nm, two, ids) in enumerate(decks):
        k = "ab"[i]
        names[k], notes[k], pre[k] = nm, two if uncolored else pairs[two], ids
    o.append("const PRESET_NAME := %s" % gd(names))
    o.append("const PRESET_NOTE := %s" % gd(notes))
    o.append("const PRESET := {")
    for k in pre:
        o.append("\t%s: %s," % (gd(k), gd(pre[k])))
    o.append("}")
    o.append("const TABA := []")
    o.append("const PACK := %s" % gd(BLOOD_PACK if uncolored else PACK))
    if head.get("side"):
        o.append("## 夜（二番勝負の開封）：席ごとに1つずつ配り、own パックまでは自分の夜の札だけから、残りは箱の全部から引く。")
        o.append("const SIDES := [")
        for l in head["side"]:
            k, nm, two, ids = l.split("｜")
            o.append("\t%s," % gd({"id": k, "name": nm, "note": two, "own": 3, "cards": ["n%s%s" % (b, x) for x in ids.split()]}))
        o.append("]")
    o.append("const BOT_CURVE := %s" % gd(CURVE))
    o.append("## 色の組のひとこと。キーは色の id を r・u・g・p・y の順に。")
    o.append("const PAIR_NOTE := {")
    for k in sorted(pairs, key=lambda x: ["rugpy".index(y) for y in x]):
        o.append("\t%s: %s," % (gd(k), gd(pairs[k])))
    o.append("}")
    for title, name, val in [("希少度（C・U・R・M）", "RARITY", lambda c: c["rar"]), ("色（r 赤・u 青・g 緑・p 紫・y 黄。空は無色）", "COLOR", lambda c: COL[c["color"]])]:
        if uncolored and name == "COLOR":
            o.append("const COLOR := {}")
            continue
        o.append("## " + title)
        o.append("const %s := {" % name)
        for i in range(0, len(cards), 10):
            o.append("\t" + " ".join("%s: %s," % (gd(c["id"]), gd(val(c))) for c in cards[i:i + 10]))
        o.append("}")
    if flav:
        o.append("## 札の下に小さく出る文（原稿は design/sets/flavor_%s.txt）。" % b)
        o.append("const FLAVOR := {")
        for k in sorted(flav):
            o.append("\t%s: %s," % (gd(k), gd(flav[k])))
        o.append("}")
    rate = {}
    if os.path.exists(RATES):
        for ln in open(RATES, encoding="utf-8"):
            f = ln.strip().split("｜")
            if len(f) == 4 and f[0].startswith("n" + b):
                rate[f[0]] = float(f[1])
    if len(rate) == len(cards):
        o.append("## 札の点（ボットが山を組むときの物差し。自動対戦の測定から。箔のぶんは Cards.rate が足す）")
        o.append("const RATE := {")
        for i in range(0, len(cards), 10):
            o.append("\t" + " ".join("%s: %s," % (gd(c["id"]), rate[c["id"]]) for c in cards[i:i + 10]))
        o.append("}")
    o.append("")
    o.append("")
    if tide:
        with open(os.path.join(ROOT, "design/michishio/old_cards.txt"), encoding="utf-8") as src:
            old = next(line.strip().split("|") for line in src if line.startswith("M|引き潮|"))
        o.append("const OLD_HEADLINER_FLAVOR := " + gd(old[7]))
        o.append("")
        o.append("")
    o.append("static func build(add: Callable%s) -> void:" % (", old_headliner: bool = false" if tide else ""))
    last = None
    for c in cards + list(toks.values()):
        g = "札から出る物（山には入らない）" if c.get("token") else {"赤": "赤", "青": "青", "緑": "緑", "紫": "紫", "黄": "黄", "無": "無色"}[c["color"]]
        if g != last:
            o.append("\t# ---- " + g)
            last = g
        fx = dict(c["fx"])
        if c.get("token"):
            fx["token"] = True
        indent = "\t"
        if tide and c["id"] == "nu181":
            o.append("\tif old_headliner:")
            o.append("\t\tadd.call(\"nu181\", %s, \"u181\", \"s\", %d, 0, 0, [], %s, {\"on\": [[\"tide_again\", \"\"]]})" %
                     (gd(old[1]), int(old[3]), gd(old[6])))
            o.append("\telse:")
            indent += "\t"
        o.append(indent + "add.call(%s, %s, %s, %s, %d, %d, %d, %s, %s, %s)" % (gd(c["id"]), gd(c["name"]), gd(c["ink"]), gd(c["kind"]), c["cost"], c["atk"], c["hp"],
            gd(c["kwid"]), gd(c["text"].replace("／", "\n")), gd(fx)))
    out = os.path.join(ROOT, "src/tag/pools/night_%s.gd" % b)
    open(out, "w", encoding="utf-8").write("\n".join(o) + "\n")
    print("→ src/tag/pools/night_%s.gd　言葉 %s ｜ %s ｜ %s" % (b, "・".join(KW_JP[k] for k in kw), " ".join(trig), "・".join(words)))


def main():
    mode = sys.argv[1] if len(sys.argv) > 1 else "check"
    want = [x for x in sys.argv[2:] if x in BOXES] or [b for b in BOXES if os.path.exists(os.path.join(SRC, b + ".txt"))]
    ink = {c["id"]: c for c in json.load(open(INK))} if any(b not in "kus" for b in want) else {}
    errs, warns, boxes = [], [], {}
    for b in want:
        head, tokens, cards = load(b)
        toks = {t["id"]: t for t in tokens.values()}
        inks = {}
        for c in list(toks.values()) + cards:
            c["kwid"] = [KW.get(k) for k in c["kw"]]
            where = "%s:%d %s" % (b, c["line"], c["name"])
            if None in c["kwid"]:
                errs.append(where + " 知らないキーワード " + "・".join(c["kw"]))
            tx = Text(c, tokens)
            try:
                c["fx"] = tx.run()
            except Bad as e:
                errs.append(where + "　" + str(e))
                c["fx"] = {}
            c["score"] = score(c, tx)
            c["len"] = len(c["text"].replace("／", ""))
            if c["ink"] not in ink and not ((b == "m" and c["ink"].startswith("m")) or (b == "k" and re.fullmatch(r"b\d{3}", c["ink"])) or (b == "s" and re.fullmatch(r"[bus]\d{3}", c["ink"])) or (b == "u" and re.fullmatch(r"u\d{3}", c["ink"]))):
                errs.append(where + " 絵が無い " + c["ink"])
            if c["ink"] in inks:
                errs.append(where + " 絵 %s は %s と同じ" % (c["ink"], inks[c["ink"]]))
            inks[c["ink"]] = c["name"]
            if c.get("token"):
                continue
            if c["len"] > LEN[c["rar"]]:
                warns.append("%s 〔%s〕%d字（上限%d）" % (where, c["rar"], c["len"], LEN[c["rar"]]))
            if c["score"] > SCORE[c["rar"]]:
                warns.append("%s 〔%s〕読む量 %.2f（上限%.1f）" % (where, c["rar"], c["score"], SCORE[c["rar"]]))
        for a, z in upgrades(cards):
            (warns if b in "kus" else errs).append("%s 上位互換：%s(%s) ≧ %s(%s)" % (b, a["name"], a["rar"], z["name"], z["rar"]))
        boxes[b] = (head, toks, cards)
        errs += ["%s %s" % (b, x) for x in mounts(cards)]
    pairs, decks = side_files(boxes, errs)
    flavs = {b: flavor(b, cards, toks, errs, warns) for b, (_, toks, cards) in boxes.items()}
    # 箱をまたぐ重複
    seen, names = {}, {}
    for b, (_, _, cards) in boxes.items():
        for c in cards:
            k = (c["kind"], c["cost"], c["atk"], c["hp"], tuple(sorted(c["kw"])), fxkey(c), b if b in SOLO else "")
            if k in seen:
                (warns if b in "us" else errs).append("同じ性能：%s（%s）と %s（%s）" % (c["name"], b, seen[k]["name"], seen[k]["box"]))
            seen[k] = c
            if c["name"] in names and "u" not in (b, names[c["name"]]["box"]) and (b in SOLO) == (names[c["name"]]["box"] in SOLO):
                errs.append("同じ名前：%s（%s と %s）" % (c["name"], b, names[c["name"]]["box"]))
            names[c["name"]] = c
    for b, (head, toks, cards) in boxes.items():
        r = collections.Counter(c["rar"] for c in cards)
        g = collections.Counter((c["color"], c["rar"]) for c in cards)
        cost = collections.Counter(min(c["cost"], 8) for c in cards)
        low = sum(v for k, v in cost.items() if k <= 1)
        mid = sum(v for k, v in cost.items() if 2 <= k <= 4)
        kinds = collections.Counter(c["kind"] for c in cards)
        print("== %s %d枚 希少度 %s  駒%d 呪文%d 罠%d  コスト %s  0-1:%d 2-4:%d 5+:%d 平均%.2f" % (
            b, len(cards), dict(r), kinds["m"], kinds["s"], kinds["t"], " ".join("%d:%d" % (k, cost[k]) for k in sorted(cost)), low, mid,
            len(cards) - low - mid, sum(c["cost"] for c in cards) / max(1, len(cards))))
        for col in "赤青緑紫黄無":
            print("   %s C%d U%d R%d M%d" % (col, g[(col, "C")], g[(col, "U")], g[(col, "R")], g[(col, "M")]), end="")
        print()
        sc = {x: [c["score"] for c in cards if c["rar"] == x] for x in "CURM"}
        ln = {x: [c["len"] for c in cards if c["rar"] == x] for x in "CURM"}
        print("   読む量 " + "  ".join("%s %.2f/%d字" % (x, sum(sc[x]) / len(sc[x]), round(sum(ln[x]) / len(ln[x]))) for x in "CURM" if sc[x]))
        kwc = collections.Counter(k for c in cards for k in c["kw"])
        trg = collections.Counter(re.sub(r"\d", "", k) if k.startswith("busy") else k for c in cards for k in c["fx"] if k != "when")
        print("   言葉 " + " ".join("%s%d" % x for x in kwc.most_common()) + " ｜ " + " ".join("%s%d" % x for x in trg.most_common()))
        if b == "k" and (dict(r) != {"C": 40, "U": 28, "R": 20, "M": 12} or set(toks) != {"nkt1"} or set(c["color"] for c in cards) != {"無"}):
            errs.append("k 配分・徴募兵・無色の決まりが違う")
        if b == "u" and (dict(r) != {"C": 80, "U": 56, "R": 40, "M": 24} or set(toks) != {"nut1", "nut2"} or set(c["color"] for c in cards) != {"無"}):
            errs.append("u 配分・出る駒・無色の決まりが違う")
        if b == "m":
            pairs2 = collections.Counter()
            for c in cards:
                for k in c["fx"]:
                    if k in ("gaze", "each_gaze") or k.startswith("count"):
                        pairs2[(c["color"], c["rar"], "目" if "gaze" in k else k[-1])] += 1
            print("   目配せ・数え " + " ｜ ".join("%s %s" % (col, " ".join("%s:%s%d" % (r_, w_, n_) for (c_, r_, w_), n_ in sorted(pairs2.items(), key=lambda x: ("CURM".index(x[0][1]), x[0][2])) if c_ == col)) for col in "赤青緑紫黄無"))
            curve = {col: collections.Counter(min(c["cost"], 7) for c in cards if c["color"] == col) for col in "赤青緑紫黄無"}
            print("   色ごとのコスト " + " ｜ ".join("%s %s" % (col, " ".join("%d:%d" % (k, curve[col][k]) for k in sorted(curve[col]))) for col in "赤青緑紫黄無"))
        if len(kwc) > 6:
            errs.append("%s キーワードが %d 種（上限6）" % (b, len(kwc)))
    for w in warns:
        print("・" + w)
    for e in errs:
        print("× " + e)
    print("SETS ok=%s errors=%d warnings=%d" % (not errs, len(errs), len(warns)))
    if mode == "build":
        out = os.path.join(SRC, "build")
        os.makedirs(out, exist_ok=True)
        for b, (head, toks, cards) in boxes.items():
            json.dump({"head": head, "tokens": list(toks.values()), "cards": cards}, open(os.path.join(out, b + ".json"), "w"), ensure_ascii=False, indent=0)
            if not errs:
                emit(b, head, toks, cards, pairs[b], decks[b], flavs.get(b))
    return 1 if errs else 0


if __name__ == "__main__":
    sys.exit(main())
