"""study.json（box_study.py）と try.json（box_try.py）から、読む報告 report.md を作る。--before に前の study.json のあるフォルダを渡すと、前後をくらべる。
  python box_report.py --dir=out/box_night_k [--before=out/box_night_k_0] [--with=out/box_v040,out/box_hue]（ほかの箱と並べる）"""
import argparse, json, os

A = argparse.ArgumentParser(); A.add_argument("--dir", default="out/box"); A.add_argument("--before", default=""); A.add_argument("--with", dest="others", default=""); A.add_argument("--line", type=float, default=8.0); o = A.parse_args()
read = lambda d, f="study.json": json.load(open(os.path.join(d, f), encoding="utf8")) if os.path.exists(os.path.join(d, f)) else None
R, B, T = read(o.dir), read(o.before) if o.before else None, read(o.dir, "try.json"); L = []; w = L.append; RN = dict(C="コモン", U="アンコモン", R="レア", M="神話")
sg = lambda x, n=1: f"{x:+.{n}f}"; F, D, card = R["fun"], R["build"], R["card"]; was = {c["id"]: c for c in B["card"]} if B else {}
rule = lambda r: "・".join({"coins": f"コイン{v}枚", "hand_second": f"後攻の手札{v}枚", "hand_first": f"先攻の手札{v}枚", "life": f"ライフ{v}"}.get(k, f"{k}={v}") for k, v in r.items()) or "いまの決まり"
w(f"# {R['name']} の測定（{R['date']}）\n"); w(f"札 {R['cards']}枚・目 `{R['eye']}`" + (f"・変更 `{R['patch']}`" if R["patch"] else "") + "。強いボット（早指し）どうしの大量対戦から。\n")

# 先後
w("## 1. 先攻と後攻\n"); now = {x["build"]: x for x in R["first"] if not x["rules"] and x["by"] == "早指し"}; NM = dict(preset="用意された山", swap="二番勝負")
for b, x in now.items(): w(f"- {NM.get(b, b)}：先攻の勝率 **{x['first']}%**（ねらい 45〜55%）{'' if 45 <= x['first'] <= 55 else ' ← 外れ'}・平均 {x['turns']} 手番")
w("\n| 決まり | " + " | ".join(NM.get(b, b) for b in now) + " |\n|---|" + "---|" * len(now)); keys = []
for x in R["first"]:
    if x["by"] == "早指し" and x["rules"] not in keys: keys.append(x["rules"])
for k in keys: w(f"| {rule(k)} | " + " | ".join(next((f"{x['first']}%" for x in R["first"] if x["build"] == b and x["rules"] == k and x["by"] == "早指し"), "") for b in now) + " |")

# 札
w(f"\n## 2. 札の強さ（同じ希少度の中で）\n\n数は「その札を引いた試合で、勝率が何点上がるか」。同じ希少度の平均が 0。±{196 * R['card_se'] / 100 / R['pi'] :.1f} 点ほどのぶれ。強弱はあってよく、**{sg(o.line, 0)} 点を超えた札だけを「壊れている」**とみなす。\n"); bad = [c for c in card if c["drawn"] >= o.line]; row = lambda c: f"| {c['name']} | {RN.get(c['rarity'], c['rarity'])} | {c['cost']} | {sg(c['drawn'])}" + (f"（前 {sg(was[c['id']]['drawn'])}）" if c["id"] in was else "") + f" | {round(100 * c.get('in', 0))}% | {c['text'][:46]} |"
head = "| 札 | 希少度 | コスト | 強さ | 配られたら山に入る | 文 |\n|---|---|---|---|---|---|"
w(f"**壊れている札：{len(bad)}枚**\n"); [w(x) for x in ([head] + [row(c) for c in bad] if bad else ["なし。"])]
strong = [c for c in card if 5 <= c["drawn"] < o.line][:10]; weak = [c for c in reversed(card) if c["drawn"] <= -5][:10]
w("\n強めだが許す札：" + ("、".join(f"{c['name']} {sg(c['drawn'])}" for c in strong) or "なし")); w("\n弱い札（入れなければ済むので急がない）：" + ("、".join(f"{c['name']} {sg(c['drawn'])}" for c in weak) or "なし")); w("\n希少度ごとの平均（全部の札の平均が 0。引いた試合の点）：" + "、".join(f"{RN.get(k, k)} {sg(v / R['pi'])}" for k, v in R["rarity"].items()))

