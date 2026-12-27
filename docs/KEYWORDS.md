# 新しいキーワード・新しい効果を足す（コードを書く人向け）

[WORDS.md](WORDS.md) の言い回しだけで足りるなら、ここは要りません。新しい言葉はゲームのコード（GDScript）を書きます。
足したあと、札の文から使えるようにするには `tools/sets_build.py` の `KW`・`HEAD`・`sentence()` にも言い回しを1つ足します。

## キーワード（や条件・効果）を1つ足す
1. `src/tag/ext/_template.gd` を写して `src/tag/ext/<名前>.gd`。使う口だけ残す（全部の口と引数はひな形に書いてある）。
   見本は `ext/order.gd`（先陣・締め・挟撃）と `ext/core.gd`（芯の6つと連携）。
2. `kw_defs()` に `{"pierce": {"name": "貫通", "desc": "1文。", "mark": "貫", "value": 1.2}}`。
   - よくある形は口を書かずに印で：`"attacks": 1`・`"no_counter": true`・`"taunt": true`・`"deadly": true`。
   - ほかは口で：例 貫通なら `after_attack(g, u, target, killed, excess)` で `g._hit_king(敵, excess, "effect", u)`。
   - 条件つきの効果は `trig_defs()` に名前と説明、`cond(g, name, seat, c, ctx)` で 1/0（自分の言葉でなければ -1）。
   - 新しい op・対象は `op()`・`targets()`・`pick_list()`（選ぶ対象は `pick_` で始める）と `words()` で名乗る。札の独自の効果欄（例 `c.dawn`）は `words()` の `"fx": ["dawn"]` で名乗る（検査・「場は7体まで」・札の目安が読む。目安を `card_rate` で自分で付けるなら `"fx_rate": 0.0`）。
   - 攻撃先の一言は `attack_note(g, u, target, legal) -> Dictionary`。返すのは `{"text": 文, "style": "good"|"warn"}`、関係なければ `{}`（攻撃する駒をつかんでいる間、相手ごとに画面が呼ぶ）。得は `good`（緑の実線）、こちらも倒れる・狙えない理由は `warn`（琥珀の点線）。画面は字で分けないので、どちらかを必ず入れる。表示だけで状態を変えない。
   - 相方のひとことは `mate_say(g, seat, next) -> String`（味方の手番の頭に、ボットの席が人に言う一言。札の名前は言わない）。`next` は卓がその手番の頭に一度だけ読んだボットの次の手（`Bot.best` の形 `{k, seat, hi, cid, target, [down]}`、打つ手が無ければ `{}`）。「先に出す」「最初の1枚は任せて」のような次の手の約束は、`next` と合うときだけ言う（順番の箱の先陣が見本）。使わない箱は引数を `_next` にする。表示だけで状態を変えない。
   - 駒に乗らないチームの値打ち（前借り・差し入れ・持ち越し）は `team_value(g, team) -> float`。ボットが味方ぶんを足し、敵ぶん×1.05 を引く。
3. `src/tag/ext_list.gd` の LIST に1行：`	preload("ext/<名前>.gd"),`
4. 守ること：
   - モジュールは状態を持たない。駒の覚えは `u.flags`、手番の中は `g.team_turn(t)`・`g.seat_turn(i)`（数・文字・真偽だけ）。
   - 決定的に：乱数は `g._rand(n)`、並びは uid 順。時計・画面をルールに使わない（オンラインがずれる）。
   - 画面へは `g._ev({"t": "kwfx", "uid": 駒, "kw": "pierce", "text": "貫通 2"})`（駒が無ければ `"seat"`）。
   - 1文で単独に読めること（ほかのキーワードを参照しない）。「数字が増えるだけ」の条件は避ける。
   - 口は毎回呼ばれる。重い処理（盤を何度も回す・find_unit の繰り返し）を置かない。
5. 確かめる：`bash tools/check.sh src/tag/ext/<名前>.gd` → 手で盤を組んだテストを `tests/test_ext.gd` の形で数件
   （`godot --headless --path . --script res://tests/test_ext.gd`）→ その言葉を使う箱で test_pools と sim。
   
