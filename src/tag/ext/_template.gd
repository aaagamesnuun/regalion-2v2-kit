extends RefCounted
## 拡張モジュールのひな形（一覧には入れない）。写して src/tag/ext/<名前>.gd にし、ext_list.gd に1行足す。
## 口は全部任意。使う口だけ書く（書かない口は呼ばれない）。モジュールは状態を持たない：状態は g.s に置く。
##   駒 u：{uid, cid, owner（席）, atk, hp, max_hp, kw:[…], sick, attacks, extra, tough, sleep, flags:{}}
##     u.flags はモジュールが自由に使う（中身は数・文字・真偽だけ。複製と同期のため）。
##   手番の中の覚え：g.team_turn(t)（played＝この手番にチームが出した札の数）・g.seat_turn(i)（played）。手番の頭で消える。
##     書くときは必ず team_turn/seat_turn で取る（無ければ作る）。読むだけなら g.s.teams[t].get("turn", {})。
##   マナ：g.mana()＝共有、g.mana_for(seat)＝その席が払える合計。s.seats[i] の pmana・gift は無いこともある（.get(キー, 0)）。
##   席→チーム：0・1 がチーム0、2・3 がチーム1（int(seat) / 2）。相方は seat ^ 1。
##   決定的に：乱数は g._rand(n)、並びは uid 順。時計や画面をルールに使わない。
##   画面への知らせ：g._ev({"t": "kwfx", "uid": 駒, "kw": "pierce", "text": "貫通 2"})（駒が無ければ "seat": 席）。
##   g の便利な関数：find_unit(uid)・unit_team(uid)・board(team)・_hit_unit(u, n, src, kill)・_hit_king(team, n, why, src)・_run(ops, seat, self_uid, picked)・mana_for(seat)


## {"pierce": {"name": "貫通", "desc": "1文の説明。", "mark": "貫", "value": 1.2}}（value＝ボットとドラフトの目安に足す値）
##   値打ちを攻撃力・体力で変えたいときは value の代わりに "unit": [定数, 攻撃力あたり, 体力あたり]（盤の駒）・"rate": [同じ]（札）。
##   よくある形は口を書かずに印だけで済む（速い）："attacks": 1（攻撃の回数+1）・"no_counter": true（反撃を受けない）・
##   "taunt": true（先にこれを攻撃させる）・"deadly": true（ダメージを与えた駒は倒れる）
#func kw_defs() -> Dictionary:
#	return {}

## {"opener": {"name": "先陣", "desc": "…"}}（札の fx のキーになる。passive が真なら説明に出し、札を出すときの条件にはしない）
#func trig_defs() -> Dictionary:
#	return {}
## 指定した言葉を使う箱だけに実行時の口を登録する。箱を替えるとき、Cards が set_pool_hooks で切り替える。
#func pool_word() -> String: return ""

## 条件：-1＝自分の言葉ではない／0／1。ctx＝{mana_after, first, linked}
#func cond(g, name: String, seat: int, c: Dictionary, ctx: Dictionary) -> int:
#	return -1