# 構築
w("\n## 3. デッキ構築の面白さ\n"); W = D["win"]; pct = lambda x: f"{x[0]:+.1f}±{x[1]:.1f}点"
w("1人だけ組み方を替えて、同じ相手・同じ配られ方で打ったときの勝率：\n\n| 組み方 | 勝率 | いちばん良い組み方とちがう札 |\n|---|---|---|"); EX = {"くじ": "でたらめに20枚", "強い順": "札の強さの順に上から20枚", "強い順＋形": "強さの順＋コストの形をそろえる", "いまのボット": "本編のボットの組み方", "見積もり": "いちばん良い組み方（相性・コストの形も見る）"}
for n in ("くじ", "いまのボット", "強い順", "強い順＋形", "見積もり"): w(f"| {EX[n]} | {W[n]:.1f}% | {'' if n == '見積もり' else str(D['differ'][n]) + '枚'} |")
alt = [x for x in D["other"] if x[1] <= 1.5]; w(f"\n- **組み方で差が出るか**：でたらめより {pct(D['effect'])}"); w(f"- **自明でないか**：強い順に入れるだけの組み方より {pct(D['hidden'])}（大きいほど、強さ以外の見きわめが要る）")
w(f"- **使う札が毎回変わるか**：配られた札のうち、いつも入る {100 * D['always']:.0f}%・いつも外れる {100 * D['never']:.0f}%・**ほかの札しだい {100 * D['depends']:.0f}%**（とくに迷う札 {100 * D['core']:.0f}%）"); w(f"- **別の組み方がどれだけ通るか**：いちばん良い山から {max((a for a, b in alt), default=0):.1f} 枚替えても、勝率の損は 1.5 点以内")
for key, t in (("pair", "同じ山に入れると良い組"), ("mate", "相方と持ち合うと良い組")):
    q = R[key]; w(f"- {t}：" + ("、".join(f"{x['a']}＋{x['b']} {sg(x['v'])}" for x in q["good"][:6]) or "はっきりした物なし") + (f"　／　悪い組：" + "、".join(f"{x['a']}＋{x['b']} {sg(x['v'])}" for x in q["bad"][:4]) if q["bad"] else "") + f"（組の効きの大きさ ±{q['sd']}点）")

# 面白さ
w("\n## 4. 試合の面白さの目安\n\n目安であって、最後は人の感想と突き合わせる。\n"); FN = [("comeback", "勝ったほうが一度は勝率2割以下まで追いこまれた試合", "%"), ("close_call", "最後の2割まで勝負が分からなかった試合", "%"), ("early", "半分より前に勝負が決まった試合", "%"), ("open", "どちらが勝つか分からない手番の割合", "p"), ("leads", "優勢が入れかわった回数", ""), ("big", "1手番で勝率が4割以上動いた試合", "%"), ("decide", "本当に迷う手があった手番", "p"), ("plain", "どう打っても同じだった手番", "p"), ("weave", "二人の手を交互に組み合わせた手番", "p"), ("turns", "試合の長さ（手番）", ""), ("fatigue", "山が切れた試合", "p")]
OT = [x for x in (read(d) for d in o.others.split(",") if d) if x]; show = lambda f, k, u: f"{100 * f[k]:.0f}%" if u == "p" else f"{f[k]:.0f}%" if u == "%" else f"{f[k]:.1f}"
w("| 見る所 | この箱 |" + ("前 |" if B else "") + "".join(f" {x['name']} |" for x in OT) + "\n|---|---|" + ("---|" if B else "") + "---|" * len(OT)); [w(f"| {n} | {show(F, k, u)} |" + (f" {show(B['fun'], k, u)} |" if B else "") + "".join(f" {show(x['fun'], k, u)} |" for x in OT)) for k, n, u in FN]
if OT:
    w("\n構築をほかの箱とくらべる：\n\n| 見る所 | この箱 |" + "".join(f" {x['name']} |" for x in OT) + "\n|---|---|" + "---|" * len(OT)); g = [("組み方で出る差", lambda x: f"{x['build']['effect'][0]:.1f}点"), ("強さの順より上の伸びしろ", lambda x: f"{x['build']['hidden'][0]:+.1f}点"), ("ほかの札しだいの札", lambda x: f"{100 * x['build']['depends']:.0f}%"), ("組の効きの大きさ", lambda x: f"±{x['pair']['sd']}点"), ("壊れている札", lambda x: f"{sum(c['drawn'] >= o.line for c in x['card'])}枚")]
    [w(f"| {n} | {f(R)} |" + "".join(f" {f(x)} |" for x in OT)) for n, f in g]

# 直す案
if T:
    w(f"\n## 5. 直す案（同じ山・同じ種で、札の数字だけ替えて打ち直した）\n\nねらいは「強めだが壊れてはいない」{sg(T['goal'], 0)} 点。★がおすすめ。\n")
    for c in T["cards"]: w(f"- **{c['name']}**（{RN.get(c['rarity'], c['rarity'])}）いま {sg(c['now']['v'])}：" + "、".join(("**★" if r["patch"] == c["best"] else "") + f"{r['label']} → {sg(r['v'])}" + ("**" if r["patch"] == c["best"] else "") for r in c["tries"]))
    w(f"\nまとめて当てる書き方：`{T['patch']}`")
open(os.path.join(o.dir, "report.md"), "w", encoding="utf8").write("\n".join(L) + "\n"); print(os.path.join(o.dir, "report.md"))
