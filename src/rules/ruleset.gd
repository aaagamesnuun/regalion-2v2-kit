extends RefCounted
## ルールの台帳。設定（画面の cfg／オンラインで共有する cfg）から、エンジン・ボット・ドラフトを作り分ける所はここだけ。
## ひとり用（app.gd）もオンライン（online/session.gd）もここを通るので、同じ設定なら必ず同じ決まりの卓になる。
##
##   rule：a＝威光の卓／b＝レガリアの卓／c＝黄金の卓／d＝タップの卓（黄金の卓のエンジンのまま、コンバットだけ違う）
##   プールの台帳は cards.gd（POOL_MODS・POOL_NAME・FLAT_POOLS・TIRED_POOLS）。
##
## 新しい決まりの切り替え（lab の項目など）を足すときは、engine_cfg に1行足す。app.gd と session.gd には書かない。

const Cards = preload("cards.gd")
const Rng = preload("rng.gd")
const GameA = preload("game.gd")
const GameB = preload("game_b.gd")
const GameC = preload("game_c.gd")
const BotA = preload("bot.gd")
const BotB = preload("bot_b.gd")
const BotC = preload("bot_c.gd")
const MatchA = preload("match.gd")
const MatchB = preload("match_b.gd")
const MatchC = preload("match_c.gd")
const DraftBotA = preload("draft_bot.gd")
const DraftBotB = preload("draft_bot_b.gd")
const DraftBotC = preload("draft_bot_c.gd")

const RULES := ["a", "b", "c", "d"]
const RULE_NAME := {"a": "威光の卓", "b": "レガリアの卓", "c": "黄金の卓", "d": "タップの卓"}


## エンジンの種類（a＝game.gd／b＝game_b.gd／c＝game_c.gd）。タップの卓は c。
static func kind(rule: String) -> String:
	return "c" if rule in ["c", "d"] else ("b" if rule == "b" else "a")


## その設定で使うプールの鍵。タップの卓だけ選べる（知らない鍵は既定のプール）。
static func pool(cfg: Dictionary) -> String:
	var rule := String(cfg.get("rule", "a"))
	if rule == "d":
		var p := String(cfg.get("d_pool", ""))
		return p if p in Cards.TIRED_POOLS else String(Cards.TIRED_POOLS[0])
	return kind(rule)


## 画面に出すルールの名前（タップの卓はプールの名前つき）。
static func label(cfg: Dictionary) -> String:
	var rule := String(cfg.get("rule", "a"))
	if rule == "d":
		return "タップの卓・" + String(Cards.POOL_NAME[pool(cfg)])
	return String(RULE_NAME.get(rule, RULE_NAME["a"]))


## 設定をエンジンの鍵に直す（lab の数字・変種の切り替え）。
static func engine_cfg(cfg: Dictionary) -> Dictionary:
	var rule := String(cfg.get("rule", "a"))
	var d := {"hp": int(cfg.get("x_hp", "25")), "start_hand": int(cfg.get("x_hand", "4"))}
	d["board_limit"] = clampi(int(cfg.get("x_board_limit", "7" if rule == "a" else "4")), 3, 7)
	d["hand_limit"] = clampi(int(cfg.get("x_hand_limit", "10" if rule == "a" else "9")), 5, 10)
	match kind(rule):
		"c":
			var tired := rule == "d"
			# とどめ（cd_finish）：2＝手番の始めの持ち主が勝つ／0＝その時の持ち主／1＝一周守った人だけ／3＝持って迎えた自分の手番だけ（条件外は脱落）
			var fin := String(cfg.get("cd_finish", "2"))
			d["crowned_finish"] = fin == "1"
			d["finish_start"] = fin == "2"
			d["finish_own_turn"] = fin == "3"
			# 勝利条件（cd_win）：crown＝レガリア（既定）／last＝最後の1人
			d["fatigue_damage"] = String(cfg.get("cd_fatigue", "0")) == "1"
			d["last_standing"] = String(cfg.get("cd_win", "crown")) == "last"
			d["last_seat_regalia"] = String(cfg.get("c_last", "1")) == "1"
			d["fatigue"] = String(cfg.get("c_tired", "0")) == "1" and not tired
			d["tired_combat"] = tired
			d["block_tire"] = tired and String(cfg.get("d_block_tire", "1")) == "1"
			# 2026-11-17 作者：自分のタップしたユニットが狙われたら、ほかのアンタップのユニットでかばえる
			d["tired_guard"] = tired and String(cfg.get("d_tired_guard", "1")) == "1"
			# 2026-11-15 作者：レガリアは奪ったときに1枚（x_steal_draw）、持って迎えた手番の追加ドローは既定で無し（x_crown_draw 0）
			d["crown_draw"] = int(cfg.get("x_crown_draw", "0"))
			d["crown_gold"] = int(cfg.get("x_crown_gold", "1"))
			d["steal_draw"] = int(cfg.get("x_steal_draw", "1"))
			d["r1_no_gold"] = String(cfg.get("r1_gold", "1")) == "0"
			# 2026-
			d["gold_bank"] = String(cfg.get("x_gold_bank", "0")) == "1"
			# 2026-（タップの卓だけ。黄金の卓は引かない）
			d["first_skip_draw"] = not tired
		"b":
			d["crowned_finish"] = String(cfg.get("finish", "0")) == "1"
	return d


## その設定の卓のエンジンを作る（setup はまだ）。
static func new_game(cfg: Dictionary) -> RefCounted:
	var rules := engine_cfg(cfg)
	match kind(String(cfg.get("rule", "a"))):
		"c":
			return GameC.new(rules)
		"b":
			return GameB.new(rules)
	return GameA.new(rules)


## そのルールのボットのスクリプト（STYLE_IDS と new(席, 性格, 種) を持つ）。
static func bot_script(rule: String) -> GDScript:
	match kind(rule):
		"c":
			return BotC
		"b":
			return BotB
	return BotA


## ボットだけでドラフトして、席ごとのデッキを作る（ドラフトなし・撮影・試験用）。
static func bot_decks(cfg: Dictionary, seats: int, rng: Rng) -> Array:
	match kind(String(cfg.get("rule", "a"))):
		"c":
			return MatchC.draft_decks(seats, rng, pool(cfg), draft_mode(cfg))
		"b":
			return MatchB.draft_decks(seats, rng)
	return MatchA.draft_decks(seats, String(cfg.get("deck", "d20")), rng)


## ドラフトの形の名前（draft.gd の MODES の鍵）。威光の卓だけ lab の「デッキ」で変わる。
static func draft_mode(cfg: Dictionary) -> String:
	match kind(String(cfg.get("rule", "a"))):
		"c":
			# 2026-（lab で 20 枚に戻せる）
			return "c20" if String(cfg.get("x_deck", "30")) == "20" else "c30"
		"b":
			return "d20"
	return String(cfg.get("deck", "d20"))


## そのプールのドラフトのボット（pick・cut を持つ）。
static func draft_bot(pool_key: String) -> GDScript:
	if pool_key in Cards.FLAT_POOLS:
		return DraftBotC
	return DraftBotB if pool_key == "b" else DraftBotA