#func summoned(g, u: Dictionary, c: Dictionary) -> void: pass
#func can_attack(g, u: Dictionary) -> bool: return true
#func max_attacks(g, u: Dictionary, n: int) -> int: return n
## 攻撃できる相手（uid、王は -1・-2）の絞りこみ
#func attack_targets(g, u: Dictionary, list: Array) -> Array: return list
## 効果で選べるか（by_seat＝選ぶ人）
#func targetable(g, u: Dictionary, by_seat: int) -> bool: return true
#func before_attack(g, u: Dictionary, target: int) -> void: pass
## false＝攻撃した側は反撃を受けない
#func counter(g, u: Dictionary, d: Dictionary) -> bool: return true
## 駒が受ける量を変える（src＝与えた駒、効果なら {}）
#func damage(g, src: Dictionary, u: Dictionary, n: int) -> int: return n
#func damaged(g, src: Dictionary, u: Dictionary, n: int) -> void: pass
## 王が受ける量を変える（0 で「受けない」。王冠なども動かない）
#func face_damage(g, src: Dictionary, team: int, n: int) -> int: return n
#func face_damaged(g, src: Dictionary, team: int, n: int) -> void: pass
## 王の体力が 0 以下になった（勝敗を決める直前）。体力を戻せば続く
#func king_down(g, team: int) -> void: pass
## 罠が開いて効果が終わった直後（seat＝伏せた人）
#func sprung(g, seat: int, cid: String) -> void: pass
## 騎乗（kw_defs の "ride": true を持つ札）を味方の駒 uid に乗せる。戻り値は合体した駒の uid
#func ride(g, seat: int, c: Dictionary, uid: int) -> int: return 0
## true＝倒れるのを1回防いだ（u.hp を 1 以上にしてから true）
#func lethal(g, u: Dictionary) -> bool: return false
## 効果でキーワード k を得たとき。true＝もう持っていても掛け直した
#func gain(g, u: Dictionary, k: String) -> bool: return false
## excess＝倒した余りのダメージ
#func after_attack(g, u: Dictionary, target: int, killed: bool, excess: int) -> void: pass
## killer＝最後にダメージを与えた駒の uid（効果なら 0）
#func died(g, u: Dictionary, killer: int) -> void: pass
#func turn_start(g, team: int) -> void: pass
#func turn_end(g, team: int) -> void: pass
## ドローと turn_start のあと、場の「手番の始め」を解決する。箱でこの口を1つだけ登録すると既存の解決の代わりになる。
#func start_board(g, team: int) -> void: pass
## 終了時の効果をすべて解決したあと、次に動くチームを返す。next は通常の交代先。
#func next_team(g, team: int, next: int) -> int: return next
## 駒を出した処理が終わった所で、場の状態を確定してから追加の効果を行う。
#func settle_entries(g) -> void: pass
## 既存の奪取・変身処理が駒を更新したあと。change＝"take"／"morph"。
#func unit_changed(g, u: Dictionary, change: String) -> void: pass
#func played(g, seat: int, c: Dictionary, uid: int) -> void: pass
## 手札から出した札の、条件つきの効果ごとに解決直後（途中の条件は play_op 側からも呼べる）。
#func triggered(g, name: String, seat: int, uid: int) -> void: pass
## 札自身の効果だけに渡す文脈 {cid, checks}。after_play は倒れた駒の連鎖のあと。
#func play_op(g, o: Array, seat: int, self_uid: int, picked: int, play_fx: Dictionary) -> bool: return false
#func after_play(g, seat: int, play_fx: Dictionary) -> void: pass
## 自分の効果 op（o＝["op名", 対象, 数…]）なら行って true
#func op(g, o: Array, seat: int, self_uid: int, picked: int) -> bool: return false
## 自分の対象の言葉なら Array、違えば null
#func targets(g, who: String, seat: int, self_uid: int, picked: int): return null
## 自分の選ぶ対象（pick_…）なら選べる対象の Array、違えば null
#func pick_list(g, pick: String, seat: int): return null
#func unit_value(g, u: Dictionary) -> float: return 0.0
#func card_rate(c: Dictionary) -> float: return 0.0
## 自分の効果 op 1つの値打ち（ドラフトの目安。駒の攻撃力・体力1点ぶんを 1 と数える。自分の op でなければ 0）
#func op_value(op: Array) -> float: return 0.0
## 攻撃先のそばの一言（表示だけ）{text, style}。style は "good"（得）か "warn"（注意：こちらも倒れる・狙えない理由）。関係なければ {}
#func attack_note(g, u: Dictionary, target: int, legal: bool) -> Dictionary: return {}
## 味方の手番の頭に、ボットの席 seat が人に言う一言（表示だけ。札の名前は言わない）。next＝卓が読んだボットの次の手（Bot.best の形。無ければ {}）。
## 次の手の約束（「先に出す」など）は next に合わせる。使わない箱は引数を _next にする
#func mate_say(g, seat: int, next: Dictionary) -> String: return ""
#func team_value(g, team: int) -> float: return 0.0   # 駒に乗らないチームの値打ち（前借り・差し入れなど）。ボットが味方ぶん－敵ぶん×1.05
## 札の検査（tests/test_pools.gd）に、自分が足した効果 op と対象の言葉を名乗る
#func words() -> Dictionary: return {"ops": ["pierce_dmg"], "targets": ["pick_enemy_flying"]}
#   札の独自の効果欄を使うなら "fx": ["dawn"]（検査・「場は7体まで」・札の目安が読む）。目安を card_rate で自分で付けるなら "fx_rate": 0.0
