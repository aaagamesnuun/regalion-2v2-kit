extends Node2D
## 2vs2 の卓（配置・操作・出来事の再生・相方と敵のボットの進行）。描くのは look2.gd。
## 見た目の土台（duo.gd・card_actor.gd）が「battle」として読む入口（sz・me・hover・inspect・sel・pool・art_set・fx…）をここが持つ。
##
## 引数：--deck=a|b（デッキ選びを飛ばす） --seed=N --bot（自分の席もボット） --auto（画面の待ちなしで1試合して終わる）
##       --ff=N（N 手番ぶん早送りしてから見せる） --speed=1.5 --mute --shared（相方の駒も動かせる）

const Game = preload("game.gd")
const Bot = preload("bot.gd")
const Yomi = preload("bot_yomi.gd")
const Weights = preload("bot_weights.gd")
const Cards = preload("cards.gd")
const Look2 = preload("look2.gd")
const Feel = preload("res://src/tag/feel.gd")
const Gate = preload("res://src/tag/gate.gd")
const CardActor = preload("res://src/battle/card_actor.gd")
const Fx = preload("res://src/battle/fx.gd")
const Sfx = preload("res://src/battle/sfx.gd")
const Version = preload("res://version.gd")
const Patterns = preload("patterns.gd")
const InkSheets = preload("res://src/battle/ink_sheets.gd")
const Lab = preload("lab.gd")
const Tone = preload("tone.gd")
const U = preload("res://src/battle/util.gd")
const MenuView = preload("menu_view.gd")
const LabView = preload("lab_view.gd")
const Net = preload("net.gd")
const Build = preload("build.gd")
const BuildView = preload("build_view.gd")
const Stills = preload("stills.gd")
const Holder = preload("holder.gd")
const ArtPacks = preload("art_packs.gd")
const ReactView = preload("react_view.gd")      # UI-E：割りこみの板（横取り・罠）と内緒の言葉の見せ方

const ENEMY_W := 132.0
const MY_W := 150.0
const SHOW_W := 280.0
const REVEAL_W := 280.0            # 開いた札の形で描ける幅（枠の約束は frames/base.gd）
const SEAT_NAME := ["あなた", "相方", "敵A", "敵B"]

# ---- 見た目の土台が読むもの
var look
var sz := Vector2(1920, 1080)
var me := 0
var hover = null
var inspect
var holder = null
var sel: Dictionary = {}
var pool := "tag"
var art_set := "ink"
var v_turn := -1
var v_round := 1
var instant := false
var speed := 1.0
var units: Dictionary = {}       # uid → 札
var hand: Array = []             # 自分の手札の札（エンジンの手札と同じ順）
var hand_flights: Array = []     # 手札を交換する間だけ、席へ飛んでいる札
var gloss: Array = []
var guide: Dictionary = {}
var fx
var fx_low
var fx_top
var lay_bg: Control
var lay_post: Control
var lay_table = null
var w_guide = null

# ---- 卓
var g
var v: Dictionary = {}           # 画面に出している数字（出来事の再生に合わせて進む）
var seed_v := 0
var my_deck := ""
var phase := "title":            # title｜code｜lobby｜tut｜build｜play｜over
	set(v):
		var was := phase
		phase = v
		if gate != null and was != v:
			gate.moved(was, v)
var busy := false
var ev_i := 0
var pending = null               # 出している途中の札（駒なら、このあと場へ）
var done := [false, false, false, false]   # 席ごと：この手番はもう動かない
var hold := [false, false]                  # チームごと：ボットの相方に「待って」
var budget := [0, 0]                        # チームごと：ボットの相方が、人が動いている間に使ってよいマナ
var spent := [0, 0]
var human := [true, false, false, false]    # 席ごと：人が動かす（false はボット）
var away_at := {}                           # つながりが切れた人の印 → 切れた時刻（ミリ秒）。戻るのを待つ間は、親のボットがその席を動かさない
const AWAY_BUILD_MS := 90000                # 山づくりの間に待つ長さ（開き直しに 10〜60 秒、スマホで落ちた人は約1分40秒かかった。12-26 の試遊）
const AWAY_PLAY_MS := 25000                 # 試合の間に待つ長さ（手番の時計は進むので、短め）
var act_n := 0                              # 通った行動の数（オンラインで、同じ行動の二重送りを落とす）
var me_done: bool:
	get:
		return done[0]
	set(x):
		done[0] = x
var mate_hold: bool:
	get:
		return hold[0]
	set(x):
		hold[0] = x
var think := 0.0
var brain_arg := ""                         # 起動引数 --brain=top|max|fast|both|foe|now（撮影・試験用。LAB の値は変えない）
var yomi := {}                              # 手番まるごと読むボット（チームごと。LAB「ボットの読み」）
var yomi_hint := false                      # 相方のひとことのために読んでいる途中
var yomi_at := {}                           # 読み始めたときの盤の印。途中で人が動いたら読み直す
var yomi_t0 := {}                           # 読み始めた時刻（ミリ秒）
var react_t := 0.0       # 割りこみの保留が開いてからの秒数（人の席は react_secs で見送りを流す）
var auto_me := false
var auto_run := false
var ff := 0
var muted := false
var shared := false
var version_line := ""
var hold_btn := {"rect": Rect2(), "show": false, "on": false, "hover": false, "label": "待って"}
var btn := {"rect": Rect2(), "state": "wait", "label": "", "sub": "", "hover": false, "down": false}
var toast := ""
var toast_t := 0.0
var say_t := 0.0
var arrow: Dictionary = {}
var _mouse := Vector2.ZERO
var press: Dictionary = {}       # つかんでいる札（傾けて眺めている。大きく動かすと引っぱりになる）
var _gen := 0
var art_live := false            # LAB：札の絵を動かす

# ---- オンライン（部屋の中継に、行動を順番つきで流す。全員が同じ種・同じ順で同じ試合を進める）
## どの画面でも自分が席0・相方が席1・敵が席2と3。中継に流すときだけ「共通の席」（0・1＝チーム1、2・3＝チーム2）に直す。
const DEFAULT_RELAY := "ws://127.0.0.1:8787"
var relay := DEFAULT_RELAY
var net = null
var online := false
var spectator := false
var room := ""
var room_typed := ""
var room_prefix := "T" + Version.ROOM.replace(".", "")
const PAGE_SIZE := 5
var rooms: Array = []
var rooms_note := ""
var rooms_page := 0
var rooms_timer := 0.0
var rooms_request: HTTPRequest
var list_new_room := false
var cid := ""
var my_name := ""
var lob := {"seats": ["", "", "", ""], "names": {}, "on": {}, "started": false}
var lswap = preload("lobby_swap.gd").new()     # 待ち合わせ：席の入れ替えの頼み・くじ（画面ごとの時計と板）
var bclock = preload("build_clock.gd").new()   # デッキ作りの残り時間（部屋のつまみ build_min）
var build_min_arg := -1.0                      # 引数 --buildmin=分（確かめる用。部屋のつまみより先）
var c_me := 0                    # 自分の共通の席
var net_wait := false            # 自分の行動が中継から戻るのを待っている
var net_status := "off"
var net_seat := -1               # 引数 --seat：入ったら座る（試験用）
var net_autostart := false
var sent_n := -1
var sent_at := 0
var net_need := 4
var seat_names: Array = SEAT_NAME.duplicate()
var lobby_btns: Array = []
var lobby_start := {"rect": Rect2(), "hover": false}
## 押せるボタン（キーと同じ働き）。2026-→ キーだけの操作をなくす。
var ui_btns: Array = []          # {rect, label, key, kind, hover, call}
var _ui_key := ""
var tut_i := 0
## 2026-
var bgm_on := true
const LIMITS := [0, 45, 75, 120]  # 1手番の秒数（0＝なし）。75 がハースストーンと同じ
const ROPE_SEC := 20.0            # 残りがこれを切ると、導火線に火がつく
var turn_limit := 75              # ひとり用の設定（user://settings.cfg に残す）
var game_limit := 75              # いまの試合の値（オンラインは部屋で決めた値）
var turn_left := 0.0
var rope_on := false
const EMOTES := ["よろしく", "ナイス！", "ありがとう", "ごめん", "やばい", "先に出して", "ゴールド残して", "任せた"]
var emo_open := false
var emos := {}                    # 席 → {"text", "t"}
var emo_cool := 0.0
var tut_arg := false
var limit_arg := -1               # 引数 --limit=秒（確認用）
var notut := false
var tut_tex := {}
## 最初に見せるルール説明（本物の画面の絵に、光を当てる所と一言）。座標は 1920×1080 の絵の上。
## 絵は 12-27（ver0.23.0・血盟 KM0104 の札）に撮り直し：`tools/shot_phone.mjs`（"ua":"pc"・view 1920×1080・dpr 1・--pattern=night_k --deck=a --seed=470 --ff=9 --notut）。board＝8 秒（攻撃の頁も同じ絵）、play＝9.9 秒（do＝"down:1053,960@8.6;move:1010,700,200@8.8;move:970,420,150@9.1;move:960,290,150@9.4"＝敵の駒を選ぶ札を、城へ重ねたところ）。
## 録音の印は、先に "js:document.getElementById('rec').style.display='none'@7" で隠す。札の数字や決まりが変わると同じ種でも別の盤になるので、撮ったら下の四角と合うか見る（敵は守護の駒1体・自分の駒1体・手札4枚の盤を探した）。
const TUT := [
	{"img": "board", "head": "2対2。となりの人が相方", "cap": Rect2(540, 366, 840, 360),
		"body": ["王のライフは、チームで1つ。", "敵チームの王を 0 にしたら勝ち。", "手番はチームごとに交代（時間制限あり）。"],
		"spots": [[Rect2(765, 6, 390, 114), "敵チームの王", "foe"], [Rect2(33, 921, 348, 138), "", "ally"], [Rect2(36, 717, 342, 201), "相方", "ally"]]},
	{"img": "board", "head": "共有のゴールド＋自分の 1", "cap": Rect2(540, 330, 840, 360),
		"body": ["白＝共有。どちらが使うか声で相談。", "青＝自分だけ、赤＝相方だけ。毎手番 1。", "相方の手札は見えない。見せ合えない。"],
		"spots": [[Rect2(1542, 747, 342, 153), "共有のゴールドと、自分のゴールド", "mana"], [Rect2(588, 758, 744, 308), "あなたの手札", "act"], [Rect2(36, 717, 342, 201), "相方の手札（裏だけ見える）", "ally"]]},
	{"img": "play", "head": "札は上へ引っぱって出す", "cap": Rect2(36, 78, 720, 360),
		"body": ["左上の水色＝使うゴールド。", "左下の琥珀＝攻撃力、右下の赤＝体力。", "緑の枠の札が、いま出せる札。"],
		"spots": [[Rect2(560, 670, 772, 396), "手札", "act"], [Rect2(850, 128, 220, 296), "対象を選ぶ札は、相手の上で離す", "atk", "dn"]]},
	{"img": "board", "head": "駒から矢を引いて攻撃", "cap": Rect2(24, 240, 700, 360),
		"body": ["動かせるのは、自分が出した駒。", "出した手番は、まだ攻撃できない。", "大きな盾の敵（守護）がいたら、先に倒す。"],
		"spots": [[Rect2(980, 462, 206, 288), "", "atk"], [Rect2(850, 128, 220, 296), "「守護」＝大きな盾", "atk", "dn"]], "arrow": [Vector2(1083, 600), Vector2(975, 300)]},
	{"img": "board", "head": "連携：相方が先に出すと強い", "cap": Rect2(540, 330, 840, 360),
		"body": ["「連携」の札は、この手番に相方が", "先に札を出していれば、追加の効果。", "二人とも「手番を終える」で敵の番。"],
		"spots": [[Rect2(1563, 906, 318, 120), "二人とも押すと交代", "act"], [Rect2(774, 788, 180, 278), "「連携」と書いてある札", "atk"], [Rect2(36, 717, 342, 201), "相方ボットは「待って」で止まる", "ally"]]},
]
var share_line := ""
var over_hint := "R：もう一戦（同じ山）　／　T：デッキを選び直す"

# ---- パターン・LAB（ver0.6.0）。画面は menu_view.gd・lab_view.gd、配線は「パターン・LAB」の節
var cfg_path := "user://settings.cfg"   # 設定の置き場（引数 --cfg= で差しかえる＝試験が本番の設定に触らない）
var pattern := ""                # ひとり用：題の画面で選んでいるパターン（設定に残す）
var pattern_arg := ""            # 引数 --pattern=<id>
var game_pattern := ""           # いまの試合（とデッキ作り）のパターン。オンラインは部屋で決めた値
var deck_pick := ""              # ひとり用：用意された山で、前に選んだ山（設定に残す）
var react_view = null            # 割りこみの板・罠の場・伏せた駒・覗いた手札（react_view.gd。UI-E）
var menu = null                  # 題のパターン選び・待ち合わせの選び画面・「この箱のことば」（menu_view.gd）
var lab_view = null              # LAB の画面（lab_view.gd）
var new_room := false            # 自分で作ったばかりの部屋（題の画面で選んでいたパターンを、部屋の最初の決まりにする）
var throne_last := false         # 最後に始めたのが玉座戦（そのあと自分で作る部屋は、玉座戦の部屋にする）
var _booting := true             # _ready の最中（引数でじかに始める試合には「この箱のことば」を出さない）

# ---- デッキを作る（ver0.4.0）。ルールは build.gd、画面は build_view.gd。行動は「共通の席」で書く
var throne
var new_throne_room=false
const BUILDS := ["preset", "throne", "sealed", "taba", "draft", "round", "swap"]
const BUILD_NAME := {"throne":"玉座戦", "preset": "用意された山", "sealed": "チームシールド", "taba": "束のシールド", "draft": "2:2 ドラフト", "round": "総当たり3戦", "swap": "二番勝負（交換シールド）"}
const BUILD_NOTE := {
	"throne":["1 vs 1 vs 1 vs 1　全員が同じ30枚。最後まで生き残れば勝ち。","前の席を攻める。中央の玉座だけは、全員が狙える。"],
	"preset": ["牙の組か甲羅の組を選んで、すぐ対戦。", "相方は、もう片方を持つ。敵チームも同じ2つ。"],
	"sealed": ["1人 6 パック（5枚ずつ）を開ける。", "開けた 60 枚を相方と分け合って、20 枚の山を2つ作る。", "余った 20 枚は使わない。"],
	"taba": ["パックの中身が「束」（同じ狙いの5枚）になったシールド。", "「この束は君、この束は私」と、束ごとに分けやすい。", "20 の束から、チームに 12 束。"],
	"draft": ["10 枚のパックを相方と一緒に見て、1枚ずつ取る。", "残りは敵チームへ回す。向こうのパックがこちらへ来る。", "4巡で、1人 20 枚の山ができる。"],
	"round": ["4人がひとりずつドラフト（6枚から1枚取って隣へ回す）で 20 枚の山を作る。", "ペアを替えて3戦。最初の相方は向かいの席、次は敵だった二人と順に組む。", "勝った数で順位。同じ数なら、勝った試合の残りライフの合計が多い方が上。"],
	"swap": ["1人 6 パック（30 枚）をむき、両どなりとだけ札を交換して 20 枚の山を作る。", "左どなりと1戦目、右どなりと2戦目で組む。山は2戦とも同じ。", "1戦目の勝ち組が1位か2位、負け組が3位か4位。2戦目で順位が決まる。"],
}
const BUILD_SOLO := {
	"throne":"ひとり＋ボット3人 ／ 友達と遊ぶときは「みんなで遊ぶ」から部屋を作成",
	"preset": "",
	"sealed": "ひとりで遊ぶとき：相方のボットはパックを開けるだけ。二人の山を分けるのは、あなた。敵チームはボットが組む。",
	"taba": "ひとりで遊ぶとき：相方のボットはパックを開けるだけ。二人の山を分けるのは、あなた。敵チームはボットが組む。",
	"draft": "ひとりで遊ぶとき：相方のボットは、あなたが取ったあとに1枚取る。最後に、二人の山の札を入れ替えられる。",
	"round": "ひとりで遊ぶとき：ほかの3人はボット。3人と順に組む。",
	"swap": "ひとりで遊ぶとき：ほかの3人はボット。ボットの見せ札に「欲しい」を押すと、箱に出してくれる。",
}
var build_mode := "preset"       # ひとり用のデッキの作り方（user://settings.cfg に残す）
var build_arg := ""
var bld = null                   # デッキを作っている最中のルール（build.gd）。試合が始まったら null
var bld_view = null              # その画面（build_view.gd）
var bld_kind := "preset"         # いまの試合の山の作り方
var bld_seed := 0
var last_decks: Array = []       # いまの試合の4人の山（この画面の席の順）。「同じ山でもう一戦」で使う
var _replaying := false
var who := [0, 1, 2, 3]          # この試合の共通の席 → 人（待ち合わせの席の番号。ひとり用は 0＝自分）。総当たりで、試合ごとに組み替わる
var series: Dictionary = {}      # 総当たり3戦：{"i": 何戦目-1, "x": 2戦目に人0と組む人, "pts": 人ごとの勝ち点, "scored", "decks": 人ごとの山}
var _abort_at := -100000
# ---- 二番勝負（交換シールド・12-22）。ルールは swap.gd・series.gd（two）、画面は swap_view.gd、部屋のつまみは room_opts.gd
const RoomOpts = preload("room_opts.gd")
const Charm = preload("charm.gd")                # チャーム（1人2つ・1手番にチームで1回）
const GraveView = preload("grave_view.gd")       # 墓地を見る板
var grave = null
const CharmView = preload("charm_view.gd")       # その見せ方・使い方（2つ持ちの試合）
const MateTable = preload("mate_table.gd")       # 相方チャームの試合の見せ方（1人1つ・ずっと効く）
var charm_view = null
var hands_arg := 0               # 引数 --hands=N（撮影・確認用：最初に配る枚数を、全員 N 枚にする）
var charm_arg := ""              # 引数 --charms=plain+m_small,…（席0〜3の2つずつ。試合をじかに始めて、チャームを確かめる用）
const SwapView = preload("swap_view.gd")
var room_opts: Dictionary = {}   # ひとり用の部屋のつまみ（user://settings.cfg に残す）。オンラインは lob.opt.ro
var series_head: Dictionary = {} # 次に始める試合の頭に入れる g.s.series_game・series_prev（_begin_game が入れて空にする）
var swap_clock := 0.0            # 山づくりの時計の残り（秒。この画面の時計。親が時々 clock の行動で全員に合わせる）
var swap_touch_at := 0          # 最後に箱・見せ札が変わった時刻（ボットが合意するまでの間をおく）
var swap_demo := ""              # 引数 --swap_demo[=mid|final]（撮影用：交換の場面・中間発表・最終順位で止める。pick＝開けた所で止める・show＝見せ札と箱をいっぱいに並べる）

var lay_hud: Node2D
var lay_units: Node2D
var lay_hand: Node2D
var lay_top: Node2D
var lay_pick: Node2D             # 手札の上に出す印（チャームで捨てる札の、ダメージの数）。手札より手前
var lay_over: Node2D
var sfx
var feel = null
var gate = null
var music: AudioStreamPlayer
var _tracks: Array = []
var _track_i := 0

# ---- 対戦の演出（UI-A）。中身は src/battle/stage.gd（出来事の再生）・recent.gd（直前の数手の欄）・tune.gd（LAB の見出し「演出」）
const Tune = preload("res://src/battle/tune.gd")
const Stage = preload("res://src/battle/stage.gd")
const Recent = preload("res://src/battle/recent.gd")
const DuoView = preload("duo_view.gd")
const ROW_TOP := 134.0           # 敵の列の上の限り（敵の席の字の下）
const ROW_GAP := 27.0            # まんなかの線から、駒の列までのすき間
const ROW_SIDE := 392.0          # 列の左右の限り（左の見本札・右の欄にぶつからない）
var stage = null                 # 出来事の再生の演出
var book = null                  # 見届け帳（book_view.gd）
var home = null                  # PC のホーム（home_view.gd）
var shelf = null                 # 題の画面の、箱の顔の札（shelf_view.gd）
var mitori = null                # 看取られた太陽の見せ方（mitori_view.gd）
var blood = null                 # 血盟の見せ方（blood_view.gd）
var star = null                  # 凶星の見せ方（star_view.gd）
var tide = null                  # 満潮の見せ方（tide_view.gd）
var night = null                 # 五夜の箱の見せ方（night_view.gd）
var recent = null                # 直前の数手の欄
var duo = null                   # ひとりで味方の二人分を動かす（duo_view.gd）
const Hints = preload("hints.gd")
const BookView = preload("book_view.gd")          # 見届け帳（札を1枚ずつ眺める）
const HomeView = preload("home_view.gd")
const ShelfView = preload("shelf_view.gd")        # 題の画面の、箱の顔の札
const BloodView = preload("blood_view.gd")        # 血盟の見せ方（血を払う・誓い・滲む血）
const StarView = preload("star_view.gd")          # 凶星の見せ方（めくった札）
const TideView = preload("tide_view.gd")          # 満潮の見せ方（浮上の水・波・引き潮・胃袋）
const MitoriView = preload("mitori_view.gd")      # 看取られた太陽の見せ方（石・白む・目配せ・数え唄の灯）
const NightView = preload("night_view.gd")      # 五夜の箱の見せ方（王冠・騎乗・さいころ…）
const Encore = preload("ext/encore.gd")      # 二戦の箱：いまの試合で働く行（line_now）
const Phone = preload("phone.gd")
var lay_ph = null                # スマホ：見本のとなりの説明と、知らせの1行
var ph = null                    # スマホ・タブレットのときだけ（phone.gd。配置・指の操作・拡大）。PC では null
var hints = null                 # UI-F：言葉の手がかり（攻撃先の一言・相方のひとこと・出せない理由。src/tag/hints.gd）
var speed_arg := false           # 引数 --speed= で速さを決めた（LAB「演出の速さ」には合わせない）
var ready_at: Dictionary = {}    # 手番の頭：緑の印を点ける時刻（札・駒 → ready_clock の秒）
var ready_clock := 0.0
var ready_wave := false          # 次に動かせるようになったとき、緑の印を左から順に点ける
var menu_open := false           # 対戦中の「≡」の板
var stand_arg := false           # 引数 --stand（撮影用：総当たりの試合が始まるたびに「成績」の板を開く）
var stand_open := false          # 対戦中の「成績」の板
var menu_sure := -100000         # 「対戦をやめる」を1回押した時刻（3秒のうちに、もう一度で出る）
# ---- 対戦の手触り（ver0.7.0・12-22 遊んだメモ）：投了・演出中の入力・触っている札（touch.gd）・駒の左右分け
const Touch = preload("touch.gd")
const RUSH_SCALE := 16.0         # 演出中に入力が来たら、残りの演出をこの倍の速さで流しきる
const SPLIT_GAP := 36.0          # 駒を持ち主で分けるときの、仕切りの幅
var touch = null                 # 触っている札の合図と印（src/tag/touch.gd）
var rush_until := -1             # 早送りしている出来事の終わり（-1＝していない）
var rush_down = null             # 早送りの間に押された所（流しきったら、そこを押し直す）
var rush_end := false            # 早送りの間に「手番を終える」（Space）が来た
var _lmb := false                # 左ボタンを押している（早送りのあとで、押し直す・離すを決める）
var act_until := -1              # 手番のチームの行動の出来事の終わり（その演出の間は手番の時計を止める）
var concede_sure := -100000      # 「投了」を1回押した時刻（3秒のうちに、もう一度で申し出る）
var concede_wait := [0.0, 0.0]   # チームごと：人の投了の申し出から、ボットの相方が同意するまでの秒
var _split_sig := ""
var power_demo := -1          # 引数 --power_demo=<並びの始まり>（撮影用）：場の駒の見た目にだけ、いろいろな能力を付ける（局面は変えない）
var concede_demo := false        # 引数 --concede_demo（撮影用）：試合が始まったら、相方が投了を申し出る
var _rushed := false             # 早送りをした（流しきったら _rush_done が入力を通す）
var _menu_sig := ""
var _unit_scale := 1.0


func D(x: float) -> float:
	return x / maxf(0.2, speed)


func ink_of(cid: String) -> String:
	return String(Cards.get_card(cid).get("ink", ""))


func my_turn() -> bool:
	return phase == "play" and not v.is_empty() and int(v.turn_team) == 0 and not me_done and not spectator


func responding() -> bool:
	return false


func seat_name(seat: int) -> String:
	return String(seat_names[seat])


# ================================================================ 配置
## まんなかの線：敵の席の字の下（ROW_TOP）と、手札の上の案内の行のあいだの真ん中。2つの列は、この線をはさんで寄せる。
func mid_y() -> float:
	return roundf((ROW_TOP + _row_bottom()) * 0.5 / 3.0) * 3.0


func _row_bottom() -> float:
	return hand_y() - (float(look.M.hand_w) if look != null else 184.0) * 0.7 - 54.0


## 駒の幅：列の駒の数で決まる（4体まで 196・5体 176・6体から 150 が目安）。LAB「盤の駒の大きさ」が掛かる。上下・左右に入る大きさまで。
func row_w_for(n: int) -> float:
	var base := 196.0 if n <= 4 else (176.0 if n == 5 else 150.0)
	if ph != null:
		base = 212.0      # スマホ：入るだけ大きく
	var max_h := (_row_bottom() - ROW_TOP - ROW_GAP * 2.0) * 0.5
	var max_w: float = ((sz.x - ROW_SIDE * 2.0 if ph == null else ph.row_half() * 2.0) - 14.0 * maxf(0.0, n - 1.0) - SPLIT_GAP) / maxf(1.0, float(n))
	return maxf(60.0, floorf(minf(base * Tune.unit_scale(), minf(max_h / 1.4, max_w)) * 0.5) * 2.0)


## その列にいる駒の uid（出た順）。持ち主で分ける卓は、左の人の駒（出た順）→ 右の人の駒（出た順）。
func _row_ids(team: int) -> Array:
	var ids: Array = []
	for uid in units:
		var a = units[uid]
		if is_instance_valid(a) and not a.gone and int(a.get_meta("team")) == team:
			ids.append(uid)
	ids.sort()
	if split_on():
		var left: Array = ids.filter(func(id): return _left_side(units[id]))
		ids = left + ids.filter(func(id): return not _left_side(units[id]))
	return ids


## 駒を持ち主で左右に分けるか（12-22 メモ「味方のユニットが自陣の右と左で別れて表示されるように」）。
## LAB「駒を持ち主で分ける」（既定：分ける）。「駒は二人のもの」（shared_units）の卓では分けない。
func split_on() -> bool:
	return g != null and bool(Lab.val("split_units", true)) and not bool(g.cfg.get("shared_units", false))


## その駒が列の左か：自陣＝相方（席1）が左・自分が右／敵陣＝左上の敵（席2）が左・右上の敵（席3）が右（手札と名前の札がある側）。
func _left_side(a) -> bool:
	var p := int(a.pid)
	return p == 1 or p == 2


## その列で、左の人の駒の数（分けない卓は -1）。
func row_left_n(team: int) -> int:
	if not split_on():
		return -1
	var n := 0
	for uid in units:
		var a = units[uid]
		if is_instance_valid(a) and not a.gone and int(a.get_meta("team")) == team and _left_side(a):
			n += 1
	return n


func row_y(team: int) -> float:
	return roundf(mid_y() + (ROW_GAP + row_w(team) * 0.7) * (1.0 if team == 0 else -1.0))


func row_w(team: int) -> float:
	return row_w_for(maxi(1, _row_ids(team).size()))


func row_pos(team: int, i: int, n: int) -> Vector2:
	var w := row_w_for(maxi(1, n))
	var pitch := w + 14.0
	var x := sz.x * 0.5 + (i - (n - 1) * 0.5) * pitch
	# 持ち主で分ける：左の人の駒と右の人の駒のあいだに仕切りの幅（両方いるときだけ。片方だけなら真ん中のまま）
	var ln := row_left_n(team)
	if ln > 0 and ln < n:
		x += SPLIT_GAP * (0.5 if i >= ln else -0.5)
	return Vector2(roundf(x), roundf(mid_y() + (ROW_GAP + w * 0.7) * (1.0 if team == 0 else -1.0)))


## 仕切りの x（その列の左の人の駒と右の人の駒のあいだ。分けない卓・駒が無い列は NAN）。
## 片方の人しか駒が無ければ、その駒の列の端（空いた側）に寄る＝枚数のかたよりで動く。
func split_x(team: int) -> float:
	var ln := row_left_n(team)
	var n := _row_ids(team).size()
	if ln < 0 or n == 0:
		return NAN
	var w := row_w_for(maxi(1, n))
	var half := (w + 14.0) * 0.5
	if ln == 0:
		return row_pos(team, 0, n).x - half
	if ln >= n:
		return row_pos(team, n - 1, n).x + half
	return (row_pos(team, ln - 1, n).x + row_pos(team, ln, n).x) * 0.5


## その駒の、列の中の置き場。
func slot_of(a) -> Vector2:
	if not a.has_meta("team"):
		return a.position
	var team := int(a.get_meta("team"))
	var ids := _row_ids(team)
	var i := ids.find(int(a.uid))
	return row_pos(team, i, ids.size()) if i >= 0 else a.position


func hand_y() -> float:
	return sz.y - 152.0 if ph == null else ph.hand_y()


func hand_top() -> float:
	return hand_y() - float(look.M.hand_w) * 0.7


func king_rect(team: int) -> Rect2:
	if ph != null:
		return ph.king_rect(team)
	if team == 1:
		return Rect2(roundf(sz.x * 0.5 - 180.0), 18.0, 360.0, 96.0)
	return Rect2(42.0, sz.y - 150.0, 330.0, 108.0)


## 席 → 画面の置き場（0＝手に持つ席・1＝相方の板・2と3＝敵）。二人分を動かすとき（duo_view.gd）だけ、席とずれる。
func vseat(seat: int) -> int:
	return seat ^ me if seat == 0 or seat == 1 else seat


## 相方の板（いま手に持っていないほうの味方）。
func mate_rect() -> Rect2:
	return seat_rect(me ^ 1)


## その味方の駒で攻撃する席：二人分を動かすときは、駒の持ち主。
func atk_seat(uid: int) -> int:
	if duo != null and duo.on():
		var u: Dictionary = g.find_unit(uid)
		if not u.is_empty() and int(u.owner) < 2:
			return int(u.owner)
	return me


func seat_rect(seat: int) -> Rect2:
	seat = vseat(seat)
	if ph != null:
		return ph.seat_rect(seat)
	match seat:
		1:
			return Rect2(42.0, sz.y - 348.0, 330.0, 180.0)
		2:
			return Rect2(roundf(sz.x * 0.5 - 180.0 - 60.0 - 360.0), 30.0, 360.0, 84.0)
		3:
			return Rect2(roundf(sz.x * 0.5 + 180.0 + 60.0), 30.0, 360.0, 84.0)
	return Rect2(sz.x * 0.5 - 200.0, hand_y() - 100.0, 400.0, 200.0)


func seat_spot(seat: int) -> Vector2:
	if seat == me:
		return Vector2(sz.x * 0.5, hand_y())
	return seat_rect(seat).get_center()


func mana_rect() -> Rect2:
	if ph != null:
		return ph.mana_rect()
	return Rect2(sz.x - 372.0, sz.y - 318.0, 330.0, 126.0)


## 敵チームのゴールド：右の列のいちばん上（自分たちの欄は、同じ列の下）。
func foe_gold_rect() -> Rect2:
	if ph != null:
		return ph.foe_gold_rect()
	return Rect2(sz.x - 360.0, 45.0, 318.0, 78.0)


func end_rect() -> Rect2:
	if ph != null:
		return ph.end_rect()
	return Rect2(sz.x - 372.0, sz.y - 186.0, 330.0, 150.0)


func log_rect() -> Rect2:
	return recent_rect()


## 直前の数手の欄（右の列。マナの欄のすぐ上に、下の辺をそろえて5行まで積む）。
func recent_rect() -> Rect2:
	if ph != null:
		return ph.recent_rect()
	if charm_view != null and charm_view.on():      # チャームの欄がマナのすぐ上に入るので、その上に4行まで
		return Rect2(sz.x - 372.0, charm_view.panel().position.y - 48.0 - 256.0, 330.0, 256.0)
	return Rect2(sz.x - 372.0, mana_rect().position.y - 21.0 - 320.0, 330.0, 320.0)


## 敵の手札の裏を並べてよい幅（チャームのある試合は、右にチャームを置く）
func foe_span(r: Rect2) -> float:
	if charm_view == null or not charm_view.on():
		return r.size.x
	return 258.0 if ph == null else r.size.x - 120.0


func gloss_rect() -> Rect2:
	return Rect2(sz.x - 372.0, 150.0, 330.0, 262.0)


func inspect_pos() -> Vector2:
	return Vector2(42.0 + SHOW_W * 0.5, 150.0 + SHOW_W * 0.7)


## エモートのボタン：左の列の、見本札のすぐ下。手札は 6 枚から左端が x 434 まで広がるので、王の板の右（前の置き場）だと
## 左端の札に被った（astra-lead r2）。相方の吹き出しは 2 行でも y 633 から下なので、ここなら重ならない。
func emote_rect() -> Rect2:
	if ph != null:
		return ph.emote_rect()
	return Rect2(42.0, inspect_pos().y + SHOW_W * 0.7 + 12.0, 138.0, 42.0)


func aim_king(team: int) -> bool:
	return not sel.is_empty() and (sel.get("aims", []) as Array).has(Game.king_of(team))


func target_pos(t: int) -> Vector2:
	if t < 0:
		return king_rect(-1 - t).get_center()
	if units.has(t) and is_instance_valid(units[t]):
		return units[t].position
	return sz * 0.5


func guide_text() -> String:
	if phase != "play" or bool(v.get("over", false)):
		return ""
	if charm_view != null and charm_view.armed():
		return charm_view.guide()
	if not sel.is_empty():
		match String(sel.kind):
			"aim":
				return "対象を選ぶ（矢を重ねて放す）"
			"atk":
				return "攻撃する先を選ぶ（矢を重ねて放す）"
			"drag":
				return "上へ引っぱって放すと出す"
	if int(v.turn_team) != 0:
		return "敵チームが動いている"
	if me_done:
		return "相方が残りのゴールドで動いている"
	if duo != null and duo.on():
		return "いま：%sの手札 ／ Tab か左の板で持ちかえる ／ 攻撃は二人のどちらの駒でも" % seat_name(me)
	return "札を上へ引っぱって出す ／ 駒から矢を引いて攻撃する ／ 終えたら「手番を終える」"


var frame_arg := ""        # --frame=<枠の id>（撮影用）
var fact_arg := 0.0        # --fact=秒：--fcards の1枚目に、その秒で演技をさせる（撮影用）
var pv_arg := ""           # --pv=…：動画の素材を撮る舞台（pv_stage.gd）
var fcards_arg := ""       # --fcards=<札の id,…>：札の枠を並べて見る紙（frame_sheet.gd）
var ftilt_arg := ""
var fform_arg := ""


## 動画の素材を撮る舞台（撮影用）。
func _pv_stage() -> void:
	Cards.use(pattern_arg if pattern_arg != "" else "night_a")
	get_tree().root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	visible = false
	var st = load("res://src/tag/pv_stage.gd").new()
	get_tree().root.add_child(st)
	st.setup(self, pv_arg)


func _frame_sheet() -> void:
	Cards.use(pattern_arg if pattern_arg != "" else "night_a")
	Cards.color_limit = int(Cards.pool_rules().get("colors", 0))
	var sh = load("res://src/tag/frame_sheet.gd").new()
	add_child(sh)
	var t := ftilt_arg.split(",")
	sh.setup(self, Array(fcards_arg.split(",")), Vector2(float(t[0]), float(t[1])) if t.size() == 2 else Vector2.ZERO)


const Tele = preload("telemetry.gd")      # 遊んだ記録を /log へ（Web 版。中身は telemetry.gd、ここは呼び出しだけ）


# ================================================================ 起動
func _ready() -> void:
	version_line = "ver%s　%s　／　札の絵：Ink Studio の立体札" % [Version.VERSION, Version.DATE]
	var args := OS.get_cmdline_user_args()
	var deck_arg := ""
	for a in args:
		var s := String(a)
		if s.begins_with("--deck="):
			deck_arg = s.substr(7)
		elif s.begins_with("--seed="):
			seed_v = int(s.substr(7))
		elif s.begins_with("--speed="):
			speed = float(s.substr(8))
		elif s.begins_with("--ff="):
			ff = int(s.substr(5))
		elif s.begins_with("--brain="):
			brain_arg = s.substr(8)
		elif s == "--bot":
			auto_me = true
		elif s == "--auto":
			auto_me = true
			auto_run = true
			instant = true
		elif s == "--mute":
			muted = true
		elif s == "--shared":
			shared = true
		elif s.begins_with("--room="):
			room = s.substr(7)
		elif s.begins_with("--name="):
			my_name = s.substr(7)
		elif s.begins_with("--cid="):
			cid = s.substr(6)
		elif s.begins_with("--relay="):
			relay = s.substr(8)
		elif s.begins_with("--seat="):
			net_seat = int(s.substr(7))
		elif s == "--fast":
			instant = true
		elif s.begins_with("--need="):
			net_need = int(s.substr(7))
		elif s.begins_with("--frame="):
			frame_arg = s.substr(8)
		elif s.begins_with("--fform="):      # 名前の位置,数字の場所,字の大きさ（撮影用。例 low,card,20）
			fform_arg = s.substr(8)
		elif s.begins_with("--fcards="):
			fcards_arg = s.substr(9)
		elif s.begins_with("--pv="):
			pv_arg = s.substr(5)
		elif s.begins_with("--lab="):
			for kv in s.substr(6).split(","):
				var lv: String = kv.get_slice(":", 1)
				Lab.once[kv.get_slice(":", 0)] = lv == "1" if lv in ["0", "1"] else lv      # 選ぶ形の項目は、id をそのまま
		elif s.begins_with("--fact="):
			fact_arg = float(s.substr(7))
		elif s.begins_with("--ftilt="):
			ftilt_arg = s.substr(8)
		elif s == "--artlive":
			art_live = true
		elif s.begins_with("--limit="):
			limit_arg = int(s.substr(8))
		elif s == "--stand":
			stand_arg = true
		elif s == "--tut":
			tut_arg = true
		elif s == "--notut":
			notut = true
		elif s == "--netstart":
			net_autostart = true
		elif s.begins_with("--build="):
			build_arg = s.substr(8)
		elif s.begins_with("--pattern="):
			pattern_arg = s.substr(10)
		elif s.begins_with("--cfg="):
			cfg_path = s.substr(6)
		elif s == "--swap_demo" or s.begins_with("--swap_demo="):
			swap_demo = s.substr(12) if s.begins_with("--swap_demo=") else "trade"
			build_arg = "swap"
			if swap_demo in ["mid", "final", "game1", "game2"]:
				auto_me = true      # 撮影：山づくりも試合もボットで進めて、中間発表・最終順位で止める
		elif s.begins_with("--charms="):
			charm_arg = s.substr(9)
		elif s.begins_with("--hands="):
			hands_arg = int(s.substr(8))
		elif s.begins_with("--buildmin="):
			build_min_arg = float(s.substr(11))
		elif s.begins_with("--memlog="):
			_mem_interval_ms = maxi(0, int(float(s.substr(9)) * 1000.0))
	ph = Phone.make(self, args)
	InkSheets.set_phone_limit(12 if ph != null else InkSheets.KEEP)
	if ph != null:      # スマホは、枠の手前へ飛び出す層を少し粗く描く（演技の間、粒を2度描くため）
		preload("res://src/splat/splat_play.gd").out_scale = 0.7
	# 設定（LAB の値・最後に選んだパターンと作り方と山）。引数で試合をじかに始めるときは、保存したパターンに左右されない
	_menu_boot(deck_arg != "" or auto_run or build_arg != "")
	lay_bg = _full()
	lay_hud = _layer(func(ci): look.draw_hud(ci); look.draw_end_button(ci); if ph == null: _draw_gloss(ci))
	fx_low = _fx()
	lay_units = Node2D.new()
	add_child(lay_units)
	var lay_tags := _layer(func(ci): look.draw_split_tags(ci))      # 列の持ち主の名前：盾や殻は札より大きいので、駒より上に出す
	lay_hud.draw.connect(lay_tags.queue_redraw)
	lay_hand = Node2D.new()
	add_child(lay_hand)
	fx = _fx()
	lay_top = _layer(func(ci):
		if not arrow.is_empty():
			look.draw_arrow(ci, arrow)
		if night != null:
			night.draw_ride(ci)      # 騎乗の札を引っぱっている間の一言
		look.draw_king_note(ci)      # UI-F：王への一言・狙えない理由は、矢のあとに1回だけ（矢の点線と × に隠れない。割りこみの板より下）
		if touch != null:
			touch.draw_top(ci)       # 触っている札：ほかの人の角印・狙いの点線の矢（touch.gd）
		if toast_t > 0.0 and ph == null:
			look.draw_toast(ci, toast, minf(1.0, toast_t)))
	lay_pick = _layer(func(ci):
		if charm_view != null:
			charm_view.draw_top(ci))
	lay_pick.z_index = 12      # 手札は右の札ほど上（z＝0〜8）。lay_top のままだと、左端の札にしか印が出ない
	lay_top.draw.connect(lay_pick.queue_redraw)
	lay_over = _layer(func(ci):
		if phase == "title" and ph != null:
			ph.draw_title(ci)
		elif phase == "title":
			look.draw_title(ci)
		elif phase == "code" or phase == "lobby":
			look.draw_lobby(ci)
			_swap_draw(ci)
		elif phase == "tut":
			look.draw_tut(ci)
		elif phase == "over" and not busy:
			look.draw_over(ci)
		elif phase == "play" and stand_open and not series.is_empty():
			look.draw_series_panel(ci)
		_ui_check()
		look.draw_ui_btns(ci))
	if ph != null:
		lay_over.z_index = 72      # スマホ：大きな見本（65）・持った札（70）より上に、ボタンと「≡」の板
		lay_ph = _layer(func(ci):
			ph.draw_gloss(ci)
			if toast_t > 0.0:
				look.draw_toast(ci, toast, minf(1.0, toast_t)))
		lay_ph.z_index = 66
	fx_top = _fx()
	lay_post = _full()
	sfx = Sfx.new()
	add_child(sfx)
	sfx.on = not muted
	music = AudioStreamPlayer.new()
	add_child(music)
	music.finished.connect(_next_track)
	juke = Jukebox.new(self)
	_load_audio()
	look = Look2.new()
	feel = Feel.new()      # ボタンの手触り（触れる・押す）。見た目が描くときに読む
	feel.b = self
	add_child(feel)
	gate = Gate.new()      # 場面の切りかわりの扉（いちばん上）
	gate.b = self
	gate.z_index = 200
	add_child(gate)
	if frame_arg != "":
		look.force_frame = frame_arg
	if fform_arg != "" and look.cur_frame() != null and look.edge_on():
		var ff := fform_arg.split(",")
		look.cur_frame().force_name = ff[0]
		look.cur_frame().force_stat = ff[1]
		look.cur_frame().force_size = ff[2]
	look.setup(self)
	if ph != null:
		ph.setup()
	if fcards_arg != "":
		_frame_sheet.call_deferred()
	if pv_arg != "":
		_pv_stage.call_deferred()
	inspect = CardActor.new()
	inspect.setup(self, "", "show", SHOW_W)
	inspect.visible = false
	inspect.z_index = 5
	lay_hand.add_child(inspect)
	get_viewport().size_changed.connect(_resized)
	_resized()
	holder = Holder.new()      # 手に持った札（紙の手触り・シャカパチ）
	add_child(holder)
	holder.setup(self)
	var stills := Stills.new()      # Web：つかんだ札の窓を、その角度から描き直す記録（Web 以外では何もしない）
	stills.table = self
	add_child(stills)
	var arts := ArtPacks.new()      # Web：五夜の箱の絵を、その箱を選んだときに読みこむ（Web 以外では何もしない）
	arts.table = self
	add_child(arts)
	_menu_nodes()
	Tele.attach(self)
	if Tele.on() and OS.has_feature("web"):
		version_line += "　／　" + Tele.NOTICE
	react_view = ReactView.new()     # 自分で lay_units のすぐ上へ入る（手札の下）
	add_child(react_view)
	react_view.setup(self)
	_net_boot()
	if room != "":
		_net_join(room)
	elif build_arg=="throne" or (_is_web() and _js("new URLSearchParams(location.search).get('mode')||''")=="throne"):
		build_mode="throne"
		start_build("throne")
	elif build_arg in ["sealed", "taba", "draft", "round", "swap"]:
		start_build(build_arg)
	elif Cards.presets().has(deck_arg) or auto_run:
		start_match(deck_arg if Cards.presets().has(deck_arg) else String(Cards.presets()[0]))
	else:
		var cf1 := ConfigFile.new()
		cf1.load(cfg_path)
		if tut_arg or (not notut and not bool(cf1.get_value("tut", "seen", false))):
			_tut_open()
	_booting = false


func _full() -> Control:
	var c := Control.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.size = sz
	add_child(c)
	return c


func _layer(f: Callable) -> Node2D:
	var n := Node2D.new()
	add_child(n)
	n.draw.connect(func():
		if look != null:
			U.up = ph != null
			f.call(n)
			U.up = false)
	return n


func _fx() -> Node2D:
	var f = Fx.new()
	f.battle = self
	add_child(f)
	return f


func _resized() -> void:
	sz = get_viewport_rect().size
	_text_edge()
	lay_bg.size = sz
	lay_post.size = sz
	if look != null:
		look.resized(sz)
		if ph != null:
			ph.resized()
	lobby_btns = []
	for c in 4:
		lobby_btns.append({"rect": Rect2(roundf(sz.x * 0.5 - 630.0 + (c / 2) * 660.0), 380.0 + (c % 2) * 180.0, 600.0, 156.0), "hover": false})
	lobby_start.rect = Rect2(roundf(sz.x * 0.5 + 234.0), 734.0, 396.0, 126.0)
	_ui_key = ""
	if lab_view != null:
		lab_view.queue_redraw()
	btn.rect = end_rect()
	var sr := seat_rect(1)
	hold_btn.rect = Rect2(sr.end.x - 138.0, sr.end.y - 54.0, 120.0, 39.0) if ph == null else ph.hold_rect()
	_layout_all(0.0)
	if bld_view != null and is_instance_valid(bld_view):
		bld_view.resized(sz)
	_redraw()


## 字の縁：1080 より低い窓では、縮めて写すので、縁を立てたままだと細い横線が消える（12-26 の試遊で、画面の高さ 855〜914 の人だけに出た）。
func _text_edge() -> void:
	if ph == null:
		U.soft(float(DisplayServer.window_get_size().y) / maxf(1.0, sz.y) < 0.998 and String(Lab.val("small_text", "soft")) == "soft")


func _redraw() -> void:
	lay_hud.queue_redraw()
	lay_top.queue_redraw()
	lay_over.queue_redraw()
	if menu != null:
		menu.queue_redraw()
	if bld_view != null and is_instance_valid(bld_view):
		bld_view.queue_redraw()


func _load_audio() -> void:
	var dir := "res://audio/sets/tavern"
	var j = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join("set.json")))
	if not (j is Dictionary):
		return
	sfx.set_pack(dir, j.get("sfx", {}))
	music.volume_db = float(j.get("music_db", -10.0)) - 4.0
	_bgm_db0 = music.volume_db
	_bgm_load(_bgm_pick())   # LAB の登録（_menu_boot）は music を作る前なので、ここで読む
	_bgm_vol()


# ---- BGM の組
## 組の一覧は audio/bgm/bgm.json（tools/bgm_sets.py が作る。どれも CC0）。LAB の「音 → BGM の曲」で切り替える。
## デスクトップは res:// からそのまま読む。Web は最初の pck に入れず、選んだ組だけを bgm/<組>/ から取りに行く（web.sh）。
const Jukebox = preload("jukebox.gd")
const BGM_JSON := "res://audio/bgm/bgm.json"
var _bgm_sets: Array = []
var _bgm_id := ""
var _bgm_db0 := -14.0
var _track_info: Array = []     # 曲ごとの {key, title, own…}（jukebox.gd の info_of）
var juke                        # おまかせと Good／Bad（jukebox.gd）
var _track_db: Array = []       # 曲ごとの大きさの直し（bgm.json の db）
var _bgm_fade := 0.0:           # 組を替えるときの、しぼり（dB）
	set(v):
		_bgm_fade = v
		_bgm_vol()
var _bgm_tw: Tween
var _bgm_box := ""              # 曲を合わせた箱（替わったら選び直す）


func _bgm_list() -> Array:
	if _bgm_sets.is_empty():
		var j = JSON.parse_string(FileAccess.get_file_as_string(BGM_JSON))
		if j is Dictionary:
			_bgm_sets = j.get("sets", [])
	return _bgm_sets


func _bgm_set(id: String) -> Dictionary:
	for s in _bgm_list():
		if String(s.id) == id:
			return s
	return {}


## いま流す組。箱に専用の曲（bgm.json の for）があればそれ、無ければ LAB で選んだ組。
func _bgm_pick() -> String:
	if bool(Lab.val("bgm_box", false)):
		for s in _bgm_list():
			if (s.get("for", []) as Array).has(Cards.pool_id()):
				return String(s.id)
	return String(Lab.val("bgm_set", Jukebox.MIX))


## 箱が替わったら曲も合わせる（しぼって替えて、ゆっくり戻す）。
func _bgm_follow() -> void:
	if music == null or _bgm_box == Cards.pool_id():
		return
	_bgm_box = Cards.pool_id()
	var id := _bgm_pick()
	if id == _bgm_id:
		return
	if _bgm_tw != null:
		_bgm_tw.kill()
	if not music.playing:
		_bgm_fade = 0.0
		_bgm_load(id)
		return
	_bgm_tw = create_tween()
	_bgm_tw.tween_property(self, "_bgm_fade", -40.0, 0.5)
	_bgm_tw.tween_callback(func(): _bgm_load(_bgm_pick()))
	_bgm_tw.tween_property(self, "_bgm_fade", 0.0, 1.2).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)


func _bgm_vol() -> void:
	if music != null:
		var tr := float(_track_db[_track_i]) if _track_i < _track_db.size() else 0.0
		music.volume_db = _bgm_db0 + float(Lab.val("bgm_db", 0.0)) + tr + _bgm_fade


## 組を替える。同じ組なら何もしない。曲は組の頭から。
func _bgm_load(id: String) -> void:
	if id == _bgm_id or music == null:
		return
	var st := _bgm_set(id)
	if st.is_empty() and id != Jukebox.MIX:
		return
	_bgm_id = id
	music.stop()
	juke.stop()
	if id == Jukebox.MIX:
		juke.start()
		return
	_track_info = []
	_tracks = []
	_track_db = []
	_track_i = 0
	var dir := String(st.dir)
	var web_fetch := _is_web() and dir.begins_with("res://audio/bgm/")
	for tr in st.get("tracks", []):
		var path := dir.path_join(String(tr.file))
		if web_fetch:
			continue
		var s := AudioStreamOggVorbis.load_from_file(path)
		if s != null:
			_tracks.append(s)
			_track_db.append(float(tr.get("db", 0.0)))
			_track_info.append(Jukebox.info_of(st, tr))
	if web_fetch:
		_bgm_fetch(st)
	_bgm_vol()
	_music_sync()


## Web：選んだ組の曲を順に取りに行き、届いた曲から回す（届く前に組を替えたら捨てる）。
func _bgm_fetch(st: Dictionary) -> void:
	var id := String(st.id)
	var gen: int = juke._gen
	var base := _js("new URL('bgm/', location.href).href")
	for tr in st.get("tracks", []):
		var s: AudioStream = await Jukebox.grab(get_tree(), base + id + "/" + String(tr.file))
		if gen != juke._gen:      # 届く前に組を替えた
			return
		if s != null:
			_tracks.append(s)
			_track_db.append(float(tr.get("db", 0.0)))
			_track_info.append(Jukebox.info_of(st, tr))
			_music_sync()


func _music_sync() -> void:
	var want: bool = not muted and bgm_on and not _tracks.is_empty() and DisplayServer.get_name() != "headless"
	if want and not music.playing:
		music.stream = _tracks[_track_i]
		_bgm_vol()
		music.play()
	elif not want:
		music.stop()


func _next_track() -> void:
	if _tracks.is_empty() or muted or not bgm_on:
		return
	if _bgm_id == Jukebox.MIX:
		if juke.rep > 0:      # 短い曲は続けて流す
			juke.rep -= 1
			music.play()
		else:
			juke.step()
		return
	juke.heard = 0.0
	_track_i = (_track_i + 1) % _tracks.size()
	music.stream = _tracks[_track_i]
	_bgm_vol()
	music.play()


## Bad を付けた曲をしぼって、次の曲へ。
func _bgm_skip() -> void:
	if _bgm_tw != null:
		_bgm_tw.kill()
	var id := _bgm_id
	_bgm_tw = create_tween()
	_bgm_tw.tween_property(self, "_bgm_fade", -40.0, 0.4)
	_bgm_tw.tween_callback(func():
		if _bgm_id == id:
			juke.rep = 0
			_next_track())
	_bgm_tw.tween_property(self, "_bgm_fade", 0.0, 0.5)


# ================================================================ 試合
func _solo_setup() -> void:
	if online:
		_net_leave()
	if seed_v <= 0:
		seed_v = int(Time.get_unix_time_from_system()) % 1000000 + 1
	c_me = 0
	who = [0, 1, 2, 3]
	human = [not auto_me, false, false, false]
	seat_names = SEAT_NAME.duplicate()
	spectator = false
	game_limit = turn_limit


func start_match(deck: String) -> void:
	_solo_setup()
	throne_last = false
	_use_pattern(pattern)
	if not Cards.presets().has(deck):
		deck = String(Cards.presets()[0])
	my_deck = deck
	series = {}
	var other := _preset_other(deck)
	bld_kind = "preset"
	last_decks = [deck, other, deck, other]
	over_hint = "R：もう一戦（同じ山）　／　T：パターン・山を選び直す"
	_words_ask()
	_begin_game(seed_v, last_decks, [0, 1, 2, 3], false)
	seed_v += 1


## ひとり用：デッキを作る所から始める（相方と敵チームはボット）。
func close_throne():
	if throne!=null:
		throne.visible=false
		throne.set_process(false)
		throne.queue_free()
		throne=null

func open_throne(sd,replay=false):
	close_throne()
	_clear_table()
	Cards.use("v040")      # 玉座戦の札名・絵は、題で選んだ箱と別に読む。
	g=null
	bld=null
	phase="throne"
	throne=preload("res://src/throne/table.gd").new()
	add_child(throne)
	throne.setup(self,sd,replay)
	_redraw()

func start_build(mode: String) -> void:
	_solo_setup()
	throne_last = mode == "throne"
	if mode=="throne":
		open_throne(seed_v)
		seed_v+=1
		return
	_use_pattern(pattern)
	if not Patterns.builds_of(game_pattern).has(mode):
		# その作り方が出来ない箱（40 枚の箱など）：用意された山で始める
		start_match(menu.deck() if menu != null else "")
		return
	over_hint = "R：もう一戦（同じ山）　／　T：パターン・山を選び直す"
	_words_ask(mode)
	_begin_build(seed_v, mode, false)
	seed_v += 1


## ひとり用：同じ山で、もう一戦。
func _rematch() -> void:
	if online or last_decks.size() != 4:
		return
	if not series.is_empty():
		if phase == "over" and int(series.i) < _series_last():
			_series_next(false)
		return
	_solo_setup()
	_begin_game(seed_v, last_decks, [0, 1, 2, 3], false)
	seed_v += 1


## 卓の上のものを全部片づける（試合・構築を始める前）。
func _clear_table() -> void:
	_gen += 1
	me = 0
	Cards.color_limit = 0
	for u in units:
		if is_instance_valid(units[u]):
			units[u].queue_free()
	units.clear()
	for a in hand:
		if is_instance_valid(a):
			a.queue_free()
	hand.clear()
	for a in hand_flights:
		if is_instance_valid(a):
			a.queue_free()
	hand_flights.clear()
	if pending != null and is_instance_valid(pending):
		pending.queue_free()
	pending = null
	fx.clear()
	fx_low.clear()
	fx_top.clear()
	sel = {}
	press = {}
	hover = null
	arrow = {}
	v = {}
	gloss = []
	if holder != null:
		holder._clear()
		holder.shown.drop()
	if inspect != null:
		inspect.visible = false
	_battle_clear()
	if react_view != null:
		react_view.reset()


## 試合を始める（ひとり用もオンラインも）。quiet＝中継の記録を読み直している最中（演出なし）。
func _begin_game(sd: int, decks: Array, perm: Array, quiet: bool) -> void:
	_clear_table()
	_build_close()
	bld = null
	g = Game.new()
	g.tmp["hand_viewer"] = me
	var rules := _game_rules()
	Cards.color_limit = Build.colors_of(bld_kind if bld_kind != "" else "preset", rules)
	var charms: Array = series.get("charms", [])
	if charms.size() == 4:
		rules["charm"] = range(4).map(func(l): return (charms[int(who[_glob(l)])] as Array).duplicate())      # チャーム（charm.gd）：この画面の席の順
	if charm_arg != "" and series.is_empty():
		rules["charm"] = Array(charm_arg.split(",")).map(func(q): return Array(String(q).split("+")))
	if hands_arg > 0:
		rules["hand_first"] = hands_arg
		rules["hand_second"] = hands_arg
	g.setup(sd, decks, rules, perm)
	Weights.ready()      # ボットの目を、試合の前に読んでおく（最初の手番で引っかからない）
	_series_head_in()      # 二番勝負：いま何戦目か・前の試合の勝ち負け（g.s.series_game・series_prev。連戦でなければ 0・空）
	Tele.match_start(self, sd)
	# 早送り（撮影・確認用）
	var guard := 0
	while ff > 0 and not online and not bool(g.s.over) and guard < 400:
		var t := int(g.s.turn_team)
		Bot.run_turn(g, t)
		ff -= 1
		guard += 1
	ff = 0
	ev_i = g.events.size()
	if not online and not spectator and duo != null:
		duo.begin()      # 相方も自分で動かす（デッキ作りが済んでから）
	phase = "play"
	busy = false
	net_wait = false
	act_n = 0
	done = [false, false, false, false]
	hold = [false, false]
	spent = [0, 0]
	budget = [0, 0]
	budget[int(g.s.turn_team)] = g.mana() / 2
	turn_left = float(game_limit)
	rope_on = false
	emos = {}
	emo_open = false
	yomi = {}
	yomi_at = {}
	yomi_hint = false
	_sync()
	_begin_team_turn()
	if not instant and not quiet and not _words_hold():
		_start_banner()
	think = 1.6
	_redraw()
	if auto_run and not online:
		_auto_loop()


func _auto_loop() -> void:
	var n := 0
	while not bool(g.s.over) and n < 300:
		Bot.run_turn(g, int(g.s.turn_team))
		n += 1
	ev_i = 0
	await _pump()
	print("AUTO ok=%s winner=%d turns=%d events=%d units=%d" % [str(bool(g.s.over)), int(g.s.winner), int(g.s.turn_no), g.events.size(), units.size()])
	if not series.is_empty() and bool(g.s.over) and int(series.i) < _series_last():
		if not bool(series.scored):
			_series_score()
		_series_next(false)      # 総当たり・二番勝負：次の試合も通す（_begin_game が、また _auto_loop を呼ぶ）
		return
	if not series.is_empty() and not bool(series.scored):
		_series_score()
	get_tree().quit()


## asleep＝眠っている（眠らされた手番と、そのあとの持ち主の手番のあいだ。出したばかりの「準備」とは別の印）。
func _pub(u: Dictionary) -> Dictionary:
	var was = units.get(int(u.uid))
	var slept: bool = was != null and is_instance_valid(was) and bool(was.pub.get("asleep", false))
	var asleep: bool = int(u.get("sleep", 0)) > 0 or (bool(u.sick) and slept and Game.team_of(int(u.owner)) == int(g.s.turn_team))
	var pub := {"atk": int(u.atk), "hp": int(u.hp), "max_hp": int(u.max_hp), "kw": (u.kw as Array).duplicate(), "sick": bool(u.sick), "tough": bool(u.tough), "crowned": false, "asleep": asleep}
	if (u.flags as Dictionary).has("mount"):
		pub["mount"] = String(u.flags.mount)      # 騎乗：重ねた札
	if bool((u.flags as Dictionary).get("stone", false)):
		pub["stone"] = true                       # 看取られた太陽：石になっている（絵も石の色）
	if u.has("tide"):
		pub["tide"] = bool(u.tide)
	if u.has("ate"):
		pub["ate"] = (u.ate as Array).duplicate()
	TideView.pub_add(u, pub)
	return pub


## 画面をエンジンの今の状態に合わせる（出来事の再生が終わるたび）。
func _sync() -> void:
	var s: Dictionary = g.s
	g.tmp.erase("hand_swaps")
	v = {"life": [int(s.teams[0].life), int(s.teams[1].life)], "mana": g.mana(), "mana_max": [int(s.teams[0].mana_max), int(s.teams[1].mana_max)],
		"turn_team": int(s.turn_team), "turns": int(s.teams[int(s.turn_team)].turns), "over": bool(s.over), "winner": int(s.winner),
		"hand_n": [], "deck_n": [], "deck": [], "log": v.get("log", []), "say": v.get("say", ""), "shake": v.get("shake", [0.0, 0.0])}
	if Cards.pool_id() == "night_u":
		v["wave"] = s.teams.map(func(tm): return int(tm.get("wave", 0)))
		v["again"] = s.teams.map(func(tm): return bool(tm.get("again", false)))
		v["mouth"] = s.teams.map(func(tm): return int(tm.get("mouth", 0)))
	for i in 4:
		v.hand_n.append((s.seats[i].hand as Array).size())
		v.deck_n.append((s.seats[i].deck as Array).size())
		var did := String(s.seats[i].deck_id)
		v.deck.append(did if did != "custom" else ("draft" if bld_kind in ["draft", "round"] else "sealed"))
	if StarView.on():
		v["open"] = s.seats.map(func(st): return String(st.deck[-1]) if st.has("open") and not (st.deck as Array).is_empty() else "")
	if star != null:
		star.sync()
	if charm_view != null:
		_pick_charm_view()
		charm_view.sync()
	if grave != null:
		grave.sync()
	if night != null:
		mitori.sync()
		blood.sync()
		v["night"] = night.state()      # 五夜の箱：王冠の持ち主・守られている王・この手番に出した数
	v_turn = me if int(s.turn_team) == 0 else -1
	# 場
	var live := {}
	for t in 2:
		for u in s.teams[t].board:
			live[int(u.uid)] = true
			var a = units.get(int(u.uid))
			if a != null and is_instance_valid(a) and (int(a.get_meta("team")) != t or int(a.pid) != int(u.owner)):
				a.queue_free()      # 奪われた駒（演出を飛ばしたとき）：持ち主の側に作り直す
				a = null
			if a == null or not is_instance_valid(a):
				a = _make_unit(u, t)
			elif String(a.cid) != String(u.cid) and String(a.cid) != "_down" and String(u.cid) != "_down":
				a.cid = String(u.cid)      # 姿が変わった駒（演出を飛ばしたとき）
				a.card = Cards.get_card(a.cid)
				a.redraw()
			a.set_pub(_pub(u))
			a.queue_redraw()
	for uid in units.keys():
		if not live.has(uid):
			if is_instance_valid(units[uid]):
				units[uid].queue_free()
			units.erase(uid)
	# 手札
	var hs: Array = s.seats[me].hand
	var ok := hs.size() == hand.size()
	if ok:
		for i in hs.size():
			if not is_instance_valid(hand[i]) or String(hand[i].cid) != String(hs[i]):
				ok = false
	if not ok:
		for a in hand:
			if is_instance_valid(a):
				a.queue_free()
		hand.clear()
		for cid in hs:
			hand.append(_make_my_hand(String(cid), seat_spot(me)))
	if pending != null and is_instance_valid(pending):
		pending.queue_free()
	pending = null
	if bool(s.over):
		phase = "over"
	_layout_all(0.2)
	_mark()
	_redraw()


func _make_unit(u: Dictionary, team: int):
	var a = CardActor.new()
	a.setup(self, String(u.cid), "unit", row_w(team))
	a.uid = int(u.uid)
	a.pid = int(u.owner)
	a.mine = team == 0
	a.set_meta("mate", int(u.owner) == 1)
	a.set_meta("team", team)
	a.pub = _pub(u)
	a.position = row_pos(team, g.board(team).size() - 1, g.board(team).size())
	lay_units.add_child(a)
	units[int(u.uid)] = a
	return a


func _make_hand(cid: String, at: Vector2):
	var a = CardActor.new()
	if ph != null:
		a.set_meta("low", true)
	a.setup(self, cid, "hand", float(look.M.hand_w))
	a.pid = me
	a.mine = true
	a.position = at
	a.set_art_play(false)
	lay_hand.add_child(a)
	return a


## 自分の手札に入る札（配る・引く・手札へ戻る）。UI-E（astra r4 ②）：観戦（席なし）は席0の手札も秘密なので裏で描く。
## 札の中身は、エンジンの手札と順を合わせるために持つだけ（触れても開かない：_hand_at）。表で出たときは react_view が表に返す。
func _make_my_hand(cid: String, at: Vector2):
	var a = _make_hand(cid, at)
	if spectator:
		a.set_face_down(true)
	return a


func _layout_all(dur: float) -> void:
	if g == null:
		return
	for t in 2:
		_layout_row(t, dur)
	_layout_hand(dur)


## 列を並べ直す。駒の数で幅が変わる。hold＝動かさない駒（出てくる途中）。戻り値は、その駒の置き場。
func _layout_row(team: int, dur: float, hold = null) -> Vector2:
	var ids := _row_ids(team)
	var w := row_w_for(maxi(1, ids.size()))
	var out := Vector2(sz.x * 0.5, row_y(team))
	for i in ids.size():
		var a = units[ids[i]]
		var p := row_pos(team, i, ids.size())
		if a == hold:
			out = p
			continue
		if stage != null and stage.holds(a):
			continue      # 攻撃して、当てた所で止まっている駒は動かさない（戻るときに置き場を聞く）
		if not is_equal_approx(a.w, w):
			# 幅が変わる：描き直して、大きさの差は動きの中でなめらかに詰める
			var k: float = a.w / w * a.scale.x
			a.set_w(w)
			if dur > 0.0 and not instant:
				a.scale = Vector2(k, k)
		a.z_index = 0
		a.go(p, 0.0, 1.0, dur)
	return out


func _hand_slot(i: int, n: int) -> Vector2:
	var pitch := minf(float(look.M.hand_pitch), float(look.M.hand_span) / maxf(1.0, n - 1))
	var rest := 0.0 if my_turn() else float(look.M.hand_rest)
	return Vector2(roundf(sz.x * 0.5 + (i - (n - 1) * 0.5) * pitch), hand_y() + rest)


func _layout_hand(dur: float) -> void:
	var n := hand.size()
	for i in n:
		var a = hand[i]
		if not is_instance_valid(a) or (not sel.is_empty() and sel.get("actor") == a):
			continue
		var p := _hand_slot(i, n)
		var open: bool = a == hover and sel.is_empty() and ph == null
		if ph != null and a == hover and sel.is_empty():
			p.y -= 33.0      # スマホ：開かずに少し上げる（読むのは、上に出る大きな見本で）
		a.set_open(open)
		a.set_w(look.open_w() if open else float(look.M.hand_w))
		a.set_cover(0.0 if open or i == n - 1 else maxf(0.0, float(look.M.hand_w) - (_hand_slot(1, n).x - _hand_slot(0, n).x)))
		if open:
			p.y = roundf(sz.y - a.size().y * 0.5 - 44.0)
			p.x = clampf(p.x, a.w * 0.5 + 380.0, sz.x - a.w * 0.5 - 380.0)
		a.z_index = 50 if open else i
		a.set_lift(1.0 if open else 0.0)
		a.go(p, 0.0, 1.0, dur if not open else 0.12)


## 出せる札・動かせる駒の印。
func _mark() -> void:
	var can: bool = my_turn() and not busy and not auto_me and not net_wait
	if ready_wave and can:
		_ready_wave()
	for i in hand.size():
		var a = hand[i]
		if not is_instance_valid(a):
			continue
		var ok: bool = can and (not g.play_targets(me, i).is_empty() or (react_view != null and react_view.can_down(i)))      # UI-E：伏せてなら出せる札も明るく（離すと2択）
		a.set_dim(0.6 if phase == "over" else (0.0 if (ok or not my_turn()) else 0.5))
		if sel.is_empty() or sel.get("actor") != a:
			a.set_hl(charm_view.hand_hl(i, "ready" if (ok and _ready_lit(a)) else ""))
		_mark_trigs(a)
	for uid in units:
		var a = units[uid]
		if not is_instance_valid(a) or a.gone:
			continue
		var hl := ""
		if not sel.is_empty() and (sel.get("aims", []) as Array).has(uid):
			hl = "target"
		elif not sel.is_empty() and sel.get("actor") == a:
			hl = "select"
		elif can and sel.is_empty() and not g.attack_targets(atk_seat(uid), uid).is_empty() and _ready_lit(a):
			hl = "ready"
		a.set_hl(charm_view.hl_of(int(uid), hl))
		a.set_art_play(art_live)
	# ボタン
	if phase != "play":
		btn.state = "wait"
		btn.label = ""
		btn.sub = ""
	elif int(v.turn_team) != 0:
		btn.state = "wait"
		btn.label = "敵の手番"
		btn.sub = ""
	elif _answer_wait() and not spectator:
		# UI-E（astra r4 ③）：割りこみの返答を待つ間は終えさせない（出せる札も攻撃先も無いので、緑にしない）。帯の「相手が考えています」とそろえる
		btn.state = "wait"
		btn.label = "相手を待つ" if int(g.s.pend.team) != 0 else "割りこみ中"
		btn.sub = ""
	elif auto_me or spectator:
		btn.state = "wait"
		btn.label = "相方を待つ" if not spectator else "観戦中"
		btn.sub = ""
	elif me_done:
		btn.state = "idle"
		btn.label = "終えた"
		btn.sub = "もう一度押すと戻せる"
	else:
		btn.state = "go" if _nothing_left() else "idle"
		btn.label = "手番を終える"
		btn.sub = ("共有の残り %d ゴールドは相方へ" if ph == null else "残り %d ゴールドは相方へ") % int(v.mana) if int(v.mana) > 0 else ("Space" if ph == null else "")
		if int(v.mana) <= 0 and charm_view.usable(me):
			btn.sub = "チャームがまだ使える"
		if duo != null and duo.on():
			btn.sub = "%sの手札がまだ出せる" % seat_name(me ^ 1) if duo.more() else "二人とも終える"
	hold_btn.show = phase == "play" and int(v.turn_team) == 0 and not me_done and not auto_me and not human[1] and not spectator
	hold_btn.on = mate_hold
	hold_btn.label = "動いて" if mate_hold else "待って"
	if hints != null:
		hints.refresh()      # UI-F：攻撃先の一言を、いまの状態で（変わったときだけ作り直す）
	lay_hud.queue_redraw()


## 割りこみの返答待ち（エンジンの保留が開いている）。この間は「手番を終える」も、その取り消しも効かない（astra r4 ③）。
func _answer_wait() -> bool:
	return g != null and g.s.has("pend")


func _nothing_left() -> bool:
	if charm_view.usable(me): return false
	if duo != null and duo.more(): return false
	if react_view != null and react_view.more_to_do(): return false      # UI-E：伏せて出せる札・表にできる駒
	for i in hand.size():
		if not g.play_targets(me, i).is_empty():
			return false
	for uid in units:
		if not g.attack_targets(atk_seat(uid), uid).is_empty():
			return false
	return true


## 手番の頭：出せる札・動かせる駒の緑の印を、左から順に点ける（0.06 秒ずつ）。
func _ready_wave() -> void:
	ready_wave = false
	ready_at.clear()
	if instant:
		return
	var list: Array = []
	for i in hand.size():
		if is_instance_valid(hand[i]) and (not g.play_targets(me, i).is_empty() or (react_view != null and react_view.can_down(i))):      # UI-E：伏せてなら出せる札も同じ波で
			list.append(hand[i])
	for uid in _row_ids(0):
		if not g.attack_targets(atk_seat(int(uid)), int(uid)).is_empty():
			list.append(units[uid])
	for i in list.size():
		ready_at[list[i].get_instance_id()] = ready_clock + 0.06 * (i + 1)
	if not list.is_empty():
		sfx.play("deal", -12.0)


func _ready_lit(a) -> bool:
	var id: int = a.get_instance_id()
	return not ready_at.has(id) or ready_clock >= float(ready_at[id])


## 手札の「条件つきの効果」の小札：いま出したら起きるものを緑にする（分かるのは、自分たちの手番の間だけ）。
## 出来事の再生中（busy）は、ルールの状態（g.s）が画面より先へ進んでいるので点け替えない。
## 点け替えるのは、見せた所（手番の頭・味方が札を出した所＝mark_trigs_hand）と、再生が終わった所（_sync → _mark）。
## 二戦の箱の「いまの試合の行」を札に出す場面か（対戦中と、その決着の画面。デッキ作り・一覧では2行とも同じ明るさ）。
func line_live() -> bool:
	return g != null and phase in ["play", "over"]


func _mark_trigs(a, force: bool = false) -> bool:
	if busy and not force:
		return false
	if spectator:
		return false      # UI-E（astra r4 ②）：観戦の手札は裏。条件の点き方（と音）で中身を教えない
	var c: Dictionary = a.card
	if (Cards.trigs_of(c) as Array).is_empty():
		return false
	var on: Array = []
	if phase == "play" and not bool(g.s.over) and int(g.s.turn_team) == 0:
		var cd: Dictionary = g.conds(me, c)
		for k in cd:
			if bool(cd[k]):
				on.append(k)
	elif line_live():
		on.append(Encore.line_now(g))      # 二戦の箱の行は手番に関係しない（この条件を持たない札では何も起きない）
	return stage.set_trigs(a, c, on, true)


## 手札ぜんぶの条件の札を、いまの状態で点け替える（出来事の再生の途中から呼ぶ）。
## chime＝新しく点いた札があれば、小さな音で知らせる（相方が出した → 連携が点いた、など）。
func mark_trigs_hand(chime: bool = false) -> void:
	var lit := false
	for a in hand:
		if is_instance_valid(a) and _mark_trigs(a, true):
			lit = true
	if lit and chime and not instant and not auto_me:
		sfx.play("pick", -5.0, 1.5)


# ================================================================ 手番の進行（相方・敵）
## 手番の頭（画面の上で）。相方がボットなら、ひとこと：中身は言わず、欲しいマナだけ。
func _begin_team_turn(read: bool = false) -> void:
	think = 1.8
	yomi_hint = false
	if hints != null:
		hints.held = false      # 前の手番のひとことは残さない
	if int(g.s.turn_team) != 0 or bool(g.s.over) or human[1] or spectator:
		_say("")
		return
	if not read and _yomi_on(0) and hints != null and Hints.on("hint_mate"):
		var ask := _bot_ask(0)      # 相方が手番まるごと読むとき：読み終えてから、ひとことを言う（_process が少しずつ進める）
		_yomi_of(0).begin(g, ask.seats, int(ask.cap), bool(ask.link))
		yomi_t0[0] = Time.get_ticks_msec()
		yomi_hint = true
		return
	if hints != null and Hints.on("hint_mate") and hints.mate_line(_bot_pick(0)):
		return      # UI-F：箱の言葉のひとこと（Ext.mate_say に、ボットの次の手を一度だけ読んで渡す。相方がボットのときだけ）。言ったら、決まり文句は言わない
	var wish := _mate_wish()
	var has_link := false
	for c0 in g.s.seats[1].hand:
		if Cards.has_link(Cards.get_card(String(c0))):
			has_link = true
	var need := maxi(0, wish - int(g.s.seats[1].get("pmana", 0)))      # 相方が自分のマナで払えない分＝共有からほしい数
	if need > int(budget[0]):
		_say("%dゴールド残してくれたら、いいのが出せる。" % need)
	elif has_link:
		_say("先に何か出して。それに合わせる。")
	elif need > 0:
		_say("こっちは%dゴールド使うね。" % need)
	elif wish > 0:
		_say("自分のゴールドで出すね。")
	else:
		_say("今は出せるものがない。ゴールドは全部使って。")


## 手番の頭の帯に出すマナ。自分のマナがある試合は、共有と分けて書く。
func _turn_mana_text(team: int, shared_n: int) -> String:
	var own := int(g.cfg.get("personal_mana", 0))
	if own <= 0:
		return "ゴールド %d" % shared_n
	return "共有ゴールド %d＋%s %d" % [shared_n, "自分" if team == 0 else "各自", own]


## 相方が、マナを全部使えるなら出したい札のコスト（無ければ 0）。
func _mate_wish() -> int:
	var top := 0.0
	var cost := 0
	var base := Bot.evaluate(g, 0)
	for a in Bot.actions(g, 1):
		if String(a.k) != "play":
			continue
		var c = g.clone()
		Bot.apply(c, a)
		var gain := Bot.evaluate(c, 0) - base
		if gain > top + 0.01:
			top = gain
			cost = g.cost_of(1, Cards.get_card(String(a.cid)))
	return cost


func _say(text: String, sec: float = 0.0) -> void:
	if v.is_empty():
		return
	if text == "" and hints != null and hints.say_held():
		return      # UI-F：箱の言葉のひとことは、読める長さのあいだ消さない（時計が切れたら _process が消す）
	if hints != null:
		hints.held = false
	if text != "":
		Tele.ui("say", {"text": text})
	v["say"] = text
	say_t = sec
	lay_hud.queue_redraw()


var _mem_interval_ms := 0
var _mem_next_ms := 0
var _mem_stage := ""
var _mem_hold_swap := false


## --memlog=秒 の計測口。ブラウザの道具だけが任意で場面を送る。
func _memlog() -> void:
	if _is_web() and not online and room.is_empty():
		match _js("window.__memStep?.() || ''"):
			"start":
				if phase == "title":
					_mem_hold_swap = true
					start_build("swap")
			"deck":
				if phase == "build" and bld.phase() == "trade":
					_submit_build({"k": "auto", "seat": c_me}, false)
			"resume":
				_mem_hold_swap = false
				think = 0.0
			"next":
				if phase == "over":
					_rematch()
			"catalog":
				if phase == "over" and not book.on:
					book.open()
			"page":
				if book.on and book.big.art.visible and book.at + 1 < book.ids.size():
					book._go(book.at + 1)
	var stage := phase
	if phase == "build" and is_instance_valid(bld_view):
		stage = "gacha" if bld_view.get("mate") != null and bld_view.mate.lot_on() else String(bld_view._scene())
		if stage == "gacha":
			think = INF      # ガチャが終わるまで、自分の席のパックを開けない（開けると、ガチャがそこで終わる）
		elif _mem_stage == "gacha":
			think = 0.0
		if _mem_hold_swap and bld.phase() == "trade":
			think = INF      # 開封の演出と、山を並べた棚が画面に出てからボットを進める。
	elif phase in ["play", "over"] and not series.is_empty():
		stage += str(int(series.i) + 1)
	if is_instance_valid(book) and book.on:
		stage = "catalog"
	var now := Time.get_ticks_msec()
	if stage == _mem_stage and now < _mem_next_ms:
		return
	_mem_stage = stage
	_mem_next_ms = now + _mem_interval_ms
	print("MEM " + JSON.stringify({
		"ms": now, "stage": stage, "phone": ph != null,
		"texture": int(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED)),
		"video": int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)),
		"static": int(Performance.get_monitor(Performance.MEMORY_STATIC)),
		"ink": InkSheets.bytes, "sheets": InkSheets._sheets.size(),
		"page": int(book.at) + 1 if stage == "catalog" and book.big.art.visible else 0,
		"pages": book.ids.size() if stage == "catalog" else 0,
		"wasm": int(_js("String(window.__memWasm?.() || 0)")),
		"js": int(_js("String(performance.memory?.usedJSHeapSize || 0)")),
	}))


func _process(delta: float) -> void:
	if look == null:
		return
	if _mem_interval_ms > 0:
		_memlog()
	_bgm_follow()
	juke.tick(delta)
	if phase == "code":
		rooms_timer -= delta
		if rooms_timer <= 0.0:
			_refresh_rooms()
	elif phase == "lobby" and online:
		_swap_tick()
	_battle_tick(delta)
	if toast_t > 0.0:
		toast_t -= delta
		(lay_top if lay_ph == null else lay_ph).queue_redraw()
	if say_t > 0.0:
		say_t -= delta
		if say_t <= 0.0:
			_say("")
	if not v.is_empty():
		for t in 2:
			if float(v.shake[t]) > 0.0:
				v.shake[t] = maxf(0.0, float(v.shake[t]) - delta * 3.0)
				lay_hud.queue_redraw()
	if not arrow.is_empty():
		arrow["t"] = float(arrow.get("t", 0.0)) + delta
		lay_top.queue_redraw()
	if aim_king(1):
		lay_hud.queue_redraw()
	if emo_cool > 0.0:
		emo_cool -= delta
	for s in emos.keys():
		emos[s].t = float(emos[s].t) - delta
		if float(emos[s].t) <= 0.0:
			emos.erase(s)
		lay_hud.queue_redraw()
	if _words_hold():
		return      # 「この箱のことば」を出している間は、時計もボットも止める
	# 時間制限（ハースストーンと同じ仕組み：手番ごとに決まった秒数。残り20秒で導火線、燃えつきたら手番が終わる）
	# 割りこみの返答を待つ間は止める（12-17 astra r4 ③：待つ側は何もできないので、相手が考える秒を手番の時計から引かない）
	_concede_tick(delta)
	# 12-22：手番のチームの行動の演出が流れている間は止める（時間制限があるので、演出を見ている秒を引かない）。早送り中も実時間で数える
	if phase == "play" and g != null and not bool(g.s.over) and game_limit > 0 and not instant and not auto_run and not auto_me and not _answer_wait() and not (busy and ev_i <= act_until):
		turn_left -= delta / maxf(1.0, Engine.time_scale)
		if turn_left <= ROPE_SEC:
			if not rope_on:
				rope_on = true
				sfx.play("bell")
			lay_hud.queue_redraw()
		if turn_left <= 0.0 and not busy and (not online or (_is_host() and not (sent_n == act_n and Time.get_ticks_msec() - sent_at < 4000))):
			_submit({"k": "end"}, true)
	if phase == "build" and bld != null and not auto_run:
		_build_tick(delta)
		return
	if phase != "play" or busy or auto_run or g == null or bool(g.s.over):
		return
	if yomi_hint and int(g.s.turn_team) == 0:
		if _yomi_step(0):
			_yomi_of(0).keep()
			_begin_team_turn(true)
		return
	if not sel.is_empty() or charm_view.armed():
		return
	think -= delta * (10.0 if instant else speed)
	if think > 0.0:
		return
	if online:
		var waited := Time.get_ticks_msec() - sent_at
		if net_wait and waited > 4000:
			net_wait = false
			_mark()
		if sent_n == act_n and waited < 4000:
			return
	if online and auto_me and not spectator:
		# 試験用：自分の席を、自分の画面のボットで動かす（人が操作したのと同じ道を通る）
		if int(g.s.turn_team) == 0 and not done[0] and not net_wait and not g.s.has("pend"):      # UI-E（astra r4 ③）：返答待ちは終えずに、割りこみを進める（下の _react_step・板の時間切れ）
			var a0 := Bot.best(g, [0])
			think = 0.2
			net_wait = false
			_submit({"k": "done", "seat": 0} if a0.is_empty() else a0, false)
			net_wait = false
			return
	if online and not _is_host():
		return
	if g.s.has("pend"):
		_react_step(delta)
		return
	react_t = 0.0
	_team_step(int(g.s.turn_team))


## 割りこみの保留（W3）：ボットの席は、少し考える間（LAB）をおいて答えを流す（その席だけの答え。席の小さい順に1つずつ）。
## 人の席は、その人の画面の聞く板（react_view.gd）が答える。時間切れの見送りも板から流す（オンラインでは親が代わりに流せない）。
func _react_step(_delta: float) -> void:
	think = 0.3
	var said: Dictionary = g.s.pend.said
	var seats: Array = said.keys()
	seats.sort()
	for sx in seats:
		if bool(said[sx]) or human[int(sx)] or react_view.waits(int(sx)):
			continue
		if react_view.age() < react_view.bot_wait():
			return
		_submit(react_view.bot_answer(int(sx)), true)
		return


## ボットの席を1手進める（ひとり用は自分の画面、オンラインは親の画面だけがやる）。
## そのチームに、まだ動いている人がいる間：ボットは自分の予算（マナの半分）までで動く。人がみんな終えたら、残りを全部使って手番を終える。
func _team_step(team: int) -> void:
	var bots := 0
	var pend := 0
	for sidx in [team * 2, team * 2 + 1]:
		if human[sidx] or coming_back(_glob(sidx)):
			if not done[sidx]:
				pend += 1
		else:
			bots += 1
	think = 0.55 if bots == 2 else 1.25
	var a := {}
	if bots > 0 and _yomi_on(team):
		var ask := _bot_ask(team)
		var y = _yomi_of(team)
		var at := [g.events.size(), int(g.s.turn_no), ask]
		if not y.busy() or yomi_at.get(team) != at:
			y.begin(g, ask.seats, int(ask.cap), bool(ask.link))
			yomi_at[team] = at.duplicate(true)
			yomi_t0[team] = Time.get_ticks_msec()
		if not _yomi_step(team):
			think = 0.0      # 続きは次のフレーム（絵を止めない）
			return
		a = _hold_atk(team, y.take())
	else:
		a = _bot_pick(team)
	if a.is_empty():
		if pend == 0:
			_submit({"k": "end"}, true)
		return
	_submit(a, true)


## そのチームのボットの席が次に打つ手（打つ手が無ければ {}）。読むだけ（Bot.best は写しで試す）：状態も乱数も変えない。
## 人がまだ動いている間は、予算（マナの半分）の残りまで・「待って」の間は札を出さず攻撃もしない・連携の札は相方が出すまで待つ。
## _team_step と、手番の頭の相方のひとこと（UI-F：ボットの次の手に合わせて言う）が同じこの読みを使う。
func _bot_pick(team: int) -> Dictionary:
	var ask := _bot_ask(team)
	if ask.is_empty():
		return {}
	if _yomi_on(team):
		return _hold_atk(team, _yomi_of(team).look(g, ask.seats, int(ask.cap), bool(ask.link)))
	return _hold_atk(team, Bot.best(g, ask.seats, int(ask.cap), bool(ask.link)))


## 「待って」の間は、人がまだ動いているなら攻撃もしない。
func _hold_atk(team: int, a: Dictionary) -> Dictionary:
	if hold[team] and not a.is_empty() and String(a.k) == "atk" and int(_bot_ask(team).cap) >= 0:
		return {}
	return a


## いまボットに動いてもらう席と条件 {seats, cap（使ってよいマナ。-1＝全部）, link（連携待ち）}。ボットがいなければ {}。
func _bot_ask(team: int) -> Dictionary:
	var bots: Array = []
	var pend := 0
	for sidx in [team * 2, team * 2 + 1]:
		if human[sidx] or coming_back(_glob(sidx)):
			if not done[sidx]:
				pend += 1
		else:
			bots.append(sidx)
	if bots.is_empty():
		return {}
	if pend == 0:
		return {"seats": bots, "cap": -1, "link": false}
	# 自分のマナは相方と取り合わないので、いつでも使ってよい（足さないと、共有 1 の1手番目に何も出さない）
	var own := 0
	for sidx in bots:
		own = maxi(own, int(g.s.seats[sidx].get("pmana", 0)))
	return {"seats": bots, "cap": 0 if hold[team] else maxi(0, int(budget[team]) - int(spent[team])) + own, "link": true}


const YOMI_MS := 8.0         # 1フレームに読む時間
const YOMI_LIMIT := 2500     # 1回に考える時間の上限（ミリ秒）。過ぎたら、そこまでの読みで決める（遅い機械でも待たせない）

## ボットの読み（LAB「ボットの読み」）。top 敵も相方も最強／max 敵だけ最強／fast 早指し／both・foe 手番まるごと（前の形）／now 1手先（いちばん前の形）
func _brain() -> String:
	var v0 := brain_arg if brain_arg != "" else String(Lab.val("bot_brain", "top"))
	return "fast" if v0 == "top" and OS.has_feature("web") else v0      # Web は1つの糸で絵も動かすので、軽いほう


func _yomi_on(team: int) -> bool:
	var v0 := _brain()
	return ["top", "fast", "both"].has(v0) or (["foe", "max"].has(v0) and team == 1)


## 少し読み進める。読み終えたら true
func _yomi_step(team: int) -> bool:
	var y = _yomi_of(team)
	if y.step(YOMI_MS):
		return true
	if y.has_method("rush") and Time.get_ticks_msec() - int(yomi_t0.get(team, 0)) > YOMI_LIMIT:
		y.rush()
		return true
	return false


func _yomi_of(team: int):
	if not yomi.has(team):
		var v0 := _brain()
		var fast = Weights.quick() if v0 == "fast" else null      # 目の無い箱では、手番まるごと読むほう
		yomi[team] = fast if fast != null else (Weights.make() if ["top", "max"].has(v0) else Yomi.new())
	return yomi[team]


## 行動を出す。ひとり用はその場で通す。オンラインは中継へ送り、戻ってきたものを全員が同じ順で通す。
## guarded＝ボットと手番の終わり（同じものが二重に届いたら、あとのほうを落とす）。
func _submit(a: Dictionary, guarded: bool) -> bool:
	if not online:
		return _apply(a, false)
	if net == null or net.status != "open":
		_toast("中継につながっていない")
		return false
	var w := {"k": String(a.k)}
	for key in ["hi", "uid", "on", "what", "n", "down"]:
		if a.has(key):
			w[key] = a[key]
	if a.has("seat"):
		w["seat"] = _glob(int(a.seat))
	if a.has("target"):
		w["target"] = _flip_t(int(a.target))
	if a.has("team"):
		w["team"] = int(a.team) ^ (1 if c_me >= 2 else 0)
	if not guarded and not auto_me:
		net_wait = true
		_mark()
	elif not guarded:
		net_wait = true
	# 送ったものが中継から戻る（＝通った数が進む）までは、同じ場面で次を送らない。4秒戻らなければ送り直す
	sent_n = act_n
	sent_at = Time.get_ticks_msec()
	return net.send({"k": "act", "a": w, "n": act_n if (guarded or auto_me) else -1})


## 行動を1つ通す（どの画面でも同じ順で呼ばれる）。quiet＝記録の読み直し中。
func _apply(a: Dictionary, quiet: bool) -> bool:
	if g == null or bool(g.s.over):
		return false
	var ok := false
	var event_from: int = g.events.size()
	var tele_p := Tele.pre(self, a)
	match String(a.k):
		"play":
			var seat := int(a.seat)
			var hi := int(a.hi)
			var hs: Array = g.s.seats[seat].hand
			if hi < 0 or hi >= hs.size():
				return false
			var c: Dictionary = Cards.get_card(String(hs[hi]))
			var lk: bool = Cards.has_link(c) and g.linked(seat)
			ok = g.play(seat, hi, int(a.get("target", 0)), {"down": true} if bool(a.get("down", false)) else {})
			if ok and not human[seat]:
				_count_payment(seat, "play", event_from)
				if seat == 1 and not quiet:
					if lk:
						_say("合わせた！", 2.4)
					elif not me_done:
						_say("")
			elif ok and seat == 0 and not quiet and hints != null and not bool(g.s.seats[1].played):
				hints.human_played()      # UI-F：人が相方より先に出した：もう合わない約束（「最初の1枚は任せて。」）は消す
		"atk":
			ok = g.attack(int(a.seat), int(a.uid), int(a.get("target", 0)))
		"flip":
			var seat := int(a.seat)
			ok = g.flip(seat, int(a.uid))
			if ok and not human[seat]:
				_count_payment(seat, "flip", event_from)
		"react":
			ok = g.react(int(a.seat), String(a.what), int(a.get("n", 0)), int(a.get("target", 0)))
			react_t = 0.0
		"pass":
			ok = g.pass_react(int(a.seat))
		"charm":
			ok = g.charm(int(a.seat), int(a.get("n", 0)), int(a.get("uid", 0)), int(a.get("target", 0)), int(a.get("hi", -1)))
		"end":
			if g.s.has("pend"):
				return false
			g.end_turn()
			ok = true
			done = [false, false, false, false]
			hold = [false, false]
			spent = [0, 0]
			turn_left = float(game_limit)
			rope_on = false
			if not quiet:
				_cancel_sel()
			if not bool(g.s.over):
				budget[int(g.s.turn_team)] = g.mana() / 2
		"done":
			var seat2 := int(a.seat)
			if Game.team_of(seat2) != int(g.s.turn_team) or done[seat2] or g.s.has("pend"):
				return false      # UI-E（astra r4 ③）：割りこみの返答待ちの間に届いた「終えた」は通さない
			done[seat2] = true
			ok = true
			think = 0.5
			if not quiet:
				if seat2 == 0:
					sfx.play("stamp")
					_cancel_sel()
					if not human[1]:
						_say("あとは任せて。" if _mate_wish() > 0 else "こっちも終わり。", 2.0)
					_layout_hand(0.15)
				elif seat2 == 1 and not (duo != null and duo.on()):
					_say("こっちは終わり。", 2.0)
		"undone":
			var seat3 := int(a.seat)
			if Game.team_of(seat3) != int(g.s.turn_team) or not done[seat3] or g.s.has("pend"):
				return false
			done[seat3] = false
			ok = true
			think = 1.0
			if not quiet:
				if seat3 == 0:
					sfx.play("pick")
					_layout_hand(0.15)
				elif seat3 == 1 and not (duo != null and duo.on()):
					_say("やっぱりまだ動く。", 2.0)
		"concede":
			# 投了（12-22）：いつでも出せる。二人そろうとそのチームの負け（ルールは game.gd の concede）
			ok = g.concede(int(a.seat), bool(a.get("on", true)))
			if ok:
				concede_wait = [0.0, 0.0]
				concede_sure = -100000
				_ui_key = ""
		"hold":
			var tm := int(a.team)
			hold[tm] = bool(a.on)
			ok = true
			think = 1.0
			if tm == 0 and not quiet and not human[1]:
				_say("了解、待つ。" if hold[0] else "じゃあ動くね。", 2.0)
	if ok and not series.is_empty() and bool(g.s.over) and not bool(series.scored):
		_series_score()
	if ok and String(a.k) in ["play", "atk", "flip", "charm"] and a.has("seat") and Game.team_of(int(a.seat)) == int(g.s.turn_team):
		act_until = g.events.size()      # この行動の演出の間は、手番の時計を止める（_process）
	if ok:
		act_n += 1
		if online and String(a.k) != "hold":
			think = minf(think, 0.5 if String(a.k) == "end" else (1.0 if String(a.k) in ["done", "undone"] else 0.9))
	if not quiet:
		if ok and String(a.k) in ["play", "atk", "end", "flip", "react", "pass", "concede", "charm"]:
			_pump()
		_mark()
	Tele.act(self, a, ok, tele_p, quiet)
	return ok


## 札の効果で増減した分を含めず、行動の支払いだけを数える。
func _count_payment(seat: int, kind: String, event_from: int) -> void:
	for i in range(event_from, g.events.size()):
		var e: Dictionary = g.events[i]
		if e.t == kind and int(e.seat) == seat:
			var paid: Dictionary = e.paid
			var team := Game.team_of(seat)
			spent[team] += int(paid.gift) + int(paid.team)      # 自分のマナは予算の外（_bot_ask）
			return


func _end_my_part() -> void:
	if busy and _rush_ok():
		rush_end = true      # 12-22：演出の途中でも受ける。残りを流しきってから通す（_rush_done）
		_rush()
		return
	if phase != "play" or v.is_empty() or int(v.turn_team) != 0 or spectator or auto_me or busy or net_wait:
		return
	if _answer_wait():
		return      # UI-E（astra r4 ③）：割りこみの返答を待つ間は、終えるのも取り消すのも効かない（押す・Space とも）
	var k := "undone" if me_done else "done"
	_submit({"k": k, "seat": 0}, false)
	if duo != null and duo.on() and done[1] != done[0]:
		_submit({"k": k, "seat": 1}, false)      # 二人分をまとめて


# ================================================================ デッキを作る
## 構築を始める（ひとり用もオンラインも）。quiet＝中継の記録を読み直している最中（画面は作らない）。
func _begin_build(sd: int, mode: String, quiet: bool) -> void:
	_clear_table()
	_build_close()
	g = null
	series = {}
	who = [0, 1, 2, 3]
	bld_kind = mode
	bld_seed = sd
	Patterns.apply(game_pattern)
	Cards.color_limit = Build.colors_of(mode, _game_rules())      # 山の色：札の紋を出すか
	bld = Build.make(mode)
	bld.setup(sd, Build.mode_of(mode), _build_over(mode))
	swap_clock = float(bld.secs()) if bld.has_method("secs") else 0.0
	Tele.build_start(self, sd, mode)
	if swap_demo in ["mid", "final", "game1", "game2"] and mode == "swap":
		phase = "build"
		_auto_build()
		return
	phase = "build"
	busy = false
	net_wait = false
	act_n = 0
	sent_n = -1
	think = 1.2
	emos = {}
	emo_open = false
	bclock.start(0.0 if mode == "swap" else _build_min())      # 二番勝負は swap.gd の時計
	if not quiet:
		_build_open()
	_redraw()
	if auto_run and not online:
		_auto_build()


func _build_open() -> void:
	_build_close()
	if bld == null:
		return
	bld_view = SwapView.new() if bld_kind == "swap" else BuildView.new()
	add_child(bld_view)
	move_child(bld_view, lay_top.get_index())
	bld_view.act.connect(_on_build_act)
	bld_view.setup(self, bld, -1 if spectator else c_me)


func _build_close() -> void:
	if bld_view != null and is_instance_valid(bld_view):
		bld_view.queue_free()
	bld_view = null


## 構築の画面が読む：共通の席ごとの名前。
func build_names() -> Array:
	var out: Array = []
	for c in 4:
		out.append(seat_name(_loc(c)))
	return out


## 構築の画面とルールが読む：共通の席ごとに、人が座っているか。
func build_humans() -> Array:
	var out: Array = []
	for c in 4:
		out.append(bool(human[_loc(c)]))
	return out


func _on_build_act(a: Dictionary) -> void:
	if spectator or auto_me:
		return
	# 出せなかった（中継が切れている など）：画面の「返事を待っている」印を外して、押し直せるようにする
	if not _submit_build(a, false) and bld_view != null and is_instance_valid(bld_view) and bld_view.has_method("send_failed"):
		bld_view.send_failed(a)


## 構築の行動を出す（共通の席で書いたもの）。ひとり用はその場で通す。オンラインは中継へ送り、戻ってきたものを全員が同じ順で通す。
## guarded＝ボットの行動（同じものが二重に届いたら、あとのほうを落とす）。
func _submit_build(a: Dictionary, guarded: bool) -> bool:
	if bld == null or g != null:
		return false
	if not online:
		return _apply_build(a, false)
	if net == null or net.status != "open":
		_toast("中継につながっていない")
		return false
	sent_n = act_n
	sent_at = Time.get_ticks_msec()
	return net.send({"k": "act", "a": a, "n": act_n if guarded else -1})


## 構築の行動を1つ通す（どの画面でも同じ順で呼ばれる）。
func _apply_build(a: Dictionary, quiet: bool) -> bool:
	if bld == null:
		return false
	bld.events.clear()
	var tele_p := Tele.build_pre(self, a)
	var ok: bool = bld.apply(a)
	Tele.build_act(self, a, ok, tele_p)
	if ok:
		act_n += 1
		if String(a.k) == "clock" or bld.events.any(func(e): return String(e.get("t", "")) == "phase"):
			swap_clock = float(bld.left())      # 親の時計に合わせる（開封 → 交換で、交換の時計に替わる）
		elif String(a.k) in ["move", "agree", "want"]:
			swap_touch_at = Time.get_ticks_msec()
	if bld_view != null and is_instance_valid(bld_view) and not quiet:
		bld_view.on_action(a, ok, bld.events.duplicate())
	if ok and bld.finished(build_humans()):
		_build_done(quiet)
	return ok


## 4人の山が決まった：その山で試合を始める。
## 試合はその場で始める（少し待ってから始めると、オンラインで、先に始めた人の行動を取りこぼす）。画面のほうは、構築の画面が自分で閉じる。
func _build_done(quiet: bool) -> void:
	Tele.build_end(self)
	var dc: Array = bld.decks()      # 共通の席の順
	var decks: Array = []
	var perm: Array = []
	for l in 4:
		decks.append(dc[_glob(l)])
	for c in 4:
		perm.append(_loc(c))
	if OS.has_environment("NET_LOG") or auto_me:
		print("BUILD ok=true mode=%s acts=%d decks=%s" % [bld_kind, act_n, JSON.stringify(dc).md5_text().substr(0, 8)])
	var sd := bld_seed + 7919
	var swap_cards: Array = bld.cards_now() if bld.has_method("cards_now") else []
	var charms: Array = bld.charms() if bld.has_method("charms") else []
	var old = bld_view
	bld_view = null
	bld = null
	last_decks = decks
	my_deck = bld_kind
	if bld_kind == "round":
		series = {"i": 0, "x": 2 + (bld_seed % 2), "pts": [0, 0, 0, 0], "scored": false, "decks": dc, "results": [], "rank": "wins"}
		_series_begin(quiet)
	elif bld_kind == "swap":
		_swap_done(dc, swap_cards, charms, quiet)
	else:
		_begin_game(sd, decks, perm, quiet)
	if old != null and is_instance_valid(old):
		if quiet or instant:
			old.queue_free()
		else:
			think = 2.6
			old.finish()


# ---- 総当たり3戦：ひとりずつ山を作り、ペアを替えて3戦。順位は勝ち数 → 勝った試合の残りライフの合計。
## 組み合わせ・順位・「1位の条件」は series.gd。series.results に試合ごとの結果 {teams, winner, life}（共通のチームの順）を貯める。
## 順位の決め方は series.rank（"wins" 勝ち数 → 勝った試合の残りライフの合計 → 後の勝ち｜"points" 勝ち点 1・2・3）。
## 12-19 作者：勝ち点は同点が出るので、勝ち数が同じなら残りライフの合計で決める＝"wins" を既定に（勝ち点で同じ点の人は残りライフも必ず同じで、ライフでは割れない）。
const Series = preload("series.gd")


## 人の名前（順位表・席の名前）。
func pname(p: int) -> String:
	if online:
		var x := String(lob.seats[p])
		return ("席%d" % (p + 1)) if x == "" else String(lob.names.get(x, "客")).substr(0, 8)
	return String(["あなた", "ボットA", "ボットB", "ボットC"][p])


func _owner(c: int) -> String:
	return String(lob.seats[int(who[c])])


## 総当たりの、いまの試合を始める。1戦目は向かいどうし（人 0・1 対 2・3）。2戦目は人0が x と、3戦目は残りの一人と組む。
func _series_begin(quiet: bool) -> void:
	var i := int(series.i)
	var tm: Array = Series.pairings_of(String(series.get("type", "round")), int(series.get("x", 2)))[i].teams
	who = [int(tm[0][0]), int(tm[0][1]), int(tm[1][0]), int(tm[1][1])]
	var mep := 0
	if online and not spectator:
		mep = (lob.seats as Array).find(cid)
	c_me = maxi(0, who.find(mep))
	var decks: Array = []
	var perm: Array = []
	for l in 4:
		var p := int(who[_glob(l)])
		decks.append(series.decks[p])
		seat_names[l] = "あなた" if (l == 0 and not spectator) else pname(p)
		if online:
			var o := _owner(_glob(l))
			human[l] = o != "" and lob.on.has(o)
		else:
			human[l] = l == 0 and not auto_me
	for c in 4:
		perm.append(_loc(c))
	series.scored = false
	stand_open = stand_arg
	last_decks = decks
	var two := String(series.get("type", "")) == "two"
	series_head = _two_head(i) if two else {}
	_begin_game(bld_seed + 7919 + i * 31, decks, perm, quiet)
	if two:
		_log("二番勝負 %d戦目　相方：%s" % [i + 1, seat_names[1]])
		over_hint = "R：2戦目へ" if i < 1 else "2戦おわり。順位が決まった"
		if swap_demo == "game%d" % (i + 1):
			auto_me = false      # 撮影：この試合の手札で止める
		elif swap_demo in ["mid", "final", "game2"] and not quiet:
			_swap_demo_game.call_deferred(i)
		return
	_log("総当たり 第%d戦　相方：%s" % [i + 1, seat_names[1]])
	over_hint = ("R：次の試合へ（第%d戦）" % (i + 2)) if i < 2 else "3戦おわり。順位が決まった"


## 決着したとき、試合の結果を series.results に足し、勝ったチームの二人に勝ち点（何戦目か）を入れる。
func _series_score() -> void:
	series.scored = true
	var w := int(g.s.winner)
	# 共通のチームの順で書く（どの画面でも同じ中身になる）。t0＝共通のチーム0が、この画面のどちらのチームか
	var t0 := _loc(0) / 2
	var res: Array = series.get("results", [])
	while res.size() > int(series.i):
		res.pop_back()
	if String(series.get("type", "")) == "two":
		w = Series.two_winner(w, int(g.s.turn_team))      # 二番勝負：同時に倒れたら、その手番を動かしていなかったチームの勝ち（§2）
	res.append({"teams": [[int(who[0]), int(who[1])], [int(who[2]), int(who[3])]], "winner": (w ^ t0) if w >= 0 else -1,
		"life": [maxi(0, int(g.s.teams[t0].life)), maxi(0, int(g.s.teams[1 - t0].life))]})
	series["results"] = res
	if String(series.get("type", "")) == "two":
		if auto_me or OS.has_environment("NET_LOG"):
			var rk: Array = []
			for r in Series.standings_two(res):
				rk.append(int(r.p))
			print("SERIES game=%d rank=%s sg=%d" % [int(series.i) + 1, str(rk), int(g.s.get("series_game", 0))])
		return
	if w < 0:
		return
	for c in 4:
		if _loc(c) / 2 == w:
			series.pts[int(who[c])] = int(series.pts[int(who[c])]) + int(series.i) + 1
	if auto_me or OS.has_environment("NET_LOG"):
		print("SERIES game=%d pts=%s" % [int(series.i) + 1, str(series.pts)])


## 順位表の行 [[順位, 名前, 点, 自分か], …]（Series.standings の順。同じ順位は同じ番号）。
func series_rows() -> Array:
	var mep: int = int(who[c_me])
	var out: Array = []
	for r in Series.standings(series.get("results", []), String(series.get("rank", "wins"))):
		var p := int(r.p)
		out.append([int(r.rank), pname(p) if not (p == mep and not spectator) else "あなた", int(r.pts), p == mep and not spectator])
	return out


# ---- 二番勝負（12-22・設計書 design/formats/niban.md）：交換シールドで山を作り、相方を替えて2戦。順位は 勝ち勝ち＞勝ち負け＞負け勝ち＞負け負け
## 撮影用（--swap_demo）：自分の席を、決まった手順で進める（開ける → おまかせ → 見せ札3枚 → 左の箱に1枚・左の見せ札に「欲しい」→ 右の箱に1枚）。
## 左のボットは「欲しい」の札を箱に出して合意する＝「相手：合意／あなた：まだ」の箱が撮れる。
var _demo_i := 0
var _demo_t := 0
func _swap_demo_step() -> void:
	if bld == null or not bld.has_method("box_ver") or Time.get_ticks_msec() - _demo_t < 400:
		return
	_demo_t = Time.get_ticks_msec()
	var me := 0
	if bld_view != null and bld_view.mate != null and bld_view.mate.lot_on():
		bld_view.mate.gacha_done(false)
	if bld_view != null and bld_view._scene() == "open":
		if bld.packs_left(me) > 0 and _demo_i == 0:
			_demo_i = 1
			_submit_build({"k": "open", "seat": me, "all": true}, false)
		elif not bld_view._rev_quick:      # めくる演出は飛ばす
			bld_view._rev_quick = true
			bld_view.stage.hurry()
		return
	if swap_demo == "pick":
		return      # 開けた所で止める（色を選ぶ前の画面。あとは撮影の側が押す）
	if swap_demo == "show":      # いっぱいに並べた所：見せ札12枚・左の箱9枚・右の箱5枚
		var h9: Array = bld.uids(me, "hand")
		if _demo_i == 1 and h9.size() >= 26:
			_demo_i = 2
			for k in 26:
				var to := {"k": "move", "seat": me, "uid": int(h9[k]), "to": "show" if k < 12 else "box"}
				if k >= 12:
					to["with"] = 1 if k < 21 else 3
				_submit_build(to, false)
		return
	match _demo_i:
		1:
			_submit_build({"k": "auto", "seat": me}, false)
		2, 3, 4:
			var h: Array = bld.uids(me, "hand")
			if h.size() > 3:
				_submit_build({"k": "move", "seat": me, "uid": int(h[h.size() - 1]), "to": "show"}, false)
		5:
			var sh: Array = bld.uids(1, "show")
			if sh.is_empty():
				return
			_submit_build({"k": "want", "seat": me, "uid": int(sh[0]), "on": true}, false)
		6:
			var h2: Array = bld.uids(me, "hand")
			_submit_build({"k": "move", "seat": me, "uid": int(h2[0]), "to": "box", "with": 1}, false)
		7:
			var h3: Array = bld.uids(me, "hand")
			_submit_build({"k": "move", "seat": me, "uid": int(h3[0]), "to": "box", "with": 3}, false)
		_:
			return
	_demo_i += 1


## 撮影用（--swap_demo=mid|final）：試合をボットで最後まで進め、中間発表（mid）か最終順位（final）の板を出す。
func _swap_demo_game(i: int) -> void:
	if g == null or series.is_empty() or int(series.i) != i:
		return
	var guard := 0
	while not bool(g.s.over) and guard < 600:
		Bot.run_turn(g, int(g.s.turn_team))
		guard += 1
	ev_i = g.events.size()
	if not bool(series.scored):
		_series_score()
	_sync()
	phase = "over"
	busy = false
	if swap_demo in ["final", "game2"] and i < _series_last():
		_series_next(false)
		return
	look.OverView._make(self).show_result()


## 連戦の最後の試合の番号（0 始まり。総当たり 2・二番勝負 1）。
func _series_last() -> int:
	return Series.games_of(String(series.get("type", "round"))) - 1


## 次の試合へ（二番勝負で「2戦目の前の組み直し」があれば、先に組み直し）。
func _series_next(quiet: bool) -> void:
	if String(series.get("type", "")) == "two" and int(series.i) == 0 and not bool(series.get("retuned", false)) \
			and int(cur_room_opts().retune_min) > 0:
		series.retuned = true
		_begin_retune(quiet)
		return
	series.i = int(series.i) + 1
	series.votes = {}
	_series_begin(quiet)


## 部屋のつまみ（オンラインは部屋の値、ひとり用は設定の値）。
func cur_room_opts() -> Dictionary:
	if online:
		return RoomOpts.clean(lob_opt("ro", {}))
	return RoomOpts.clean(room_opts)


## 作り方ごとの、山づくりのルールの上書き（デッキ作りの時間・封入のしかた・ボットどうしの交換・束そろえ）。
func _build_over(mode: String) -> Dictionary:
	var o := cur_room_opts()
	var out := {"themed": mode == "taba", "colors": Build.colors_of(mode, _game_rules()), "plus_pct": int(o.plus_pct)}
	if mode == "swap":
		out["pack_mode"] = String(o.pack_mode)
		out["bot_trade"] = true
		out["taba_foil"] = int(o.taba_foil)
		if int(o.trade_cap) >= 0:
			out["trade_max"] = int(o.trade_cap)      # 決めていなければ swap.gd の既定（3枚まで・同数。相方チャームの卓は無制限）
		out["charm"] = Charm.mode_in(game_pattern, o)      # チャーム（charm.gd）
		# 二番勝負は自分の時計（swap.gd）。ほかの作り方の時計は bclock（_build_min）
		out["secs"] = int(build_min_arg * 60.0) if build_min_arg >= 0.0 else RoomOpts.build_secs(o, mode, int(out.charm) > 0)
	return out


## 二番勝負の山が決まった：1戦目へ（組み直しのあとなら 2戦目へ）。cards＝札の今（組み直しに使う）。
func _swap_done(dc: Array, cards: Array, charms: Array, quiet: bool) -> void:
	if String(series.get("type", "")) == "two":
		series.decks = dc
		series.cards = cards
		series.charms = charms
		series.i = 1
		series.votes = {}
		_series_begin(quiet)
		return
	series = {"type": "two", "i": 0, "x": 0, "pts": [0, 0, 0, 0], "scored": false, "decks": dc, "cards": cards, "charms": charms, "results": [], "rank": "two", "votes": {}}
	_series_begin(quiet)


## 2戦目の前の組み直し（つまみ「2戦目の前の組み直し」）：自分の札だけで山を組み直す。交換はできない。
func _begin_retune(quiet: bool) -> void:
	_clear_table()
	_build_close()
	g = null
	who = [0, 1, 2, 3]
	var mep := 0
	if online and not spectator:
		mep = maxi(0, (lob.seats as Array).find(cid))
	c_me = mep
	for l in 4:
		var p := _glob(l)
		seat_names[l] = "あなた" if (l == 0 and not spectator) else pname(p)
		if online:
			var o := String(lob.seats[p])
			human[l] = o != "" and lob.on.has(o)
		else:
			human[l] = l == 0 and not auto_me
	var secs := int(cur_room_opts().retune_min) * 60
	Cards.color_limit = Build.colors_of("swap", _game_rules())
	bld = Build.make("swap")
	var over := _build_over("swap")
	if (series.get("charms", []) as Array).size() == 4:
		over["picks"] = series.charms
	bld.setup_retune(bld_seed + 4049, series.get("cards", []), secs, over)
	swap_clock = float(secs)
	phase = "build"
	busy = false
	net_wait = false
	act_n = 0
	sent_n = -1
	think = 1.2
	if not quiet:
		_build_open()
	_redraw()
	if auto_run and not online:
		_auto_build()


## 試合の頭に入れる「いま何戦目か」「前の試合の勝ち負け」（札が読める口。§12）。i＝0 始まりの試合。席はこの画面の席。
func _two_head(i: int) -> Dictionary:
	var prev := {}
	var res: Array = series.get("results", [])
	if i >= 1 and res.size() >= i:
		var w := int(res[i - 1].winner)
		for l in 4:
			prev[l] = w >= 0 and (res[i - 1].teams[w] as Array).has(int(who[_glob(l)]))
	return {"series_game": i + 1, "series_prev": prev}


func _series_head_in() -> void:
	g.s["series_game"] = int(series_head.get("series_game", 0))
	g.s["series_prev"] = (series_head.get("series_prev", {}) as Dictionary).duplicate()
	series_head = {}


## 二番勝負の「2戦目へ」：座っていて、つながっている人が全員押したら true（ボットの席は押した扱い）。
func _two_vote(from: String) -> bool:
	if String(series.get("type", "")) != "two":
		return true
	var votes: Dictionary = series.get("votes", {})
	if (lob.seats as Array).has(from):
		votes[from] = true
	series.votes = votes
	for c in 4:
		var x := String(lob.seats[c])
		if x != "" and lob.on.has(x) and not votes.has(x):
			return false
	return true


## 「2戦目へ」を押した人の数 [押した, 押す人, 自分が押したか]（ひとり用は [0, 0, false]）。
func series_votes() -> Array:
	if not online:
		return [0, 0, false]
	var votes: Dictionary = series.get("votes", {})
	var n := 0
	var m := 0
	for c in 4:
		var x := String(lob.seats[c])
		if x != "" and lob.on.has(x):
			m += 1
			if votes.has(x):
				n += 1
	return [n, m, votes.has(cid)]


## 待ち合わせ・二番勝負の画面が読む：人 p の2戦目の相方（輪の右どなり）。
func two_mate2(p: int) -> int:
	return 3 - p


## ひとりで二番勝負のパックを開けている間（最後のパックをめくり、当たりを見終えるまで）。時計もボットの交換も止めて待つ。
func solo_opening() -> bool:
	if bld_kind != "swap" or online or auto_me or spectator or bld_view == null or not is_instance_valid(bld_view):
		return false
	return bool(build_humans()[c_me]) and (bld.phase() == "open" or String(bld_view._scene()) == "open")


## ボットの席（と、試験用に自分の席）を1手進める。ひとり用は自分の画面、オンラインは親の画面がやる。
func _build_tick(delta: float) -> void:
	# デッキ作りの時計：二番勝負は自分の時計（開封・交換の締め切り・残り。swap.gd）。この画面で減らし、親が時々「残り」を全員へ流す
	if bld_kind == "swap" and int(bld.secs()) > 0 and not bld.timed_up() and not solo_opening():
		swap_clock = maxf(0.0, swap_clock - delta)
		if not online or _is_host():
			var ca: Dictionary = bld.clock_action(c_me, swap_clock)
			if not ca.is_empty() and not (online and sent_n == act_n and Time.get_ticks_msec() - sent_at < 4000):
				_submit_build(ca, true)
	if swap_demo in ["trade", "pick", "show"] and not online:
		_swap_demo_step()
	if bclock.due():
		_build_timeup()
	if bld.phase() != "open" and solo_opening():
		return      # 最後のパックをめくり終えるまで、ボットも交換を始めない
	think -= delta * (10.0 if instant else speed)
	if think > 0.0:
		return
	if online and sent_n == act_n and Time.get_ticks_msec() - sent_at < 4000:
		return
	var hc := build_humans()
	if auto_me and not spectator and bool(hc[c_me]):
		var pa: Dictionary = bld.pilot_action(c_me)
		if not pa.is_empty():
			think = 0.15
			_submit_build(pa, false)
			return
	if online and not _is_host():
		return
	for c in 4:
		hc[c] = bool(hc[c]) or coming_back(c)      # 切れたばかりの人の席は、戻るまで人の席のまま
	for c in 4:
		if bool(hc[c]):
			continue
		var a: Dictionary = bld.bot_action(c, hc)
		if not a.is_empty():
			if String(a.k) == "agree" and bool(a.get("on", false)) and Time.get_ticks_msec() - swap_touch_at < int(Lab.val("swap_bot_wait", 1.0) * 1000.0):
				think = 0.2      # 二番勝負：人が箱を変えてから少しおいて合意する（§8「1秒おく」）
				return
			think = 0.9 if String(a.k) == "pick" else 0.5
			_submit_build(a, true)
			return
	think = 0.3


## 通しの確認（--auto）：構築を画面なしで最後まで進める。山が決まると、そのまま試合の通しへ。
func _auto_build() -> void:
	var hc := build_humans()
	var guard := 0
	while bld != null and g == null and guard < 3000:
		guard += 1
		var moved := false
		for c in 4:
			if bld == null:
				break
			var a: Dictionary = bld.bot_action(c, hc)
			if not a.is_empty() and _apply_build(a, false):
				moved = true
		if not moved:
			break
	if g == null:
		print("AUTO ok=false build stuck mode=%s" % bld_kind)
		get_tree().quit()


# ================================================================ 出来事の再生
func _wait(sec: float) -> void:
	if instant or sec <= 0.0:
		return
	await get_tree().create_timer(D(sec)).timeout


## もうすぐ出る札の絵を、裏で先に読んでおく（出た瞬間に表で読むと、引っかかる）：いま起きた出来事の札と、手番の側の手札。画面には何も出ない。
func _warm_art() -> void:
	if instant or (DisplayServer.get_name() == "headless" and not OS.has_environment("INK_WARM")):
		return
	var ids: Array = []
	for i in range(ev_i, g.events.size()):
		if g.events[i].has("cid"):
			ids.append(ink_of(String(g.events[i].cid)))
	for s in g.s.seats.size():
		if Game.team_of(s) == int(g.s.turn_team):
			for c in g.s.seats[s].hand:
				ids.append(ink_of(String(c)))
	InkSheets.warm(ids)


func _pump() -> void:
	if busy:
		return
	busy = true
	var gen := _gen
	_mark()
	_warm_art()
	while ev_i < g.events.size():
		var e: Dictionary = g.events[ev_i]
		ev_i += 1
		if not instant:
			recent.feed(react_view.mask(e))      # 直前の数手の欄（だれが・何を・だれに）。UI-E：敵の罠・伏せ札の正体は隠す
		await _show(e)
		if gen != _gen:
			return
		if rush_until >= 0 and ev_i >= rush_until:
			_rush_stop()      # 早送りは、入力が来たときにあった出来事まで（そのあとの自分の行動の演出は、ふつうの速さで）
	stage.pump_end()
	busy = false
	_rush_stop()
	_sync()
	_rush_done()
	if phase == "over":
		lay_over.queue_redraw()


## 字の知らせ（総当たりの何戦目か、など）。直前の数手の欄に、字だけの行で出る。
func _log(text: String) -> void:
	var l: Array = v.log
	l.append(text)
	while l.size() > 8:
		l.pop_front()
	if recent != null and not instant:
		recent.note(text)
	lay_hud.queue_redraw()


func _cname(cid: String) -> String:
	return String(Cards.get_card(cid).get("name", cid))


func _show(e: Dictionary) -> void:
	if book != null:
		book.feed(e)       # 見届け帳：見た札を付ける
	look.over_feed(e)      # 試合のあとの画面（UI-D・over_view.gd）：決着の出来事で、再生のあとに開く用意
	if charm_view != null and await charm_view.feed(e): return      # チャーム：使った・切り替わった・出した駒に力が乗った
	if night != null and String(e.t) not in ["ask", "pass", "resume"]:
		if await blood.feed(e): return      # 血盟：血を払う・誓いが立つ・立ち上がる・半分
		if await star.feed(e): return       # 凶星：めくった札
		if await tide.feed(e): return       # 満潮：上がる・沈む・飲みこむ・波・引き潮
		if await mitori.feed(e): return     # 看取られた太陽：石になる・白む・目配せ・数え唄
		if await night.feed(e): return      # 五夜の箱：王冠・騎乗・捧げる・さいころなど（night_view.gd）
	if await react_view.feed(e): return      # UI-E：割りこみ（問い・横取り・罠・伏せ・覗き）は react_view.gd が見せた（true＝卓は描かない）
	match String(e.t):
		"turn":
			v.turn_team = int(e.team)
			v.mana = int(e.mana)
			v.mana_max[int(e.team)] = int(e.mana)
			v.turns = int(v.turns) + (1 if int(e.team) == int(g.s.first) else 0)
			v_turn = me if int(e.team) == 0 else -1
			stage.settle(0.14)
			stage.src = {}
			for uid in units:
				var a = units[uid]
				if not is_instance_valid(a):
					continue
				var gu: Dictionary = g.find_unit(int(uid))
				if int(a.get_meta("team")) == int(e.team):
					a.pub["sick"] = bool(gu.get("sick", false))     # 眠っている駒は、まだ動けない
					a.pub["asleep"] = bool(a.pub.get("asleep", false)) and bool(a.pub.sick)
				else:
					a.pub["asleep"] = int(gu.get("sleep", 0)) > 0
				a.queue_redraw()
			_begin_team_turn()
			ready_wave = int(e.team) == 0      # 自分たちの番の頭：緑の印が順に点く
			_mark()
			mark_trigs_hand()
			_layout_hand(0.15)
			if not instant:
				look.fx_banner("あなたたちの手番" if int(e.team) == 0 else "敵チームの手番", _turn_mana_text(int(e.team), int(e.mana)), look.C_ALLY if int(e.team) == 0 else look.C_FOE)
				sfx.play("turn")
			await _wait(1.0)
		"draw":
			var seat := int(e.seat)
			v.deck_n[seat] = maxi(0, int(v.deck_n[seat]) - 1)
			v.hand_n[seat] = int(v.hand_n[seat]) + 1
			if seat == me:
				hand.append(_make_my_hand(String(e.cid), mana_rect().get_center()))
				_mark_trigs(hand.back(), true)      # 引いた札にも、条件の札をすぐ付ける
				_layout_hand(0.25)
				sfx.play("draw")
				await _wait(0.22)
			lay_hud.queue_redraw()
		"burn":
			_toast("手札がいっぱいで、%sの札が1枚流れた" % seat_name(int(e.seat)))
		"swaphands":
			await _show_swaphands(int(e.seat))
		"play":
			await stage.play(e)
		"summon":
			await stage.summon(e)
		"link":
			await stage.link(e)
		"kwfx":
			hints.gift_fly(e)      # UI-F：差し入れが味方の席に届いた：出どころから、受け取った席のマナへ粒
			await stage.kwfx(e)
		"attack":
			await stage.attack(e)
		"dmg":
			await stage.dmg(e)
		"pay", "halve", "oath_rise":
			v.life[int(e.team)] = int(e.life)
			if String(e.t) == "oath_rise":
				stage.king_out[int(e.team)] = false
			lay_hud.queue_redraw()
		"face":
			await stage.face(e)
		"heal":
			await stage.heal(e)
		"buff":
			await stage.buff(e)
		"kw":
			await stage.kw_gain(e)
		"ready":
			await stage.ready(e)
		"die":
			await stage.die(e)
		"trigger":
			await stage.trigger(e)
		"mana":
			await stage.mana(e)
		"bounce":
			await stage.bounce(e)
		"sleep":
			await stage.sleep(e)
		"steal":
			await stage.steal(e)
		"refund":
			stage.refund(e)
		"flip":
			await stage.flip(e)
		"reveal":
			stage.reveal(e)
		"trap_set":
			_toast("%sが罠を伏せた" % seat_name(int(e.get("seat", 0))))
		"trap":
			_toast("%sの罠：%s" % [seat_name(int(e.get("seat", 0))), _cname(String(e.get("cid", "")))])
		"fizzle":
			hints.fizzle(e)      # UI-F：起きなかった効果を、出どころ（いま出た駒・呪文）の上に「場がいっぱい」
			await _wait(0.35)
		"end":
			stage.settle(0.14)
			await _wait(0.15)
		"concede":
			_concede_show(e)
		"over":
			stage.settle(0.14)
			v.over = true
			v.winner = int(e.winner)
			if String(e.get("why", "")) == "concede":
				_log("%sが投了した" % ("あなたたち" if int(e.winner) == 1 else "敵チーム"))
				if not instant:
					look.fx_banner("投了", "あなたたちの勝ち" if int(e.winner) == 0 else "敵チームの勝ち", look.C_ALLY if int(e.winner) == 0 else look.C_FOE)
			sfx.play("glory" if int(e.winner) == 0 else "out")
			# とどめ（stage._final 約2秒）のあとの余韻は、結果の画面の over_wait（既定1秒・LAB）に一本化。ここでは待たない（astra r2 ⑤）


func _toast(text: String) -> void:
	toast = text
	toast_t = 2.4
	lay_top.queue_redraw()


## 手札交換：交換の時点の枚数を映し、当事者だけ新しい自分の手札を並べる。
func _show_swaphands(seat: int) -> void:
	var mate := Game.mate_of(seat)
	var from_n := int(v.hand_n[seat])
	var mate_n := int(v.hand_n[mate])
	v.hand_n[seat] = mate_n
	v.hand_n[mate] = from_n
	var dur := 0.6
	if seat == me or mate == me:
		var other := mate if seat == me else seat
		var from := seat_spot(other)
		var swaps: Dictionary = g.tmp.get("hand_swaps", {})
		var next: Array = swaps.get(ev_i - 1, g.s.seats[me].hand)
		swaps.erase(ev_i - 1)
		_cancel_sel()
		if hand.has(press.get("actor")):
			press = {}
		if holder != null and (hand.has(holder.main.src) or hand.has(holder.mate.src)):
			holder._clear()
		hover = null
		for i in hand.size():
			var a = hand[i]
			if instant:
				a.queue_free()
			else:
				a.set_open(false)
				a.set_hl("")
				a.set_tilt(Vector2.ZERO)
				a.go(from + Vector2(i * 7.0 - 24.0, -22.0), 0.1, 0.27, dur, Tween.TRANS_CUBIC, Tween.EASE_IN_OUT)
				hand_flights.append(a)
		hand.clear()
		for i in next.size():
			hand.append(_make_my_hand(String(next[i]), from + Vector2(i * 7.0 - 24.0, 22.0)))
		mark_trigs_hand()
		_layout_hand(dur)
	elif not instant:
		for side in [seat, mate]:
			var n := from_n if side == seat else mate_n
			var from := seat_spot(side)
			var to := seat_spot(Game.mate_of(side))
			for i in n:
				var off := Vector2((i - (n - 1) * 0.5) * 7.0, -28.0 if side == seat else 28.0)
				var a = _make_hand("", from + off)
				a.set_w(54.0)
				a.set_face_down(true)
				a.z_index = i
				a.go(to + off, 0.0, 1.0, dur, Tween.TRANS_CUBIC, Tween.EASE_IN_OUT)
				hand_flights.append(a)
	lay_hud.queue_redraw()
	if not instant:
		sfx.play("slide")
		sfx.play("draw")
	var gen := _gen
	await _wait(dur)
	if gen != _gen:
		return
	for a in hand_flights:
		a.queue_free()
	hand_flights.clear()


# ================================================================ 操作
func _unhandled_input(ev: InputEvent) -> void:
	if ph != null:
		ph.feed(ev)      # 指の操作（拡大している画面では、場所を直してから route へ）
	else:
		route(ev)


func route(ev: InputEvent) -> void:
	if throne!=null:
		throne.input_event(ev)
		return
	if (lab_view != null and lab_view.input(ev)) or (book != null and book.input(ev)) or (menu != null and menu.input(ev)) or (home != null and home.input(ev)) or (shelf != null and shelf.input(ev)):
		return      # LAB・パターン選び・「この箱のことば」が、その操作を使った
	if ev is InputEventKey and ev.pressed and not ev.echo:
		var k: int = ev.keycode
		var u: int = ev.unicode
		if u >= 0xFF10 and u <= 0xFF19:          # 全角の数字
			k = KEY_0 + (u - 0xFF10)
		elif k == KEY_NONE or k == KEY_UNKNOWN:  # 日本語入力の途中などで文字が分からないときは、キーの場所で読む
			k = ev.physical_keycode
		_key(k)
	elif ev is InputEventMouseMotion:
		_mouse = ev.position
		if holder != null:
			holder.move(_mouse if ph == null else ph.lifted(_mouse))
		_move()
	elif ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		_mouse = ev.position
		_lmb = ev.pressed
		if ev.pressed:
			_down()
		else:
			_up()
	elif ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_RIGHT and ev.pressed:
		if phase == "build" and bld_view != null and is_instance_valid(bld_view):
			bld_view.key(KEY_ESCAPE)
		elif phase == "play" and holder != null and holder.right(true, ev.position):
			_mouse = ev.position      # 手札の上の右ボタン＝シャカパチ
		else:
			_cancel_sel()
	elif ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_RIGHT:
		if holder != null:
			holder.right(false, ev.position)
	elif ev is InputEventMouseButton and ev.pressed and (ev.button_index == MOUSE_BUTTON_WHEEL_UP or ev.button_index == MOUSE_BUTTON_WHEEL_DOWN):
		if phase == "build" and bld_view != null and is_instance_valid(bld_view):
			bld_view.wheel(ev.position, -1.0 if ev.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0)


func _key(k: int) -> void:
	if phase == "tut":
		match k:
			KEY_LEFT, KEY_BACKSPACE:
				tut_i = maxi(0, tut_i - 1)
			KEY_ESCAPE:
				_tut_close()
			_:
				if k in [KEY_RIGHT, KEY_SPACE, KEY_ENTER, KEY_KP_ENTER]:
					tut_i += 1
					if tut_i >= tut_list().size():
						_tut_close()
		_redraw()
		return
	if phase == "code" or phase == "lobby":
		_key_net(k)
		return
	if phase == "build" and bld_view != null and is_instance_valid(bld_view) and bld_view.key(k):
		return
	if phase == "title" and home != null and home.key(k):
		return
	if phase == "title" and menu != null and menu.key(k):
		return      # 題の画面：上下＝パターン、左右・D＝作り方、数字＝山、Enter＝はじめる
	match k:
		KEY_H:
			if phase == "title":
				if build_mode=="throne":
					start_build("throne")
					throne.panel="help"
				else: _tut_open()
		KEY_Y:
			# オンライン：待ち合わせへ戻る（デッキ作りの途中なら、全員のぶんをやめるので二度押し）
			if online and not spectator and net != null and net.status == "open":
				if phase == "over":
					net.send({"k": "again"})
				elif phase == "build":
					if Time.get_ticks_msec() - _abort_at < 3000:
						net.send({"k": "again"})
					else:
						_abort_at = Time.get_ticks_msec()
						_toast("もう一度押すと、全員のデッキ作りをやめて待ち合わせへ戻る")
		KEY_O:
			if phase == "title":
				_open_directory()
		KEY_SPACE:
			_end_my_part()
		KEY_ESCAPE:
			if grave.open:
				grave.shut()
			else:
				_cancel_sel()
		KEY_TAB:
			if duo != null:
				duo.swap()
		KEY_R:
			if online:
				if phase == "over" and not spectator:
					net.send({"k": "again", "keep": true, "seed": randi() % 1000000 + 1})
			elif phase == "play" or phase == "over":
				_rematch()
		KEY_T:
			if online:
				_net_leave()
			_clear_table()      # 前の試合の手札・駒を片づける（題の画面の下に残って透けないように）
			_build_close()
			bld = null
			phase = "title"
			title_enter()      # 前の試合の山を捨てる（次はパターンを選び直してから）
			_redraw()
		KEY_M:
			muted = not muted
			sfx.on = not muted
			_music_sync()
			_toast("消音" if muted else "音あり")
			_redraw()
		KEY_B:
			_key_bgm()
			_redraw()
		KEY_G:
			if phase == "title":
				Lab.set_val("turn_limit", str(LIMITS[(LIMITS.find(turn_limit) + 1) % LIMITS.size()]))
				_lab_apply("turn_limit")
		KEY_E:
			if phase == "play" and not spectator:
				emo_open = not emo_open
				_redraw()
		KEY_F1, KEY_F2, KEY_F3, KEY_F4, KEY_F5, KEY_F6, KEY_F7, KEY_F8:
			_emote(k - KEY_F1)
		KEY_A:
			# A・L・−＋ は LAB の項目と同じ値（LAB の画面からも変えられる）
			Lab.set_val("art_live", not art_live)
			_lab_apply("art_live")
			_toast("LAB：札の絵を動かす" if art_live else "LAB：札の絵は止め絵")
		KEY_L:
			if online:
				_toast("オンラインでは切り替えられない")
				return
			Lab.set_val("shared_units", not shared)
			_lab_apply("shared_units")
			_toast("LAB：相方の駒も動かせる" if shared else "LAB：駒は出した人が動かす")
		KEY_MINUS:
			_speed_step(-1)
		KEY_EQUAL, KEY_PLUS, KEY_SEMICOLON:
			_speed_step(1)


func _set_build_mode(m: String) -> void:
	build_want = ""
	if not BUILDS.has(m) or m == build_mode:
		return
	build_mode = m
	throne_last = false
	_cfg_set("opt", "build", m)
	sfx.play("pick")
	_redraw()


func _key_bgm() -> void:
	Lab.set_val("bgm", not bgm_on)
	_lab_apply("bgm")
	_toast("BGM あり" if bgm_on else "BGM なし")


func limit_text(n: int) -> String:
	return "時間制限：なし" if n <= 0 else ("時間制限：%d秒" % n) + ("（ハースストーンと同じ）" if n == 75 else "")


## エモートを出す（オンラインは中継へ。ひとり用はその場で）。
func _emote(i: int) -> void:
	emo_open = false
	_redraw()
	if phase != "play" or spectator or emo_cool > 0.0 or i < 0 or i >= EMOTES.size():
		return
	emo_cool = 2.0
	Tele.ui("emote", {"i": i, "text": EMOTES[i]})
	if online:
		if net != null and net.status == "open":
			net.send({"k": "emo", "i": i})
		return
	_emo_show(0, i)
	if i == 0:
		var gen := _gen
		for s in [1, 2, 3]:
			await get_tree().create_timer(0.5 + s * 0.35).timeout
			if gen != _gen:
				return
			_emo_show(s, 0)


func _emo_show(seat: int, i: int) -> void:
	if i < 0 or i >= EMOTES.size() or seat < 0 or seat > 3:
		return
	emos[seat] = {"text": EMOTES[i], "t": 3.2}
	sfx.play("pick")
	lay_hud.queue_redraw()


func _cfg_set(sec: String, key: String, val) -> void:
	var cf := ConfigFile.new()
	cf.load(cfg_path)
	cf.set_value(sec, key, val)
	cf.save(cfg_path)


func tut_list() -> Array:
	return TUT if ph == null else ph.TUT


func _tut_open() -> void:
	for nm in ["board", "play"] if ph == null else ["ph_board", "ph_play"]:
		if tut_tex.get(nm) == null:
			tut_tex[nm] = _tut_load(nm)
	tut_i = 0
	phase = "tut"
	Tele.ui("tut")
	_redraw()


## 説明の絵。取りこみ（.import）を通していないので load() では読めない（12-19 まで黒い画面に枠だけだった）。
## PNG をそのまま読む：ソースから起動するデスクトップ版も、include_filter で生のまま入れる Web 版も同じ道。
func _tut_load(nm: String) -> Texture2D:
	var path := "res://art/tutorial/%s.%s" % [nm, "png" if ph == null else "webp"]
	var img := Image.load_from_file(path)
	if img == null or img.is_empty():
		push_warning("説明の絵が読めない: " + path)
		return null
	return ImageTexture.create_from_image(img)


func _tut_close() -> void:
	_cfg_set("tut", "seen", true)
	phase = "title"
	_redraw()


# ================================================================ パターン・LAB・「この箱のことば」（画面は menu_view.gd・lab_view.gd。ここは呼び出しと配線だけ）
static func look_frames() -> Dictionary:
	return {"def": Look2.FRAME_DEF, "ids": Look2.FRAME_IDS, "names": Look2.FRAME_NAMES}


## 起動のとき1回：LAB の項目を登録し、前の版の保存を引き継ぎ、最後に選んだパターン・作り方・山を読む。
## direct＝引数で試合をじかに始める（保存したパターンに左右されず、--pattern が無ければ最初のパターン）。
func _menu_boot(direct: bool) -> void:
	if cfg_path != Lab.CFG_PATH:
		Lab.use_file(cfg_path)
	var cf := ConfigFile.new()
	cf.load(cfg_path)
	Holder.reg()
	MitoriView.reg()
	BloodView.reg()
	TideView.reg()
	StarView.reg()
	BookView.reg()
	ShelfView.reg()
	HomeView.reg()
	Lab.reg_bool("art_live", "札の絵を動かす", false, "演出")
	Lab.reg_bool("art_touch", "触れて大きく見ている札は、絵を動かす（血盟）", true, "演出")
	Lab.reg_pick("ui_tone", "画面の調子", Tone.DEF, Tone.IDS, "見た目", Tone.NAMES)
	Lab.reg_pick("small_text", "1080 より低い窓の字", "soft", ["soft", "hard"], "見た目", ["なめらか（線が欠けない）", "縁を立てたまま（前の形）"])
	Lab.reg_pick("mana_col", "ゴールドの色", Look2.MANA_IDS[0], Look2.MANA_IDS, "見た目", Look2.MANA_NAMES)
	Lab.reg_pick("unit_power", "場の能力の見せ方", Look2.Power.DEF, Look2.Power.IDS, "見た目", Look2.Power.NAMES)
	Lab.reg_pick("card_frame", "札の枠", look_frames().def, look_frames().ids, "札", look_frames().names)
	Lab.reg_pick("card_name_at", "カード名の位置", "mid", ["top", "mid", "low"], "札", ["絵の上", "絵の下", "効果の下"])
	Lab.reg_pick("card_stat_at", "攻撃力と体力の場所", "art", ["card", "art"], "札", ["札の下の角", "絵の下の角"])
	Lab.reg_pick("card_body_size", "効果の字", "20", ["16", "20", "24"], "札", ["小", "中", "大"])
	Lab.reg_pick("hand_face", "対戦の手札の札", "text", ["text", "art"], "札", ["効果の文まで読める", "絵を大きく（前の形）"])
	Lab.reg_pick("card_flavor_at", "札の文（フレーバー）", "hover", ["hover", "card", "off"], "札", ["触れたときだけ、横に出す", "札の下に書く", "出さない"])
	Lab.reg_bool("card_tiers", "希少度で枠を変える（血盟）", true, "札")
	Lab.reg_pick("card_blood", "血を払う数（血盟）", "num", ["num", "drops"], "札", ["大きなしずくに数字", "払う数だけの小さなしずく"])
	Lab.reg_bool("act_out", "クリックの演技で、枠の手前へ飛び出す", true, "札")
	Lab.reg_bool("card_pop", "★の主役が枠の上へ出る（血盟）", false, "札")
	Lab.reg_pick("fx_break", "倒れた駒の割れ方", "art", ["art", "tiles"], "演出", ["その札の絵が割れる", "四角のかけら（前の形）"])
	Lab.reg_pick("fx_turn", "手番の知らせ", "plate", ["plate", "band"], "演出", ["枠の板が落ちてくる", "横いっぱいの帯（前の形）"])
	Lab.reg_bool("gate", "場面の切りかわりの扉", true, "演出")
	Lab.reg("fx_speed", "演出の速さ", 1.0, 0.5, 2.0, 0.1, "演出", "×")
	Lab.reg_pick("turn_limit", "時間制限（ひとり用）", "75", ["0", "45", "75", "120"], "対戦", ["なし", "45秒", "75秒", "120秒"])
	Lab.reg_pick("bot_brain", "ボットの読み", "top", ["top", "max", "fast", "both", "foe", "now"], "対戦", ["最強（敵も相方も）", "敵だけ最強", "早指し（軽い・敵も相方も）", "手番まるごと（前の形）", "敵だけ手番まるごと（前の形）", "1手先（いちばん前の形）"])
	DuoView.reg()
	Lab.reg_bool("shared_units", "相方の駒も動かせる（ひとり用）", false, "対戦")
	Lab.reg_bool("bgm", "BGM", true, "音")
	var bgm_ids: Array = [Jukebox.MIX]
	var bgm_names: Array = [Jukebox.MIX_NAME]
	for st in _bgm_list():
		bgm_ids.append(String(st.id))
		bgm_names.append(String(st.title))
	if not bgm_ids.is_empty():
		Lab.reg_pick("bgm_set", "BGM の曲", String(bgm_ids[0]), bgm_ids, "音", bgm_names)
	Lab.reg_bool("bgm_box", "箱に専用の曲があれば、それだけを流す", false, "音")
	Lab.reg_bool("bgm_skip_bad", "おまかせで、Bad を付けた曲は流さない", true, "音")
	Lab.reg("bgm_db", "BGM の大きさ", 0.0, -12.0, 6.0, 1.0, "音", "dB")
	Lab.reg_bool("show_wip", "作りかけのパターンも出す", false, "パターン")
	Lab.reg_bool("words_card", "始める前に「この箱のことば」を出す（ひとり用）", true, "パターン")
	# 前の版の保存（[lab] art_live・[opt] bgm・[opt] limit）を1回だけ引き継ぐ。画面のない起動（試験・自動の対戦）では、本番の設定に書かない
	if not bool(cf.get_value("lab_meta", "moved", false)) and (DisplayServer.get_name() != "headless" or cfg_path != Lab.CFG_PATH):
		if bool(cf.get_value("lab", "art_live", false)):
			Lab.set_val("art_live", true)
		if not bool(cf.get_value("opt", "bgm", true)):
			Lab.set_val("bgm", false)
		if LIMITS.has(int(cf.get_value("opt", "limit", 75))):
			Lab.set_val("turn_limit", str(int(cf.get_value("opt", "limit", 75))))
		_cfg_set("lab_meta", "moved", true)
	# 引数（--artlive・--shared・--speed・--limit）は、その起動だけ LAB の値より先。自動の対戦は、保存した「相方の駒も動かせる」に左右されない
	var a_live := art_live
	var a_shared := shared
	var a_speed := speed
	_lab_apply("")
	art_live = art_live or a_live
	shared = (shared and not auto_run) or a_shared
	if not is_equal_approx(a_speed, 1.0):
		speed = a_speed
	if limit_arg >= 0:
		turn_limit = limit_arg
	build_mode = String(cf.get_value("opt", "build", "preset"))
	if build_arg in BUILDS:
		build_mode = build_arg
	if not BUILDS.has(build_mode):
		build_mode = "preset"
	pattern = String(cf.get_value("opt", "pattern", ""))
	if Patterns.has(pattern_arg):
		pattern = pattern_arg
	elif not direct and Patterns.RENAMED.has(pattern):
		pattern = String(Patterns.RENAMED[pattern])
	elif direct or not Patterns.has(pattern):
		pattern = Patterns.default_id()
	# 新しい版を初めて開いたとき（1回だけ）：前から遊んでいる人には、新しい箱と遊び方を選んでおく（Patterns.new_pick）。
	# 引数で決めた起動・じかに始める起動・自動の対戦・画面のない起動では触らない（試験と撮影を変えない）。
	if not direct and pattern_arg == "" and build_arg == "" and not auto_run and DisplayServer.get_name() != "headless":
		var seen := String(cf.get_value("opt", "new_seen", ""))
		if seen != Patterns.NEW_VER:
			var pick: Dictionary = Patterns.new_pick(seen, cf.has_section_key("opt", "pattern") or bool(cf.get_value("tut", "seen", false)))
			if not pick.is_empty():
				pattern = String(pick.pattern)
				build_mode = String(pick.build)
				_cfg_set("opt", "pattern", pattern)
				_cfg_set("opt", "build", build_mode)
			_cfg_set("opt", "new_seen", Patterns.NEW_VER)
	deck_pick = String(cf.get_value("opt", "deck", ""))
	room_opts = RoomOpts.clean(cf.get_value("opt", "room_opts", {}))      # 部屋のつまみ（ひとり用）
	game_pattern = pattern
	Patterns.apply(pattern)
	if build_mode != "throne" and not Patterns.builds_of(pattern).has(build_mode):
		build_mode = String(Patterns.builds_of(pattern)[0])


## 重ねる画面のノードを作る（_ready の終わりのほう。ほかの層より後に足す＝上に描く）。
func _menu_nodes() -> void:
	home = HomeView.new()
	add_child(home)
	home.setup(self)
	shelf = ShelfView.new()
	add_child(shelf)
	shelf.setup(self)
	menu = MenuView.new()
	add_child(menu)
	menu.setup(self)
	book = BookView.new()
	add_child(book)
	book.setup(self)
	lab_view = LabView.new()
	add_child(lab_view)
	lab_view.setup(self)
	lab_view.changed.connect(_lab_apply)


## 触れて大きく見ている札（開いた手札・見本の札）の絵を動かすか。並んでいる札は止まったままで、
## 動く絵を前提に彫った箱（FLAGS の touch_loop）は、触れたときに動く。
func art_touch() -> bool:
	return art_live or (Cards.flag("touch_loop") and bool(Lab.val("art_touch", true)))


## LAB の値を、卓の持ち物へ写す（id が "" なら全部）。LAB の画面とキー（A・L・−＋・G・B）の両方から来る。
func _lab_apply(id: String = "") -> void:
	if id != "" and not _booting:
		Tele.ui("lab", {"id": id, "v": Lab.val(id)})
	if id == "" or id == "art_live" or id == "art_touch":
		art_live = bool(Lab.val("art_live", false))
		for h in hand:
			if is_instance_valid(h):
				h.set_art_play(art_touch() and h == hover)
		if inspect != null and inspect.visible:
			inspect.set_art_play(art_touch())
	if id == "" or id == "small_text":
		_text_edge()
	if id == "ui_tone" and look != null:
		look.set_tone(String(Lab.val("ui_tone", Tone.DEF)))
	if id == "" or id == "ui_tone" or id == "unit_power" or id == "mana_col" or id.begins_with("card_"):      # 札の枠・名前の位置・数字の場所・字：出ている札を全部その場で描き直す
		for n in find_children("*", "", true, false):
			if n is CardActor:
				n.redraw()
			elif n is CanvasItem:
				n.queue_redraw()
	if id == "" or id == "act_out":
		CardActor.InkArt.front_ok = bool(Lab.val("act_out", true))
	if id == "" or id == "shared_units":
		shared = bool(Lab.val("shared_units", false))
		if not _booting and not online and g != null and phase == "play":
			g.cfg = g.cfg.duplicate()
			g.cfg["shared_units"] = bool(_game_rules().get("shared_units", false))      # パターンの決まりが入なら、入のまま
	if id == "mate_ctl" and duo != null:
		duo.apply()
	if id == "" or id == "fx_speed":
		speed = float(Lab.val("fx_speed", 1.0))
	if id == "" or id == "turn_limit":
		turn_limit = int(String(Lab.val("turn_limit", "75")))
		if not _booting and not online and phase == "play":
			game_limit = 0 if duo != null and duo.on() else turn_limit       # ひとり用は、その場で効く（いまの手番の時計は巻き直す）
			turn_left = float(game_limit)
			rope_on = false
	if id == "" or id == "bgm":
		bgm_on = bool(Lab.val("bgm", true))
		if music != null:
			_music_sync()
	if id == "bgm_set" and not _booting and bool(Lab.val("bgm_box", false)) and _bgm_pick() != String(Lab.val("bgm_set", "")):
		Lab.set_val("bgm_box", false)      # 手で曲を選んだら、箱に専用の曲より優先する
	if (id == "" or id == "bgm_set" or id == "bgm_box") and music != null:
		_bgm_load(_bgm_pick())
		if id != "" and not _booting:
			var st := _bgm_set(_bgm_id)
			if not st.is_empty():
				_toast("BGM：" + String(st.title))
			elif _bgm_id == Jukebox.MIX:
				_toast("BGM：おまかせ")
	if id == "" or id == "bgm_db":
		_bgm_vol()
	if (id == "" or id == "show_wip") and menu != null:
		menu.refresh()
	if _booting:
		return
	if g != null and phase == "play" and not bool(g.s.over):
		_mark()
	_ui_key = ""
	_redraw()


## LAB を開く（題の画面の「LAB」と、「この箱のことば」の札から。対戦画面のメニューからも、これを呼べばよい）。
func lab_open() -> void:
	if lab_view != null:
		lab_view.open()


## LAB のコピーと .txt の頭の行：ゲーム名・版・いまのパターン（名前や端末の場所は入れない）。
func lab_head() -> Array:
	var id := pattern
	if phase in ["play", "build", "over"]:
		id = game_pattern
	elif phase == "lobby":
		id = String(lob.get("pattern", pattern))
	return ["レガリオン 2vs2　ver%s（%s）" % [Version.VERSION, Version.DATE], "いまのパターン：%s [%s]" % [Patterns.name_of(id), id]]


var build_want := ""       # 選べない箱を通ったせいで替わった、前の遊び方（選べる箱へ来たら戻す）


## 題の画面：パターンを選ぶ（設定に残す。選べない作り方になったら、出来るものへ直す）。
func set_pattern(id: String) -> void:
	if not Patterns.has(id) or id == pattern:
		return
	throne_last = false
	if String(Patterns.get_def(id).pool) != String(Patterns.get_def(pattern).pool):
		# 箱が替わった：前の箱で選んでいた山・作った山は捨てる（前の箱の山のまま始まらない。12-17 astra-lead r1）
		_drop_decks()
		deck_pick = ""
		_cfg_set("opt", "deck", "")
	pattern = id
	_cfg_set("opt", "pattern", id)
	var can: Array = Patterns.builds_of(id)
	var now := build_mode
	if not can.has(build_mode):
		if build_want == "":
			build_want = build_mode
		build_mode = String(can[0])
	elif build_want != "" and can.has(build_want):
		build_mode = build_want
		build_want = ""
	if build_mode != now:
		_cfg_set("opt", "build", build_mode)
	if menu != null:
		menu.refresh()
	_ui_key = ""
	_redraw()


## 題の画面：用意された山のうち、自分が持つ山を選ぶ（設定に残す）。
func set_deck_pick(k: String) -> void:
	deck_pick = k
	_cfg_set("opt", "deck", k)
	_redraw()


## 題の画面に入った：そのパターンで選べない作り方（玉座戦で起動したあと、など）を直す。
## 決着のあと「パターン・山を選び直す」で戻ったときも、ここを通る：前の試合の山は捨てる（次は選んだパターンの箱で作り直す）。
func title_enter() -> void:
	var allowed: Array = Patterns.builds_of(pattern)
	if not allowed.has(build_mode):
		build_mode = String(allowed[0])
	_drop_decks()
	_ui_key = ""


## 前の試合の山（「同じ山でもう一戦」と総当たりの山）を捨てる。
func _drop_decks() -> void:
	last_decks = []
	series = {}


## 題の画面の「はじめる」。
func menu_start() -> void:
	if phase != "title" or menu == null:
		return
	if build_mode == "preset" or not Patterns.builds_of(pattern).has(build_mode):
		start_match(menu.deck())
	else:
		start_build(build_mode)


## 試合（とデッキ作り）を始める前に、そのパターンへ切り替える。箱が変わったら、前の箱で作った山は使い回さない。
func _use_pattern(id: String) -> void:
	if not Patterns.has(id):
		id = Patterns.default_id()
	if id != game_pattern:
		last_decks = []
		series = {}
	game_pattern = id
	Patterns.apply(id)
	_ui_key = ""


## 試合のルールの上書き：箱とパターンの決まり（Patterns.apply の戻り）に、LAB の「相方の駒も動かせる」を重ねる。
func _game_rules() -> Dictionary:
	var room := RoomOpts.rules_over(cur_room_opts())
	var over: Dictionary = Patterns.apply_room(game_pattern, bld_kind, room)      # 「パターンのまま」の鍵は上書きしない
	if game_pattern == "charm" and int(cur_room_opts().charm) in [1, 2]:
		for k in Patterns.CHARM_TWO:
			if not room.has(k):
				over[k] = Patterns.CHARM_TWO[k]
	if Cards.uncolored():
		over.erase("colors")
	over["shared_units"] = bool(over.get("shared_units", false)) or (shared and not online)
	return over


## 用意された山のうち、相方が持つほう（k でないほう）。
func _preset_other(k: String) -> String:
	for x in Cards.presets():
		if String(x) != k:
			return String(x)
	return k


## 始める前に「この箱のことば」を1枚出す（引数でじかに始めたとき・自動・記録の読み直しでは出さない）。
## 試合はその場で始まっていて（オンラインで行動を取りこぼさないため）、札は上に重なるだけ。出している間は、卓の時計とボットが止まる。
func _words_ask(build: String = "preset") -> void:
	if _booting or instant or auto_run or auto_me or menu == null:
		return
	if not online and not bool(Lab.val("words_card", true)):
		return
	menu.words_open(game_pattern, true, build)


func _words_hold() -> bool:
	return menu != null and menu.hold()


## 隅の「？ パターン名」・待ち合わせの「？ ことば」：いまのパターンの言葉を見る（閉じるだけ。試合は止めない）。
func words_show() -> void:
	if menu != null and not menu.modal():
		if phase == "lobby":
			menu.words_open(String(lob.get("pattern", game_pattern)), false, String(lob.get("build", "preset")))
		else:
			menu.words_open(game_pattern, false, bld_kind)


## 「この箱のことば」を進める。ひとり用はその場で。オンラインは親が中継へ流して、全員が同じ時に閉じる。
func words_go() -> void:
	if online and net != null and net.status == "open":
		if _is_host():
			net.send({"k": "wok"})
		return
	_words_done()


## オンライン：親から何も届かなかった（落ちた、など）。自分の画面だけ閉じる。
func words_timeout() -> void:
	_words_done()


func _words_done() -> void:
	if not _words_hold():
		return
	menu.words_close()
	if phase == "play" and g != null and not bool(g.s.over):
		_start_banner()
		think = 1.6
		turn_left = float(game_limit)
		rope_on = false
	elif phase == "build":
		think = 1.2
	_redraw()


func _start_banner() -> void:
	var who := "先に動くのは %s" % ("あなたたち" if int(g.s.first) == 0 else "敵チーム")
	var line := MitoriView.open_line()
	if line == "":
		line = BloodView.open_line()
	if line == "":
		line = TideView.open_line()
	if line == "":
		line = StarView.open_line()
	if line == "":
		look.fx_banner("対戦開始", who)
	else:
		look.fx_banner(line, who, look.BONE, {"tsize": 64, "dur": 2.0})      # 看取られた太陽：始まりの一言
	sfx.play("turn")


## 対戦・デッキ作り・決着の画面の左上（BGM・音の下）：いまのパターンの名前。押すと「この箱のことば」（そこから LAB も開ける）。
func _ui_corner() -> void:
	if ph != null or not (phase in ["play", "build", "over"]) or throne != null:
		return
	_ui_add(Rect2(42.0, 66.0, 288.0 if phase == "over" else 192.0, 36.0), look.clip_n("？ " + Patterns.name_of(game_pattern), 16, 264.0 if phase == "over" else 168.0), KEY_NONE, "", words_show)


# ---- 待ち合わせ：部屋の決まり（パターン・作り方・時間制限…）
## 親＝座っていて、つながっている中で、いちばん若い席の人（その印。いなければ ""）。
func _host_cid() -> String:
	for c in 4:
		var x := String(lob.seats[c])
		if x != "" and lob.on.has(x):
			return x
	return ""


func host_name() -> String:
	var x := _host_cid()
	return "" if x == "" else String(lob.names.get(x, "客")).substr(0, 8)


## 自分がパターンを選べるか（親。まだ誰も座っていなければ、誰でも）。
func can_pick() -> bool:
	if not online or phase != "lobby" or bool(lob.started) or net == null or net.status != "open":
		return false
	var h := _host_cid()
	return h == "" or h == cid


## 待ち合わせ：パターンを選ぶ画面を開く（親だけ）。
func pick_open() -> void:
	if String(lob.get("build", "preset")) == "throne":
		return
	if not can_pick():
		_toast("パターンを選ぶのは、いちばん若い席の人")
		return
	if menu != null and not menu.modal():
		menu.pick_open(String(lob.get("pattern", "")), String(lob.get("build", "preset")))


## 選び画面で決めた：部屋の全員へ流す。
func net_pick(id: String, build: String) -> void:
	_net_opt({"pattern": id, "build": build})


## 選び画面を閉じた：見ていた箱から、この部屋のパターンの箱へ戻す。
func pattern_restore() -> void:
	if online and not bool(lob.started):
		Patterns.apply(String(lob.get("pattern", "")))
	_ui_key = ""
	_redraw()


## 部屋の設定を流す（{k:"opt", キー: 値, …}）。全員に同じ順で届き、途中から入った人・入り直した人にも、部屋の記録で届く。
func _net_opt(d: Dictionary) -> void:
	if net == null or net.status != "open" or bool(lob.started):
		return
	var m := {"k": "opt"}
	m.merge(d)
	net.send(m)


## 届いた部屋の設定を入れる（どの画面でも同じ順で呼ばれるので、同じ結果になる）。
## 知っているキーは確かめてから入れる。知らないキーは、そのまま lob.opt に持っておく（あとの版で足すキーのため。読むのは lob_opt）。
func _lob_opt(from: String, d: Dictionary) -> void:
	if bool(lob.started):
		return
	var host := _host_cid()
	for key in d:
		var kk := String(key)
		var val = d[key]
		if kk == "k" or kk == "name":
			continue
		if kk == "limit":
			if not (val is float or val is int) or not LIMITS.has(int(val)):
				continue
			val = int(val)
		elif kk == "build":
			if not BUILDS.has(str(val)):
				continue
			val = str(val)
		elif kk == "pattern":
			# パターンを選べるのは親（座っている中でいちばん若い席）。まだ誰も座っていなければ、誰でも
			if not Patterns.has(str(val)) or (host != "" and host != from):
				continue
			val = str(val)
		elif kk == "ro":
			# 部屋のつまみ（二番勝負・12-22）：変えられるのはパターンを選ぶ人と同じ（親）
			if host != "" and host != from:
				continue
			val = RoomOpts.clean(val)
		lob.opt[kk] = val
		if kk in ["limit", "build", "pattern"]:
			lob[kk] = val
	# 選んだパターンで出来ない作り方になっていたら、出来るものへ直す（玉座戦は別のゲームなので、そのまま）
	var allowed: Array = Patterns.builds_of(String(lob.pattern))
	if String(lob.build) != "throne" and not allowed.has(String(lob.build)):
		lob["build"] = String(allowed[0])
		lob.opt["build"] = lob.build
	Patterns.apply(String(lob.pattern))      # 待ち合わせの画面が、その箱の山の名前を読む
	if menu != null and menu.mode == "pick" and not can_pick():
		menu.pick_close()                    # 選んでいる間に、親でなくなった


## 部屋のつまみ（二番勝負・12-22）を1つ決める。ひとり用はその場で（設定に残す）。オンラインは親だけが、部屋の全員へ流す。
func room_opt_set(id: String, val) -> void:
	var o := cur_room_opts()
	o[id] = val
	o = RoomOpts.clean(o)
	if online:
		if not can_pick():
			_toast("ルールのつまみを変えるのは、いちばん若い席の人")
			return
		_net_opt({"ro": o})
		return
	room_opts = o
	_cfg_set("opt", "room_opts", room_opts)
	_ui_key = ""
	_redraw()


## 部屋のつまみを変えられるか（ひとり用はいつでも。オンラインは親）。
func room_opt_can() -> bool:
	return not online or can_pick()


## 「ルールのつまみ」の板を開く。
func room_opt_open() -> void:
	if menu != null and not menu.modal():
		menu.opts_open()


## 部屋の設定を読む（知らないキーも、届いていれば読める。数は JSON を通るので int() で受ける）。
func lob_opt(key: String, fallback = null):
	return (lob.get("opt", {}) as Dictionary).get(key, fallback)


## 待ち合わせで選べるデッキの作り方：この部屋のパターンで出来るものと、玉座戦。
func _lobby_builds() -> Array:
	var allowed: Array = Patterns.builds_of(String(lob.get("pattern", "")))
	var out: Array = []
	for b in BUILDS:
		if b == "throne" or allowed.has(b):
			out.append(b)
	return out


## 待ち合わせの席の札に出す、その席が持つ山の名前（用意された山のとき）。
func _lobby_deck(c: int) -> String:
	var ps: Array = Cards.presets()
	return "" if ps.is_empty() else Cards.preset_name(String(ps[(c % 2) % ps.size()]))


## いまの画面のボタンを並べ直す（画面が変わったときだけ）。
func _ui_check() -> void:
	var key := "%s|%s|%s|%s|%d|%d|%s|%s|%s|%d|%d|%s|%s|%s|%s" % [phase, busy, online, spectator, tut_i, int(sz.x), emo_open, bgm_on, muted, turn_limit, int(lob.get("limit", 75)), build_mode, String(lob.get("build", "preset")), bld_kind, str(series.get("i", -1))]
	key += "|" + juke.sig() + "|" + (grave.label() if grave != null else "")
	if ph != null:
		key += "|" + ph.sig()
	if key == _ui_key:
		return
	_ui_key = key
	ui_btns = []
	var cx := roundf(sz.x * 0.5)
	if ph != null and ph.ui():
		pass      # スマホ：題の画面・対戦・デッキ作りの小さなボタンは phone.gd が並べる
	elif phase == "title" and home != null and home.on():
		home.ui()
	elif phase == "title":
		if home != null and home.picking:
			_ui_add(Rect2(cx - 228.0, roundf((sz.y - 1080.0) * 0.5) + 63.0, 144.0, 36.0), "← ホームへ", KEY_ESCAPE)
		# まんなか（パターン → デッキの作り方 → 山 → はじめる）は menu_view.gd。ここは端の小さなボタンだけ
		var oy := roundf((sz.y - 1080.0) * 0.5)
		var x1 := cx + 780.0
		_ui_add(Rect2(x1 - 594.0, oy + 63.0, 114.0, 36.0), "遊び方", KEY_H)
		_ui_add(Rect2(x1 - 468.0, oy + 63.0, 84.0, 36.0), "LAB", KEY_NONE, "", lab_open)
		_ui_add(Rect2(x1 - 372.0, oy + 63.0, 138.0, 36.0), "BGM：あり" if bgm_on else "BGM：なし", KEY_B)
		juke.ui(Rect2(x1 - 372.0, oy + 102.0, 138.0, 30.0))
		_ui_add(Rect2(x1 - 222.0, oy + 63.0, 222.0, 36.0), "時間制限：なし" if turn_limit <= 0 else "時間制限：%d秒" % turn_limit, KEY_G)
		_ui_add(Rect2(x1 - 792.0, oy + 63.0, 186.0, 36.0), "ルールのつまみ", KEY_NONE, "", room_opt_open)
		ui_btns[-1]["tip"] = "自分のゴールド・王のライフ・引き方・デッキ作りの時間など。どのパターンでも変えられる。"
		_ui_add(Rect2(cx - 780.0, oy + 912.0, 540.0, 48.0), "みんなで遊ぶ（オンライン・4人まで）", KEY_O)
		ui_btns[-1]["tip"] = "部屋一覧から友達の部屋に入れる。空いた席にはボットが入る。"
		_ui_add(Rect2(cx - 222.0, oy + 912.0, 300.0, 48.0), "玉座戦（4人の個人戦）", KEY_NONE, "", start_build.bind("throne"))
		ui_btns[-1]["tip"] = "1 vs 1 vs 1 vs 1。全員が同じ30枚。押すと、ボット3人とすぐ始まる。"
		if book != null and ShelfView.has_book():      # 見届け帳（文のある箱だけ）。左に箱の顔の札が並ぶときは、ボタンを細くする
			var bw := 204.0 if ShelfView.active() else 324.0
			_ui_add(Rect2(x1 - bw, oy + 912.0, bw, 48.0), "札を眺める", KEY_NONE, "", book.open)
	elif phase == "code":
		_ui_add(Rect2(cx - 720, 210, 432, 84), "公開の部屋を作る", KEY_N, "go")
		_ui_add(Rect2(cx - 720, 357, 432, 60), "一覧に載せず作る", KEY_NONE, "", _create_room.bind(false))
		var pad := cx - 504
		for i in 9:
			_ui_add(Rect2(pad - 198 + (i % 3) * 132, 570 + (i / 3) * 84, 120, 72), str(i + 1), KEY_1 + i, "num")
		_ui_add(Rect2(pad - 198, 822, 120, 72), "消す", KEY_BACKSPACE)
		_ui_add(Rect2(pad - 66, 822, 120, 72), "0", KEY_0, "num")
		_ui_add(Rect2(pad + 66, 822, 120, 72), "入る", KEY_ENTER, "go")
		_ui_add(Rect2(cx + 516, 210, 204, 66), "更新", KEY_NONE, "", _refresh_rooms)
		for i in PAGE_SIZE:
			var idx := rooms_page * PAGE_SIZE + i
			if idx >= rooms.size():
				break
			var item: Dictionary = rooms[idx]
			var label := "%s　%d/4人　%s　入る" % [item.name, item.n, item.code]
			_ui_add(Rect2(cx - 168, 321 + i * 99, 888, 84), label, KEY_NONE, "room", _net_join.bind(item.code, true))
		if rooms_page > 0:
			_ui_add(Rect2(cx - 168, 834, 156, 60), "前へ", KEY_NONE, "", _page_rooms.bind(-1))
		if rooms.size() > (rooms_page + 1) * PAGE_SIZE:
			_ui_add(Rect2(cx + 12, 834, 156, 60), "次へ", KEY_NONE, "", _page_rooms.bind(1))
		_ui_add(Rect2(cx + 516, 834, 204, 60), "もどる", KEY_ESCAPE)
	elif phase == "play":
		_ui_add(Rect2(42.0, 24.0, 138.0 if juke.showing() else 288.0, 36.0), "BGM：あり" if bgm_on else "BGM：なし", KEY_B)
		juke.ui(Rect2(186.0, 24.0, 144.0, 36.0))
		_ui_add(Rect2(240.0, 66.0, 90.0, 36.0), "音：なし" if muted else "音：あり", KEY_M)
		_battle_ui()
		_concede_ui()
		if not spectator and not stand_open:      # 「成績」の板を開いている間は、板に重なるエモートを出さない
			# エモート：左の列（emote_rect）。8つの言葉は、その右へ2列で開く
			var er := emote_rect()
			_ui_add(er, "エモート", KEY_E)
			if emo_open:
				for i in EMOTES.size():
					_ui_add(Rect2(er.end.x + 12.0 + (i % 2) * 204.0, er.position.y + (i / 2) * 54.0, 198.0, 48.0), EMOTES[i], KEY_F1 + i, "emo")
		if grave.on() and not emo_open and not stand_open:      # エモートの言葉が開いている間は、その下に隠れる
			_ui_add(grave.btn(), grave.label(), KEY_NONE, "on" if grave.open else "", grave.toggle)
			ui_btns[-1]["tip"] = "この対戦で倒れた駒を見る。もう一度押すと閉じる。"
	elif phase == "build":
		_ui_add(Rect2(42.0, 24.0, 138.0 if juke.showing() else 288.0, 36.0), "BGM：あり" if bgm_on else "BGM：なし", KEY_B)
		juke.ui(Rect2(186.0, 24.0, 144.0, 36.0))
		_ui_add(Rect2(240.0, 66.0, 90.0, 36.0), "音：なし" if muted else "音：あり", KEY_M)
		if not online:
			_ui_add(Rect2(342.0, 24.0, 138.0, 36.0), "やめる", KEY_T)
		elif not spectator:
			_ui_add(Rect2(342.0, 24.0, 198.0, 36.0), "待ち合わせへ戻る", KEY_Y)
	elif phase == "lobby":
		if String(lob.get("build", "preset")) != "throne":
			_ui_add(Rect2(cx + 30.0, 749.0, 156.0, 42.0), "？ ことば", KEY_NONE, "", words_show)
			if can_pick():
				_ui_add(Rect2(cx + 30.0, 803.0, 156.0, 42.0), "パターンを選ぶ", KEY_P)
		_ui_add(Rect2(cx - 474.0, 870.0, 462.0, 42.0), "デッキの作り方：%s　押すと変わる" % String(BUILD_NAME[String(lob.get("build", "preset"))]), KEY_D)
		_ui_add(Rect2(cx + 12.0, 870.0, 462.0, 42.0), limit_text(int(lob.get("limit", 75))) + "　押すと変わる", KEY_G)
		if String(lob.get("build", "preset")) != "throne":
			_ui_add(Rect2(cx + 486.0, 870.0, 144.0, 42.0), "ルールのつまみ", KEY_NONE, "", room_opt_open)
		_ui_add(Rect2(cx - 474.0, 918.0, 300.0, 48.0), "リンクをコピー" if _is_web() else "番号をコピー", KEY_C)
		if _is_web():
			_ui_add(Rect2(cx - 150.0, 918.0, 300.0, 48.0), "名前を変える", KEY_N)
		_ui_add(Rect2(cx + 174.0, 918.0, 300.0, 48.0), "部屋を出る", KEY_ESCAPE)
		if can_pick():
			_ui_add(Rect2(cx + 360.0, 309.0, 270.0, 42.0), "くじで席を決める", KEY_NONE, "", _swap_shuffle)
		var asked: String = lswap.asked_by(lob, cid)
		if asked != "":
			ui_btns = []      # 頼まれている間は、板の2つだけ（下の画面は網で沈めて、押せなくする）
			var pr := swap_rect()
			_ui_add(Rect2(pr.get_center().x - 282.0, pr.position.y + 132.0, 270.0, 66.0), "入れ替える", KEY_NONE, "go", _swap_answer.bind(asked, true))
			_ui_add(Rect2(pr.get_center().x + 12.0, pr.position.y + 132.0, 270.0, 66.0), "このまま", KEY_NONE, "", _swap_answer.bind(asked, false))
	elif phase == "over" and not busy:
		pass      # 次の一手のボタンは、結果の画面（over_view.gd）が自分で持つ（決着の描き方は UI-D に一本化）。キーは今までどおり R・T・Y。左上の「？ パターン名」は _ui_corner のまま
	elif phase == "tut":
		var c: Rect2 = TUT[tut_i].cap
		c.position.x += roundf((sz.x - 1920.0) * 0.5)
		var y := c.end.y - 78.0
		if tut_i > 0:
			_ui_add(Rect2(c.position.x + 24.0, y, 150.0, 54.0), "もどる", KEY_LEFT)
		_ui_add(Rect2(c.position.x + 186.0, y, 150.0, 54.0), "とばす", KEY_ESCAPE)
		_ui_add(Rect2(c.end.x - 264.0, y, 240.0, 54.0), "次へ" if tut_i < TUT.size() - 1 else "はじめる", KEY_RIGHT, "go")
	_ui_corner()
	for d in ui_btns:
		d.hover = (d.rect as Rect2).has_point(_mouse)


func _ui_add(r: Rect2, label: String, key: int, kind: String = "", call: Callable = Callable()) -> void:
	ui_btns.append({"rect": r, "label": label, "key": key, "kind": kind, "hover": false, "call": call})


func _ui_hover() -> void:
	_ui_check()
	for d in ui_btns:
		var h: bool = (d.rect as Rect2).has_point(_mouse)
		if h != bool(d.hover):
			d.hover = h
			lay_over.queue_redraw()


## その場所に、押せる小さなボタンがあるか。
func _ui_at(p: Vector2) -> bool:
	_ui_check()
	for d in ui_btns:
		if (d.rect as Rect2).has_point(p):
			return true
	return false


func _ui_click() -> bool:
	_ui_check()
	for d in ui_btns:
		if (d.rect as Rect2).has_point(_mouse):
			sfx.play("pick")
			if (d.call as Callable).is_valid():
				(d.call as Callable).call()
			else:
				_key(int(d.key))
			return true
	return false


func _hand_at(p: Vector2):
	if spectator:
		return null      # UI-E（astra r4 ②）：観戦の手札は裏。触れても開かず、見本も説明も出さない
	if ph != null:
		return ph.hand_at(p)
	if hover != null and is_instance_valid(hover) and hand.has(hover) and hover.hit(p):
		return hover
	for i in range(hand.size() - 1, -1, -1):
		if is_instance_valid(hand[i]) and hand[i].hit(p):
			return hand[i]
	return null


func _unit_at(p: Vector2):
	for uid in units:
		var a = units[uid]
		if is_instance_valid(a) and not a.gone and a.hit(p):
			return a
	return null


func _move() -> void:
	_ui_hover()
	if phase == "over" and look.over_move(_mouse):
		return      # 結果の画面（over_view.gd）が受けた
	if phase == "tut":
		return
	if phase == "build":
		if bld_view != null and is_instance_valid(bld_view):
			bld_view.mouse_move(_mouse)
		return
	if phase == "title":
		return      # まんなかのパターン選びは menu_view.gd が自分で見る
	if phase == "code" or phase == "lobby":
		for d in lobby_btns + [lobby_start]:
			var h2: bool = (d.rect as Rect2).has_point(_mouse)
			if h2 != bool(d.hover):
				d.hover = h2
				lay_over.queue_redraw()
		return
	var bh: bool = (btn.rect as Rect2).has_point(_mouse)
	var hh: bool = (hold_btn.rect as Rect2).has_point(_mouse)
	if bh != bool(btn.hover) or hh != bool(hold_btn.hover):
		btn.hover = bh
		hold_btn.hover = hh
		lay_hud.queue_redraw()
	if holder != null and holder.state == "shaka":
		return      # シャカパチの間は、ほかの札に触れたことにしない
	if ph == null and grave != null and grave.move(_mouse):
		return
	if ph == null and not press.is_empty() and sel.is_empty() and String(press.kind) != "look" and _mouse.distance_to(press.pos) > float(look.M.grab_slack):
		_begin_drag()
	if not sel.is_empty():
		_drag()
		return
	if ph != null:
		if charm_view != null and charm_view.armed():
			charm_view.move(_mouse)      # 使う先へ引っぱっている
		else:
			ph.move(_mouse)
		return
	if not press.is_empty():
		_grab_tilt()
		return
	if charm_view != null and charm_view.move(_mouse):
		return      # チャームの上：説明の板を出している
	var a = _hand_at(_mouse)
	if a == null:
		a = _unit_at(_mouse)
	if a == null and duo != null:
		a = duo.pick(_mouse)
	if a == null and recent != null:
		a = recent.pick(_mouse)      # 直前の数手の欄の小さな札：触れると見本が出る
	if a == null and star != null:
		a = star.at(_mouse)      # めくられて見えている札
	_set_hover(a)


func _set_hover(a) -> void:
	if a == hover:
		return
	var old = hover
	hover = a
	if old != null and is_instance_valid(old):
		old.set_tilt(Vector2.ZERO)
		old.set_lift(0.0)
		old.set_art_sides(false)
		if hand.has(old):
			old.set_art_play(false)
		old.queue_redraw()
	if a != null:
		a.queue_redraw()
		if hand.has(a):
			# 触れた手札：大きく開いて、窓の中が動きだす（生の3D。つかむと、その角度から描き直す）
			a.set_art_play(art_touch())
			a.set_art_sides(true)
			sfx.play("pick", -8.0)
		else:
			a.set_lift(0.5)
	_layout_hand(0.1)
	_show_inspect()


## つかんでいる札を、押した所からのマウスのずれで傾ける（窓の奥を、その角度から覗く）。見本の札が出ていれば、それも。
func _grab_tilt() -> void:
	var a = press.get("actor")
	if a == null or not is_instance_valid(a):
		return
	if holder.busy():
		return      # 紙が動く（holder.gd）。場の駒は平らなまま、左の見本だけを傾ける
	var reach: float = float(look.M.grab_reach) if String(press.kind) != "look" else float(look.M.grab_reach_look)
	var rel: Vector2 = ((_mouse - press.pos) / reach).limit_length(1.0)
	if hand.has(a):
		a.set_tilt(rel * float(look.M.tilt_hand))
	else:
		a.set_tilt(rel * float(look.M.tilt_unit))
	if inspect.visible:
		inspect.set_tilt(Vector2(rel.x * float(look.M.tilt_show), rel.y * float(look.M.tilt_show_y)))


## つかんだまま大きく動かした：引っぱり（出す・攻撃）が始まる。
func _begin_drag() -> void:
	var a = press.actor
	var pr := press
	press = {}
	if not is_instance_valid(a):
		return
	a.set_tilt(Vector2.ZERO)
	inspect.set_tilt(Vector2.ZERO)
	if String(pr.kind) != "hand":
		holder.release()
	if String(pr.kind) == "hand":
		var ts: Array = pr.aims
		var pick := ts != [0]
		sel = {"kind": "aim" if pick else "drag", "actor": a, "hi": int(pr.hi), "aims": ts if pick else []}
		if pick and NightView.rides(a):      # 騎乗：札ごと引っぱり、味方の駒の上で離すと乗る（ほかの所なら1体で出す）
			sel = {"kind": "drag", "actor": a, "hi": int(pr.hi), "aims": ts.filter(func(x): return int(x) != 0), "ride": true, "free": ts.has(0), "on": 0}
		a.set_open(false)
		a.set_w(float(look.M.hand_w))
		a.z_index = 60
		a.set_lift(1.0)
		holder.pull(String(sel.kind) == "aim")
	else:
		sel = {"kind": "atk", "actor": a, "aims": pr.aims}
	_mark()


## 触れている札の大きい見本（場の駒）と、言葉の説明。
func _show_inspect() -> void:
	if ph != null:
		ph.peek(hover)
		return
	gloss = []
	recent.modulate.a = 1.0
	var a = hover
	if a == null or not is_instance_valid(a):
		inspect.visible = false
		inspect.set_art_sides(false)
		lay_hud.queue_redraw()
		return
	gloss = _gloss_of(a)
	# 説明が長くて直前の数手の欄に掛かるときは、読んでいる間だけ欄を隠す
	if gloss_rect().position.y + float(look.gloss_h(gloss, gloss_rect().size.x)) > recent_rect().position.y - 6.0:
		recent.modulate.a = 0.0
	if hand.has(a):
		inspect.visible = false
		inspect.set_art_sides(false)
	else:
		# 見本の札：窓の中は、触れた駒と同じコマから続けて動く。つかむと傾いて、奥を覗ける
		inspect.cid = a.cid
		inspect.card = a.card
		inspect.pub = a.pub
		inspect.pid = a.pid
		inspect.mine = a.mine
		inspect.art.sync_to(a.art)
		inspect.position = inspect_pos()
		inspect.scale = Vector2(0.92, 0.92)
		inspect.visible = true
		inspect.set_art_play(art_touch())
		inspect.set_art_sides(true)
		inspect.set_tilt(Vector2.ZERO)
		inspect.redraw()
		inspect.create_tween().tween_property(inspect, "scale", Vector2.ONE, 0.1).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	lay_hud.queue_redraw()


func _draw_gloss(ci: CanvasItem) -> void:
	if phase != "play" or gloss.is_empty():
		return
	var r := gloss_rect()
	look.draw_gloss2(ci, gloss, r)


func _down() -> void:
	if phase == "over" and look.over_down(_mouse):
		return      # 結果の画面（over_view.gd）が受けた
	if phase == "play" and ph != null and ph.down(_mouse):
		return      # 大きな見本の上を押した
	if _ui_click():
		return
	if phase == "tut":
		_key(KEY_RIGHT)
		return
	if phase == "build":
		if bld_view != null and is_instance_valid(bld_view):
			bld_view.mouse_down(_mouse)
		return
	if phase == "title":
		return
	if phase == "lobby":
		if lswap.asked_by(lob, cid) != "":
			return      # 入れ替えの板の答え待ち（板のボタンは ui_btns が先に受ける）
		for c in 4:
			if (lobby_btns[c].rect as Rect2).has_point(_mouse):
				_net_sit(c)
		if (lobby_start.rect as Rect2).has_point(_mouse):
			_net_start_ask()
		return
	if phase != "play":
		return
	if menu_open:
		_menu_toggle()      # 「≡」の板の外を押した：閉じる
		return
	if stand_open and ph != null:
		_stand_toggle()
		return
	if grave.down(_mouse):
		return      # 墓地の板：札を見る・板の外で閉じる
	if duo != null and duo.down(_mouse):
		return      # 相方の板：手札を持ちかえた
	if busy and _rush_ok():
		rush_down = _mouse      # 12-22：演出の途中に押した：残りを流しきってから、最後の盤面のこの所を押し直す（_rush_done）
		_rush()
		return
	if charm_view != null and charm_view.down(_mouse):
		return      # チャームを押した・使う先を選んだ
	if (btn.rect as Rect2).has_point(_mouse):
		_end_my_part()
		return
	if bool(hold_btn.show) and not busy and (hold_btn.rect as Rect2).has_point(_mouse):
		sfx.play("pick")
		_submit({"k": "hold", "team": 0, "on": not hold[0]}, false)
		net_wait = false
		_mark()
		return
	var a = _hand_at(_mouse)
	if a == null:
		a = _unit_at(_mouse)
	if a == null and ph != null:
		a = recent.pick(_mouse)
	if a == null:
		if ph != null:
			_set_hover(null)      # 何も無い所：見本を閉じる
		return
	_press_card(a)


## 札をつかんだ。
func _press_card(a) -> void:
	if ph == null or hand.has(a):
		_set_hover(a)
	else:
		ph.touched(a)      # 駒の見本は、短く離したときか長押しで
	sfx.play("pick")
	# まずは「つかむ」。その場で動かすと傾き、大きく動かすと引っぱりになる
	if hand.has(a):
		var hi := hand.find(a)
		var ts: Array = g.play_targets(me, hi) if (my_turn() and not busy and not auto_me) else []
		if ts.is_empty():
			if ph == null and not busy and not net_wait:
				hints.tell_card(a, hi)      # UI-F：出せない理由を札のそばに一言（伏せてなら出せる札は、そう言う）
			press = {"actor": a, "pos": _mouse, "kind": "look"}
		else:
			press = {"actor": a, "pos": _mouse, "kind": "hand", "hi": hi, "aims": ts}
		if react_view.can_down(hi): press = {"actor": a, "pos": _mouse, "kind": "hand", "hi": hi, "aims": [0]}      # UI-E：伏せても出せる札は、場へ離すと2択（react_view.ask_down）
	else:
		var ts2: Array = g.attack_targets(atk_seat(int(a.uid)), int(a.uid)) if (my_turn() and not busy and not auto_me) else []
		if ts2.is_empty():
			if ph == null and not busy and not net_wait:
				hints.tell_unit(a)          # UI-F：味方の駒が攻撃できない理由（出したばかり・もう攻撃した…）
			press = {"actor": a, "pos": _mouse, "kind": "look"}
		else:
			press = {"actor": a, "pos": _mouse, "kind": "unit", "aims": ts2}
	if ph == null:
		holder.grab(a if hand.has(a) else (inspect if inspect.visible else null), _mouse, hand.has(a))
	if String(press.kind) == "look":
		holder.reach = float(look.M.grab_reach_look)
	else:
		holder.reach = float(look.M.grab_reach) * 1.15
	hints.refresh()      # UI-F：攻撃する駒をつかんだ：狙える敵ごとの一言


func _drag() -> void:
	var a = sel.actor
	if not is_instance_valid(a):
		_cancel_sel()
		return
	match String(sel.kind):
		"drag":
			if bool(sel.get("ride", false)):
				sel["on"] = night.drag_ride(a, _mouse)
			else:
				a.go(_mouse, 0.0, 1.0, 0.0)
			arrow = {}
		"aim":
			var home := _hand_slot(int(sel.hi), hand.size()) + Vector2(0, -60.0)
			a.go(home, 0.0, 1.0, 0.08)
			arrow = {"from": home + Vector2(0, -a.size().y * 0.4), "to": _mouse, "ok": _aim_at(_mouse) != 0, "t": float(arrow.get("t", 0.0))}
		"atk":
			arrow = {"from": a.position, "to": _mouse, "ok": _aim_at(_mouse) != 0, "t": float(arrow.get("t", 0.0))}
			hints.hover_target(_mouse)      # UI-F：狙えない敵に矢を重ねたら、その理由
	lay_hud.queue_redraw()
	lay_top.queue_redraw()


## マウスの下にある、いま選べる対象（無ければ 0）。
func _aim_at(p: Vector2) -> int:
	var aims: Array = sel.get("aims", [])
	var u = _unit_at(p)
	if u != null and aims.has(int(u.uid)):
		return int(u.uid)
	if ph != null and String(sel.get("kind", "")) != "drag":
		return ph.aim_near(p)
	for team in 2:
		if aims.has(Game.king_of(team)) and king_rect(team).grow(24.0).has_point(p):
			return Game.king_of(team)
	return 0


func _up() -> void:
	if phase == "build":
		if bld_view != null and is_instance_valid(bld_view):
			bld_view.mouse_up(_mouse)
		return
	if charm_view != null and charm_view.up(_mouse):
		return
	if not press.is_empty():
		var pa = press.get("actor")
		var p_look: bool = String(press.get("kind", "")) == "look"
		var p_pos: Vector2 = press.get("pos", _mouse)
		press = {}
		if ph != null:
			ph.up(pa)
		if pa != null and is_instance_valid(pa):
			pa.set_tilt(Vector2.ZERO)
			if ph == null and holder != null and holder.tapped() and not hand.has(pa):
				pa.act_show(-80.0)      # クリックした駒：場の窓の中でも演じる（音は、手に取った見本の札が鳴らす）
		inspect.set_tilt(Vector2.ZERO)
		if p_look and not busy and not net_wait:
			hints.tell_drop(pa, p_pos)      # UI-F：出せない札・駒を引っぱって離した：理由をもう一度（同じ理由は間をおく）
		hints.refresh()
	if sel.is_empty():
		if ph != null and ph.on_peek:
			ph.up(null)
		elif holder != null:
			holder.release()
		return
	if busy and not net_wait and _rush_ok():
		_rush()      # 12-22：引っぱっている間に演出が始まった：流しきってから離す（_rush_done が _up を呼び直す）
		return
	if busy or net_wait:
		_cancel_sel()
		return
	var s := sel
	var a = s.actor
	var aimed := _aim_at(_mouse)     # sel を消す前に読む（消したあとでは、選べる対象が空になる）
	if holder != null:
		holder.release()      # 出せたときは、このあと stage.play が紙の所から引きつぐ
	sel = {}
	arrow = {}
	lay_top.queue_redraw()
	if is_instance_valid(a):
		a.set_lift(0.0)
	match String(s.kind):
		"drag":
			if bool(s.get("ride", false)) and aimed == 0 and not bool(s.get("free", true)):
				pass      # 場がいっぱい：味方の駒の上で離したときだけ乗せられる
			elif _mouse.y < hand_top() - 10.0:
				if react_view.ask_down(int(s.hi), a): return      # UI-E：「表で出す／伏せて出す」の2択を出した（答えは react_view が _submit へ）
				if _submit({"k": "play", "seat": me, "hi": int(s.hi), "target": aimed if bool(s.get("ride", false)) else 0}, false) and not online:
					return
		"aim":
			if aimed != 0 and _submit({"k": "play", "seat": me, "hi": int(s.hi), "target": aimed}, false) and not online:
				return
		"atk":
			if aimed != 0 and _submit({"k": "atk", "seat": atk_seat(int(a.uid)), "uid": int(a.uid), "target": aimed}, false) and not online:
				return
	hover = null
	_layout_hand(0.15)
	_mark()
	lay_top.queue_redraw()


func _cancel_sel() -> void:
	if charm_view != null:
		charm_view.cancel()
	if sel.is_empty():
		return
	sel = {}
	arrow = {}
	if holder != null:
		holder.release()
	_layout_hand(0.15)
	_mark()
	lay_top.queue_redraw()


# ================================================================ 対戦の演出（UI-A）
## 用意（見た目の setup から1回呼ばれる）：LAB のつまみを登録して、演出の進行（stage）と直前の数手の欄（recent）を作る。
func battle_boot() -> void:
	Tune.boot()
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("--speed="):
			speed_arg = true
		if String(a) == "--concede_demo":
			concede_demo = true
		if String(a).begins_with("--power_demo="):
			power_demo = int(String(a).get_slice("=", 1))
	if not speed_arg:
		speed = Tune.speed()
	_unit_scale = Tune.unit_scale()
	stage = Stage.new()
	stage.setup(self)
	night = NightView.new()
	night.setup(self)
	mitori = MitoriView.new()
	mitori.setup(self)
	blood = BloodView.new()
	blood.setup(self)
	tide = TideView.new()
	tide.setup(self)
	star = StarView.new()
	star.setup(self)
	charm_view = CharmView.new()
	charm_view.setup(self)
	grave = GraveView.new()
	grave.setup(self)
	add_child(grave)
	hints = Hints.new()
	hints.setup(self)
	recent = Recent.new()
	recent.setup(self)
	recent.visible = false
	lay_hud.add_child(recent)
	duo = DuoView.new()
	duo.setup(self)
	lay_hud.add_child(duo)
	touch = Touch.new()
	touch.setup(self)
	Lab.reg_bool("rush_input", "演出中の入力（受けて、残りの演出を流しきる）", true, "対戦")
	Lab.reg_bool("split_units", "駒を持ち主で分ける", true, "対戦")
	# 演出（火花・数字・名前の札・線）は駒の上に描く。攻撃中の駒（z 3）や戻ったばかりの駒（z 1）に、当たりの火花と数字が隠れないように。
	# 手札（z＝並びの番号）より上、触れて開いた手札（50）・つかんだ札（60）より下。帯と画面の白い光（fx_top）は、その上。
	fx.z_index = 10
	fx_top.z_index = 20


## チャームの見せ方を、この試合の形に合わせる（1人1つなら mate_table.gd、2つ持ちなら charm_view.gd）
func _pick_charm_view() -> void:
	var want: GDScript = MateTable if Charm.lone(g) else CharmView
	if charm_view.get_script() == want:
		return
	charm_view.drop()
	charm_view = want.new()
	charm_view.setup(self)


## 毎コマ：LAB の値に合わせる・王の板の演出を進める・緑の印を順に点ける・「≡」の板の字を合わせる。
func _battle_tick(delta: float) -> void:
	if stage == null:
		return
	if not speed_arg:
		var sp := Tune.speed()
		if not is_equal_approx(sp, speed):
			speed = sp
	stage.tick(delta)
	duo.tick()
	if holder != null:
		holder.tick(delta)
	touch.tick(delta)
	charm_view.tick(delta)
	if rush_until >= 0 and not busy:
		_rush_stop()      # 再生が途中で打ち切られた（卓を片づけた・つなぎ直した）ときも、速さを戻す
	var ssig := "%s|%s" % [split_on(), phase]
	if ssig != _split_sig:
		_split_sig = ssig
		if phase == "play" and g != null:
			_layout_all(0.15)
			lay_hud.queue_redraw()
	if power_demo >= 0 and phase == "play" and g != null and not busy:
		var sets := [["guard"], ["tough"], ["drain"], ["charge"], ["guard", "tough"], ["poison"], ["twin"], ["fly"], ["rush"], ["pierce", "avenge"], ["pincer", "morph", "whisper"], ["assist", "cover", "inherit"], ["aid", "dawn", "ember"], ["watch", "paired", "crowned"]]
		var i := power_demo
		for id in units:
			if units[id].pub.get("kw", []) != sets[i % sets.size()]:
				units[id].pub["kw"] = sets[i % sets.size()]
				units[id].pub["tough"] = true
				units[id].redraw()
				look.power_land(units[id])
			i += 1
	if concede_demo and phase == "play" and g != null and not online and not busy and not bool(g.s.over):
		concede_demo = false
		_apply({"k": "concede", "seat": 1, "on": true}, false)
	if concede_sure > 0 and Time.get_ticks_msec() - concede_sure >= 3000:
		concede_sure = -100000
		_ui_key = ""
		lay_over.queue_redraw()
	var on: bool = (phase == "play" or phase == "over") and not v.is_empty() and Tune.recent_on()
	if recent.visible != on:
		recent.visible = on
	recent.set_rect(recent_rect())
	if ph != null:
		ph.tick()
		recent.scale = Vector2.ONE * ph.recent_k()
	if not is_equal_approx(_unit_scale, Tune.unit_scale()):
		_unit_scale = Tune.unit_scale()
		if phase == "play" and g != null:
			_layout_all(0.15)
			lay_hud.queue_redraw()
	ready_clock += delta * speed
	if not ready_at.is_empty():
		var due := false
		for id in ready_at.keys():
			if ready_clock >= float(ready_at[id]):
				ready_at.erase(id)
				due = true
		if due and phase == "play" and g != null and not v.is_empty():
			_mark()
	if menu_open:
		var sig := "%s|%s|%.1f|%s" % [art_live, shared, speed, Time.get_ticks_msec() - menu_sure < 3000]
		if sig != _menu_sig:
			_menu_sig = sig
			_ui_key = ""
			lay_over.queue_redraw()


func _battle_clear() -> void:
	if stage != null:
		stage.reset()
		recent.reset()
	if hints != null:
		hints.reset()
	if charm_view != null:
		charm_view.reset()
	if grave != null:
		grave.shut()
	ready_at.clear()
	ready_wave = true
	menu_open = false
	menu_sure = -100000
	if touch != null:
		touch.reset()
	_rush_stop()
	rush_down = null
	rush_end = false
	_rushed = false
	act_until = -1
	concede_sure = -100000
	concede_wait = [0.0, 0.0]


## 演出の速さを1段変える（−／＋ のキーと「≡」の板。LAB の「演出の速さ」と同じ値）。
## −／＋ のキーと「≡」の板の −／＋：LAB「演出の速さ」を1刻み動かす（LAB の画面と同じ値。main の UI-C の配線 Lab.nudge＋_lab_apply）。
## 引数 --speed= で起動したときだけは、その起動の速さだけを変えて LAB には書かない。
func _speed_step(d: int) -> void:
	if speed_arg:
		speed = clampf(snappedf(speed + 0.1 * d, 0.1), 0.5, 2.0)
	else:
		Lab.nudge("fx_speed", d)
		_lab_apply("fx_speed")
	_toast("演出の速さ ×%.1f" % speed)


## キーワードの1文字の印（箱ごとに増える。印が無ければ名前の頭の字）。
func kw_mark_of(k: String) -> String:
	var m := String(Cards.kw_mark(k))
	if m == "":
		m = String(Cards.kw_name(k)).substr(0, 1)
	return m if m != "" else "？"


## 触れている札の言葉の説明：キーワード全部・いまの状態（準備・眠っている）・条件つきの効果・そのほか。
## 1つ＝{mark（小札の字）, name, desc, style: kw｜used｜state｜trig｜trig_on｜trig_off｜note}
func _gloss_of(a) -> Array:
	var out: Array = []
	var c: Dictionary = a.card
	if c.is_empty():
		return out
	var on_board: bool = not a.pub.is_empty()
	var kws: Array = a.pub.get("kw", []) if on_board else c.get("kw", [])
	for k in kws:
		if on_board and String(k) == "ride":
			continue      # 騎乗は手札から出すときだけの言葉
		var used: bool = String(k) == "tough" and on_board and not bool(a.pub.get("tough", true))
		out.append({"mark": kw_mark_of(String(k)), "name": String(Cards.kw_name(String(k))) + ("（使った）" if used else ""),
			"desc": String(Cards.kw_desc(String(k))), "style": "used" if used else "kw", "k": String(k)})
	if on_board and a.pub.has("mount"):
		out.append({"mark": "騎", "name": "重なっている：%s" % _cname(String(a.pub.mount)), "desc": "攻撃力・体力・キーワードを足した1体。手札に戻るときは、元の駒の札だけが戻る。", "style": "state", "k": "ride"})
	if on_board:
		if bool(a.pub.get("asleep", false)):
			out.append({"mark": "眠", "name": "眠っている", "desc": "眠りから覚めるまで、攻撃できない。", "style": "state", "k": "_sleep"})
		elif bool(a.pub.get("sick", false)) and not v.is_empty() and a.has_meta("team") and int(a.get_meta("team")) == int(v.turn_team):
			out.append({"mark": "準", "name": "準備", "desc": "出したばかり。この手番は、まだ攻撃できない。", "style": "state", "k": "_sick"})
		if bool(a.pub.get("stone", false)):
			out.append({"mark": "石", "name": "石になっている", "desc": "もう攻撃できない。味方の駒の数には入り、守護も残る。手札に戻ると、元に戻る。", "style": "state", "k": "_stone"})
	var ts: Array = Cards.trigs_of(c)
	var st: Array = a.get_meta("trigs") if a.has_meta("trigs") else []
	for t in ts:
		var style := "trig"
		for x in st:
			if String(x[0]) == String(t) and hand.has(a):
				style = "trig_on" if bool(x[1]) else "trig_off"
		out.append({"mark": "", "name": String(Cards.trig_tab(String(t))), "desc": String(Cards.trig_desc(String(t))), "style": style})
		if Encore.is_line(String(t)) and line_live():
			var works: bool = Encore.line_now(g) == String(t)
			out[-1].style = "trig_on" if works else "trig_off"
			out[-1]["note"] = "この試合で働く" if works else "この試合では働かない"
	# 罠・場・箔（＋）の説明は、札の読み口のまま
	var rest: Array = Cards.glossary(c, [])
	for i in range(ts.size(), rest.size()):
		out.append({"mark": "", "name": String(rest[i][0]), "desc": String(rest[i][1]), "style": "note"})
	if night != null:
		out = night.notes(a) + out      # 五夜の箱：「いまの数」「最後に倒れた駒」（手札の札だけ。いちばん上に）
	var fl: String = look.flavor_aside(c, look.open_w() if hand.has(a) else SHOW_W)
	if fl != "":
		out.append({"mark": "", "name": "", "desc": fl, "style": "flavor"})      # 札の文：触れている間だけ、いちばん下に
	return out


## 対戦中の「≡」と、その板。キーだけだった操作を、押して変えられるようにする（キーは今のまま：− ＋・A・L・T）。
func _battle_ui() -> void:
	# 左上の3段目（1段目＝BGM と Good・Bad、2段目＝UI-C のパターンの名前「？ …」と音）
	_ui_add(Rect2(42.0, 108.0, 66.0, 36.0), "≡", KEY_NONE, "on" if menu_open else "", _menu_toggle)
	if not series.is_empty():
		# 総当たりの間は、試合中でも順位と前の試合の結果を見られる
		var two_s := String(series.get("type", "")) == "two"
		_ui_add(Rect2(120.0, 108.0, 210.0, 36.0), ("成績（%d戦目）" if two_s else "成績（第%d戦）") % (int(series.i) + 1), KEY_NONE, "on" if stand_open else "", _stand_toggle)
		ui_btns[-1]["tip"] = "二番勝負の組と、1戦目の結果。もう一度押すと閉じる。" if two_s else "総当たりの順位と、終えた試合の結果。もう一度押すと閉じる。"
	if not menu_open:
		return
	var x := 42.0
	var y := 150.0
	_ui_add(Rect2(x, y, 60.0, 42.0), "−", KEY_MINUS)
	_ui_add(Rect2(x + 66.0, y, 198.0, 42.0), "演出の速さ ×%.1f" % speed, KEY_NONE, "tab", _menu_none)
	_ui_add(Rect2(x + 270.0, y, 60.0, 42.0), "＋", KEY_EQUAL)
	_ui_add(Rect2(x, y + 48.0, 330.0, 42.0), "札の絵：動かす" if art_live else "札の絵：止め絵", KEY_A, "on" if art_live else "")
	_ui_add(Rect2(x, y + 96.0, 330.0, 42.0), "相方の駒も動かす：入" if shared else "相方の駒も動かす：切", KEY_L, "on" if shared else "")
	if not online and duo != null:
		_ui_add(Rect2(x, y + 144.0, 330.0, 42.0), "相方：自分で動かす" if DuoView.want() else "相方：ボットが動かす", KEY_NONE, "on" if DuoView.want() else "", duo.flip_setting)
		y += 48.0
	_ui_add(Rect2(x, y + 144.0, 330.0, 42.0), "LAB を開く", KEY_NONE, "", _menu_lab)
	var sure: bool = Time.get_ticks_msec() - menu_sure < 3000
	_ui_add(Rect2(x, y + 192.0, 330.0, 42.0), "もう一度押すと、やめる" if sure else ("部屋を出る" if online else "対戦をやめる"), KEY_NONE, "on" if sure else "", _menu_leave)
	_concede_menu(x, y + 240.0)


# ---- 投了（12-22 メモ「投了ボタン用意したい。片方が投了選んだら選べるようにできる」）
## 「≡」の中の「投了」→ もう一度押して申し出 → 相方の画面に板。二人とも投了でそのチームの負け。行動として記録に流す（いつでも出せる）。
func _concede_can() -> bool:
	return phase == "play" and g != null and not bool(g.s.over) and not spectator and throne == null


func _concede_menu(x: float, y: float) -> void:
	if not _concede_can():
		return
	if g.conceding(0):
		_ui_add(Rect2(x, y, 330.0, 42.0), "投了を取り消す", KEY_NONE, "", _concede_send.bind(false))
		return
	if g.concede_wait(0):
		_ui_add(Rect2(x, y, 330.0, 42.0), "投了（次の手番から）", KEY_NONE, "tab", _menu_none)
		ui_btns[-1]["tip"] = "相方が「まだやる」を選んだので、次の味方の手番まで申し出られない。"
		return
	var sure: bool = Time.get_ticks_msec() - concede_sure < 3000
	_ui_add(Rect2(x, y, 330.0, 42.0), "もう一度押すと、投了を申し出る" if sure else "投了", KEY_NONE, "on" if sure else "", _concede_press)
	ui_btns[-1]["tip"] = "相方も投了すると、あなたたちの負け。"


func _concede_press() -> void:
	if Time.get_ticks_msec() - concede_sure < 3000:
		menu_open = false
		_concede_send(true)
		return
	concede_sure = Time.get_ticks_msec()
	_ui_key = ""
	_redraw()


func _concede_send(on: bool) -> void:
	concede_sure = -100000
	_ui_key = ""
	if _concede_can():
		_submit({"k": "concede", "seat": 0, "on": on}, false)
		if duo != null and duo.on():
			_submit({"k": "concede", "seat": 1, "on": on}, false)      # 相方に聞く相手がいない
		net_wait = false      # 投了は自分の手番の行動ではない（ほかの操作を止めない）
	_redraw()


## 盤の上の投了の札・板（「≡」の外）：申し出中の取り消しの小札／相方の申し出に答える板の2つのボタン。
func _concede_ui() -> void:
	if not _concede_can():
		return
	if g.conceding(0) and not menu_open:
		_ui_add(Rect2(42.0, 150.0, 330.0, 36.0), "投了を申し出中（取り消す）", KEY_NONE, "on", _concede_send.bind(false))
	if g.conceding(1) and not g.conceding(0):
		var r := concede_rect()
		_ui_add(Rect2(r.get_center().x - 228.0, r.end.y - 66.0, 210.0, 48.0), "投了する", KEY_NONE, "", _concede_send.bind(true))
		_ui_add(Rect2(r.get_center().x + 18.0, r.end.y - 66.0, 210.0, 48.0), "まだやる", KEY_NONE, "go", _concede_send.bind(false))


## 相方の申し出に答える板（まんなかの線の上。look2 の draw_concede が描く）。
func concede_rect() -> Rect2:
	if ph != null:
		return ph.concede_rect()
	return Rect2(roundf(sz.x * 0.5 - 300.0), roundf(mid_y() - 84.0), 600.0, 168.0)


## 出来事「concede」：相方の申し出・取り消し・断りを、音と一言で。敵チームの申し出は見せない（チームの中の話）。
func _concede_show(e: Dictionary) -> void:
	_ui_key = ""
	var seat := int(e.get("seat", -1))
	if Game.team_of(seat) != 0 or spectator or (duo != null and duo.on()):
		return
	var on := bool(e.get("on", false))
	if seat == 1 and on:
		sfx.play("bell")
		_toast("%sが投了を申し出た" % seat_name(1))
	elif not on and int(e.get("by", seat)) != seat:
		_toast("%sは、まだやる" % ("あなた" if int(e.get("by", 0)) == 0 else seat_name(1)))
	elif not on:
		_toast("%sが投了の申し出を取り消した" % ("あなた" if seat == 0 else seat_name(1)))
	_redraw()


## ボットの相方：人の申し出から 1 秒おいて同意する（自分からは投了しない）。ひとり用は自分の画面、オンラインは親の画面が流す。
func _concede_tick(delta: float) -> void:
	if phase != "play" or g == null or bool(g.s.over) or throne != null or (online and not _is_host()):
		return
	for t in 2:
		var a := t * 2
		var asker := a if g.conceding(a) else (a + 1 if g.conceding(a + 1) else -1)
		if asker < 0 or g.conceding(asker ^ 1) or human[asker ^ 1]:
			concede_wait[t] = 0.0
			continue
		concede_wait[t] += delta / maxf(1.0, Engine.time_scale)
		if concede_wait[t] >= 1.0:
			concede_wait[t] = -100.0
			_submit({"k": "concede", "seat": asker ^ 1, "on": true}, true)


# ---- 演出中の入力（12-22 メモ「ハースストーンみたいに処理が終わってなくても入力を受け付けられるようにしてほしい。時間制限があるので」）
## 自分の手番（ルールの状態で見る。画面は少し遅れている）なら、演出の途中の押す・離す・「手番を終える」を受ける。
## 受けたら、その時にあった出来事の残りを RUSH_SCALE 倍で流しきり、最後の盤面に対して押し直す（_rush_done）。
## 割りこみの返答待ち（答えるまで進めない）・観戦・LAB で切ったときは、今のまま受けない。
func _rush_ok() -> bool:
	return bool(Lab.val("rush_input", true)) and phase == "play" and g != null and not bool(g.s.over) and int(g.s.turn_team) == 0 \
		and not done[0] and not spectator and not auto_me and not g.s.has("pend") and throne == null


func _rush() -> void:
	if not busy:
		return
	rush_until = maxi(rush_until, g.events.size())
	_rushed = true
	Engine.time_scale = RUSH_SCALE


func _rush_stop() -> void:
	if rush_until >= 0 or not is_equal_approx(Engine.time_scale, 1.0):
		Engine.time_scale = 1.0
	rush_until = -1


## 流しきった：置き場を最後の盤面へ寄せてから、早送りの間に来た入力を通す。
func _rush_done() -> void:
	if not _rushed or busy:
		return
	_rushed = false
	if phase != "play":
		rush_down = null
		rush_end = false
		return
	_layout_all(0.0)
	if not sel.is_empty():
		var sa = sel.get("actor")
		if sa == null or not is_instance_valid(sa) or (String(sel.kind) != "atk" and hand.find(sa) != int(sel.get("hi", -1))):
			_cancel_sel()      # 手札が並び替わった：引っぱっていた札が別の札にずれないよう、取り消す
		elif not _lmb:
			_up()
	if rush_down != null:
		var at: Vector2 = rush_down
		var now := _mouse if ph == null or _lmb else at
		rush_down = null
		_mouse = at
		_down()
		_mouse = now
		if _lmb:
			_move()
		else:
			_up()
	if rush_end:
		rush_end = false
		_end_my_part()


func _menu_toggle() -> void:
	menu_open = not menu_open
	if ph != null:
		_set_hover(null)
		emo_open = false
	stand_open = false
	menu_sure = -100000
	_ui_key = ""
	_redraw()


func _stand_toggle() -> void:
	stand_open = not stand_open
	if stand_open:
		menu_open = false
		emo_open = false
	_ui_key = ""
	_redraw()


## 「成績」の板の中身：{rows: 順位の行, games: 試合ごとの {i, mine, mate, foes, won, life}, i: いまの試合, me}。
func series_board() -> Dictionary:
	var me_p := -1 if spectator else int(who[c_me])
	var results: Array = series.get("results", [])
	var rows: Array = []
	var two := String(series.get("type", "")) == "two"
	var ng := Series.games_of(String(series.get("type", "round")))
	var table_rows: Array = Series.standings(results, String(series.get("rank", "wins")))
	if two:
		table_rows = []
		for r0 in Series.standings_two(results):
			table_rows.append({"p": int(r0.p), "rank": int(r0.rank) if not results.is_empty() else 0, "wins": (r0.marks as Array).count(1), "life": 0})
	for r in table_rows:
		var p := int(r.p)
		var marks: Array = []
		for gi in ng:
			if gi < results.size():
				var w := int(results[gi].winner)
				marks.append("分" if w < 0 else ("勝" if (results[gi].teams[w] as Array).has(p) else "負"))
			elif gi == int(series.i):
				marks.append("今")
			else:
				marks.append("・")
		rows.append({"p": p, "rank": int(r.rank), "wins": int(r.wins), "life": int(r.life), "marks": marks, "me": p == me_p,
			"name": "あなた" if p == me_p else pname(p)})
	var games: Array = []
	for gi in results.size():
		var res: Dictionary = results[gi]
		var w := int(res.winner)
		var names: Array = []
		for t in 2:
			var pair: PackedStringArray = []
			for p in res.teams[t]:
				pair.append("あなた" if int(p) == me_p else pname(int(p)))
			names.append("・".join(pair))
		games.append({"i": gi, "teams": names, "winner": w, "life": 0 if w < 0 else int(res.life[w])})
	return {"rows": rows, "games": games, "i": int(series.i), "rule": String(series.get("rank", "wins")), "two": two, "ng": ng}


func _menu_none() -> void:
	pass


## 「LAB を開く」の口。LAB の画面（UI-C の lab_view）が入ったら、ここから開く。
func _menu_lab() -> void:
	menu_open = false
	_ui_key = ""
	if has_method("lab_open"):
		call("lab_open")
	else:
		_toast("LAB の画面は準備中")
	_redraw()


func _menu_leave() -> void:
	if Time.get_ticks_msec() - menu_sure < 3000:
		Tele.abort(self, "left")
		menu_open = false
		menu_sure = -100000
		_ui_key = ""
		_key(KEY_T)
		return
	menu_sure = Time.get_ticks_msec()
	_ui_key = ""
	_redraw()


# ================================================================ オンライン
func _loc(c: int) -> int:
	if c == c_me:
		return 0
	if c == (c_me ^ 1):
		return 1
	return 2 + (c & 1)


func _glob(l: int) -> int:
	if l == 0:
		return c_me
	if l == 1:
		return c_me ^ 1
	return ((c_me ^ 2) & 2) | (l & 1)


## 王を指す対象（-1・-2）を、共通の席の向き ⇄ この画面の向きに直す（駒の番号はどの画面でも同じ）。
func _flip_t(t: int) -> int:
	if t < 0 and c_me >= 2:
		return -1 - ((-1 - t) ^ 1)
	return t


func _is_web() -> bool:
	return OS.has_feature("web")


func _js(code: String) -> String:
	if not _is_web():
		return ""
	var r = JavaScriptBridge.eval(code, true)
	return "" if r == null else String(r)


func _net_boot() -> void:
	if _is_web():
		# Web：同じ所の中継を使う。部屋はリンクの ?room=、名前とこの画面の印はブラウザに覚えさせる（タブごと）
		var host := _js("location.host")
		if host != "" and not host.begins_with("localhost") and not host.begins_with("127."):
			relay = ("wss://" if _js("location.protocol") == "https:" else "ws://") + host
		var q := _js("new URLSearchParams(location.search).get('room')||''")
		if q.is_valid_int() and q.length() == 4 and room == "":
			room = q
		var qr := _js("new URLSearchParams(location.search).get('relay')||''")
		if qr != "":
			relay = qr
		if cid == "":
			cid = _js("sessionStorage.getItem('r2v2cid')||''")
		if my_name == "":
			my_name = _js("localStorage.getItem('r2v2name')||''")
	if cid == "":
		var r := RandomNumberGenerator.new()
		r.randomize()
		for _i in 12:
			cid += "abcdefghjkmnpqrstuvwxyz23456789"[r.randi() % 31]
		_js("sessionStorage.setItem('r2v2cid','%s')" % cid)
	if my_name == "":
		my_name = "客%02d" % (randi() % 90 + 10)


func _lob_reset() -> void:
	lob = {"seats": ["", "", "", ""], "names": {}, "on": {}, "started": false, "limit": 75, "build": "preset", "pattern": Patterns.default_id(), "opt": {}, "swaps": {}}
	lswap.seen = {}
	Patterns.apply(String(lob.pattern))
	_ui_key = ""


func _open_directory() -> void:
	phase = "code"
	room_typed = ""
	rooms.clear()
	rooms_page = 0
	rooms_note = "部屋を探しています…"
	_refresh_rooms()
	_redraw()


func _page_rooms(step: int) -> void:
	rooms_page += step
	_ui_key = ""
	_redraw()


func _refresh_rooms() -> void:
	if rooms_request != null:
		return
	rooms_timer = 5.0
	rooms_request = HTTPRequest.new()
	add_child(rooms_request)
	rooms_request.timeout = 8.0
	rooms_request.request_completed.connect(_rooms_received)
	var url := relay.replace("wss://", "https://").replace("ws://", "http://").trim_suffix("/")
	if rooms_request.request(url + "/rooms?version=" + room_prefix) != OK:
		_rooms_received(-1, 0, [], PackedByteArray())


func _rooms_received(result: int, status: int, _headers, body: PackedByteArray) -> void:
	rooms_request.queue_free()
	rooms_request = null
	rooms_timer = 5.0
	if phase != "code":
		return
	rooms.clear()
	var data = JSON.parse_string(body.get_string_from_utf8()) if result == HTTPRequest.RESULT_SUCCESS and status == 200 else null
	if data is Dictionary and data.get("rooms") is Array:
		for row in data.rooms:
			var id := String(row.room)
			var code := id.trim_prefix(room_prefix)
			if id.begins_with(room_prefix) and code.length() == 4 and code.is_valid_int() and not row.started and int(row.n) in [1, 2, 3]:
				rooms.append({"name": String(row.names[0]).left(8) if row.names.size() else "客", "n": int(row.n), "code": code})
		rooms_note = "募集中の部屋はありません" if rooms.is_empty() else ""
	else:
		rooms_note = "一覧を取得できません。再試行します"
	rooms_page = mini(rooms_page, maxi(0, (rooms.size() - 1) / PAGE_SIZE))
	_ui_key = ""
	_redraw()


func _create_room(listed: bool) -> void:
	new_throne_room = build_mode == "throne" or throne_last
	new_room = true
	list_new_room = listed
	_net_join("%04d" % (randi() % 9000 + 1000))


func _net_join(code: String, from_list := false) -> void:
	room = code
	online = true
	spectator = false
	g = null
	_gen += 1
	busy = false
	phase = "lobby"
	_lob_reset()
	if net == null:
		net = Net.new()
		add_child(net)
		net.entry.connect(_on_entry)
		net.replay_begin.connect(_on_replay_begin)
		net.session_ready.connect(_on_net_ready)
		net.soft.connect(_on_soft_net)
		net.status_changed.connect(func(st):
			if online and phase != "lobby":
				if st == "closed":
					_toast("通信が切れました。自動でつなぎ直します")
				elif st == "open":
					_toast("再接続しました")
			if st == "unavailable":
				_net_leave()
				_open_directory()
				_toast("この部屋は募集を終了しました")
				return
			net_status = st
			if OS.has_environment("NET_LOG"):
				print("NETSTATUS ", st)
			_redraw())
	# 版が違う人どうしは同じ部屋にならない（部屋の名前に版を入れる）
	net.open(relay, room_prefix + code, cid, from_list)
	if _is_web():
		_js("history.replaceState(null,'','?room=%s')" % code)
		share_line = "招待リンク：" + _js("location.origin+location.pathname") + "?room=" + code + "　（C でコピー）"
	else:
		share_line = "みんなに部屋の番号 %s を伝える（Web 版でも同じ番号で入れる）" % code
	_redraw()


func _net_leave() -> void:
	online = false
	spectator = false
	net_wait = false
	if net != null:
		net.close()
	if _is_web():
		_js("history.replaceState(null,'',location.pathname)")
	room = ""


func _on_replay_begin() -> void:
	net_wait = false
	sent_n = -1
	close_throne()
	_lob_reset()
	_gen += 1
	busy = false
	g = null
	bld = null
	_build_close()
	last_decks = []
	series = {}
	who = [0, 1, 2, 3]


func _on_net_ready() -> void:
	_replaying = false
	net.send({"k": "here", "name": my_name, "listed": new_room and list_new_room})
	list_new_room = false
	if new_throne_room:
		if lob.seats.count("")==4 and not lob.started: net.send({"k":"opt","build":"throne"})
		new_throne_room=false
	elif new_room and (lob.seats as Array).count("") == 4 and not bool(lob.started):
		# 自分で作ったばかりの部屋：題の画面で選んでいたパターンと作り方を、部屋の最初の決まりにする
		_net_opt({"pattern": pattern, "build": build_mode})
	new_room = false
	if bool(lob.started):
		Tele.ui("back")
	if bool(lob.started) and throne!=null:
		throne.resume()
	elif bool(lob.started) and g != null:
		ev_i = g.events.size()
		busy = false
		_sync()
		phase = "over" if bool(g.s.over) else "play"
		_mark()
	elif bool(lob.started) and bld != null:
		phase = "build"
		_build_open()
	else:
		phase = "lobby"
		if net_seat >= 0 and not (lob.seats as Array).has(cid):
			net.send({"k": "sit", "seat": net_seat, "name": my_name})
	_redraw()


func _is_host() -> bool:
	for c in 4:
		var x := String(lob.seats[c])
		if x != "" and lob.on.has(x):
			return x == cid
	return false


func _humans() -> void:
	if not online or (g == null and bld == null):
		return
	for l in 4:
		var x := _owner(_glob(l))
		human[l] = x != "" and lob.on.has(x)
	if g != null:
		_mark()
		return
	# デッキ作りの途中で人が落ちた・戻った：ボットの席は「これでいく」を押さなくてよいので、ここで山が決まることがある
	if bld_view != null and is_instance_valid(bld_view):
		bld_view.seats_changed()
	if bld.finished(build_humans()):
		_build_done(_replaying)


## 席 c（共通の席）の人は切れたばかりで、戻るのを待っているか。待つ間は、親の画面もその席をボットとして動かさない
## （12-26 の試遊：山づくりの途中で開き直した人の山が、1秒で丸ごと組み直されていた）。決まりの状態ではないので、どの画面でも同じでなくてよい。
func coming_back(c: int) -> bool:
	if not online:
		return false
	var x := _owner(c)
	if x == "" or lob.on.has(x) or not away_at.has(x):
		return false
	return Time.get_ticks_msec() - int(away_at[x]) < (AWAY_BUILD_MS if g == null else AWAY_PLAY_MS)


func _nm(c: int, fallback: String) -> String:
	var x := String(lob.seats[c])
	if x == "":
		return fallback
	return String(lob.names.get(x, "客")).substr(0, 8)


func _on_entry(e: Dictionary, replay: bool) -> void:
	if OS.has_environment("NET_LOG"):
		print("ENT ", JSON.stringify(e).substr(0, 200), " act_n=", act_n, " phase=", phase)
	var from := String(e.get("from", ""))
	var d = e.get("d", {})
	if not (d is Dictionary):
		return
	_replaying = replay
	var k := String(d.get("k", ""))
	if from == "srv":
		if k == "left":
			if not replay:
				Tele.ui("left", {"seat": (lob.seats as Array).find(String(d.get("cid", "")))})
			lob.on.erase(String(d.get("cid", "")))
			away_at[String(d.get("cid", ""))] = Time.get_ticks_msec()
			lswap.drop(lob, String(d.get("cid", "")))
			_humans()
			_redraw()
		return
	lob.on[from] = true
	away_at.erase(from)
	if d.has("name") and String(d.name) != "":
		lob.names[from] = String(d.name).substr(0, 8)
	match k:
		"sit":
			if not bool(lob.started):
				var st := int(d.get("seat", -1))
				# 先に移動先を確かめる。同時に選んで先を越されても元の席を失わない。
				if st < -1 or st >= 4:
					return
				if st >= 0:
					var occupant := String(lob.seats[st])
					if occupant != "" and occupant != from and lob.on.has(occupant):
						if from == cid and not replay:
							_toast("先に座った人がいます。別の席を選んでください")
						return
				var old := (lob.seats as Array).find(from)
				if old >= 0:
					lob.seats[old] = ""
				if st >= 0:
					lob.seats[st] = from
				if old != st:
					lswap.drop(lob, from)      # 席を移った人の入れ替えの頼みは消す
				if not replay and net_autostart and _is_host() and 4 - (lob.seats as Array).count("") >= net_need:
					if Patterns.has(pattern_arg):
						net.send({"k": "opt", "pattern": pattern_arg})
					if build_arg in BUILDS:
						net.send({"k": "opt", "build": build_arg})
					net.send({"k": "start", "seed": randi() % 1000000 + 1})
		"opt":
			_lob_opt(from, d)
		"swap", "swap_ok", "swap_no", "shuffle":
			_swap_entry(from, d, replay)
		"wok":
			if not replay:
				_words_done()      # 「この箱のことば」を、全員が同じ時に閉じる
		"emo":
			var es := (lob.seats as Array).find(from)
			if not replay and bool(lob.started) and es >= 0 and phase == "play":
				_emo_show(_loc(es), int(d.get("i", -1)))
		"start":
			if not bool(lob.started) and (lob.seats as Array).has(from):
				lob.started = true
				_net_start(int(d.get("seed", 1)), replay)
		"throne":
			if throne!=null: throne.receive(from,d,replay)
		"act":
			if bool(lob.started) and (g != null or bld != null):
				_net_act(from, d, replay)
		"again":
			if throne!=null:
				if not (lob.seats as Array).has(from): return
				if bool(d.get("keep",false)):
					if throne.game.phase=="over": open_throne(int(d.seed),replay)
					return
				close_throne()
			if bool(lob.started) and bool(d.get("keep", false)):
				# 同じ山で、もう一戦（席もそのまま）
				if g != null and bool(g.s.over) and last_decks.size() == 4:
					if series.is_empty():
						_net_rematch(int(d.get("seed", 1)), replay)
					elif int(series.i) < _series_last() and _two_vote(from):
						_series_next(replay)
			elif bool(lob.started) and (g == null or bool(g.s.over)):
				lob.started = false
				g = null
				bld = null
				series = {}
				who = [0, 1, 2, 3]
				_build_close()
				_clear_table()      # 前の試合の手札・駒を片づける（待ち合わせの画面の下に残って透けないように）
				busy = false
				if not replay:
					phase = "lobby"
	_humans()
	if phase == "lobby":
		_ui_key = ""      # 親が替わる・パターンが替わると、待ち合わせのボタンも変わる
	if not replay:
		_redraw()


## 記録しない合図（net.gd の soft）が届いた：送った人の印 → 共通の席（座っていなければ -1）に直して _on_soft へ。
func _on_soft_net(from: String, kind: String, data: Dictionary) -> void:
	if not online or from == cid:
		return
	_on_soft((lob.seats as Array).find(from), kind, data)


## 記録しない合図を受ける口（ほかの持ち場も、この名前で決め打ちで使う）。from_seat＝**共通の席**（0・1＝チーム1、2・3＝チーム2。座っていない人は -1）。
## 見た目だけに使う。ルールの状態（g.s・bld）を変えない。送るのは net.send_soft(kind, data)（ひとり用・つながっていないときは何もしない）。
func _on_soft(from_seat: int, kind: String, data: Dictionary) -> void:
	if phase == "play" and g != null:
		_touch_soft(from_seat, kind, data)


## 対戦の「触っている札」の合図（touch.gd）。
func _touch_soft(from_seat: int, kind: String, data: Dictionary) -> void:
	if kind == "touch" and touch != null:
		touch.receive(from_seat, data)


func _net_start(sd: int, replay: bool) -> void:
	who = [0, 1, 2, 3]
	series = {}
	c_me = (lob.seats as Array).find(cid)
	spectator = c_me < 0
	if spectator:
		c_me = 0
	var perm: Array = []
	for c in 4:
		perm.append(_loc(c))
	game_limit = int(lob.get("limit", 75))
	seat_names = [_nm(_glob(0), "席1") if spectator else "あなた", _nm(_glob(1), "相方"), _nm(_glob(2), "敵A"), _nm(_glob(3), "敵B")]
	over_hint = "R：同じ山でもう一戦　／　Y：待ち合わせへ戻る　／　T：部屋を出る"
	for l in 4:
		var x := String(lob.seats[_glob(l)])
		human[l] = x != "" and lob.on.has(x)
	var mode := String(lob.get("build", "preset"))
	if mode=="throne":
		open_throne(sd,replay)
		return
	# この部屋のパターンに切り替える（どの画面でも、部屋の記録どおりの同じ値）
	_use_pattern(String(lob.get("pattern", "")))
	if not Patterns.builds_of(game_pattern).has(mode):
		mode = "preset"
	if not replay:
		_words_ask(mode)
	if mode != "preset":
		_begin_build(sd, mode, replay)
		return
	var decks: Array = []
	var ps: Array = Cards.presets()
	for l in 4:
		decks.append(String(ps[(_glob(l) % 2) % ps.size()]))
	my_deck = String(decks[0])
	bld_kind = "preset"
	last_decks = decks
	_begin_game(sd, decks, perm, replay)


## オンライン：同じ山・同じ席で、もう一戦。
func _net_rematch(sd: int, replay: bool) -> void:
	var perm: Array = []
	for c in 4:
		perm.append(_loc(c))
	for l in 4:
		var x := String(lob.seats[_glob(l)])
		human[l] = x != "" and lob.on.has(x)
	_begin_game(sd, last_decks, perm, replay)


## 構築の行動が中継から届いた（共通の席で書いてある）。
func _net_build_act(from: String, d: Dictionary, replay: bool) -> void:
	if from == cid:
		sent_n = -1
	var n := int(d.get("n", -1))
	if n >= 0 and n != act_n:
		return
	var src = d.get("a", {})
	if not (src is Dictionary) or not src.has("k"):
		return
	var a := {"k": String(src.k)}
	for key in ["seat", "i", "to", "uid", "with", "give", "take", "left", "v"]:
		if src.has(key):
			a[key] = String(src[key]) if (key == "to" and src[key] is String) else int(src[key])      # 二番勝負の置き場（to）は名前
	for key in ["cid", "text", "id", "say"]:
		if src.has(key):
			a[key] = String(src[key])
	for key in ["on", "all", "show"]:
		if src.has(key):
			a[key] = bool(src[key])
	var c := int(a.get("seat", -1))
	if c < 0 or c > 3:
		return
	# 人が座っている席は、その人の行動だけ通す（落ちている席・空席はボットとして親が動かす）
	var owner := _owner(c)
	if owner != "" and lob.on.has(owner) and owner != from:
		return
	var ok := _apply_build(a, replay)
	if OS.has_environment("NET_LOG"):
		print("BACT ", JSON.stringify(src), " n=", n, " ok=", ok, " ", (bld.digest() if bld != null else "done"))


func _net_act(from: String, d: Dictionary, replay: bool) -> void:
	if g == null:
		_net_build_act(from, d, replay)
		return
	if from == cid and net_wait:
		net_wait = false
		if not replay:
			_mark()
	var n := int(d.get("n", -1))
	if n >= 0 and n != act_n:
		return
	var src = d.get("a", {})
	if not (src is Dictionary) or not src.has("k"):
		return
	var a := {"k": String(src.k)}
	for key in ["hi", "uid", "seat", "target", "team", "n"]:
		if src.has(key):
			a[key] = int(src[key])
	if src.has("on"):
		a["on"] = bool(src.on)
	if src.has("down"):
		a["down"] = bool(src.down)
	if src.has("what"):
		a["what"] = String(src.what)
	if a.has("seat"):
		var c := int(a.seat)
		if c < 0 or c > 3:
			return
		# 人が座っている席は、その人の行動だけ通す（落ちている席・空席はボットとして親が動かす）
		var owner := _owner(c)
		if owner != "" and lob.on.has(owner) and owner != from:
			return
		a["seat"] = _loc(c)
	if a.has("target"):
		a["target"] = _flip_t(int(a.target))
	if a.has("team"):
		a["team"] = int(a.team) ^ (1 if c_me >= 2 else 0)
	var ok := _apply(a, replay)
	if OS.has_environment("NET_LOG"):
		print("ACT ", JSON.stringify(src), " n=", n, " ok=", ok, " ", _digest())
	if not replay and auto_me and bool(g.s.over):
		_net_report()


## どの画面でも同じになるはずの、試合の要約（共通の席の順）。
func _digest() -> String:
	var out: Array = [act_n, _glob(int(g.s.turn_team) * 2) / 2]
	for c in 4:
		var l := _loc(c)
		out.append("%s/%d" % ["".join(g.s.seats[l].hand).md5_text().substr(0, 4), (g.s.seats[l].deck as Array).size()])
		if Charm.on(g):
			out.append(Charm.up(g, l))
	for tc in 2:
		var tm: Dictionary = g.s.teams[_loc(tc * 2) / 2]
		var us: Array = []
		for u in tm.board:
			us.append("%d:%d/%d" % [int(u.uid), int(u.atk), int(u.hp)])
		out.append("L%d M%d [%s]" % [int(tm.life), int(tm.mana), ",".join(us)])
	return " ".join(out.map(func(x): return str(x)))


## 試験用：決着したら、どの画面でも同じになるはずの数字を出して終わる。
func _net_report() -> void:
	if not series.is_empty() and int(series.i) < _series_last():
		if String(series.get("type", "")) == "two":
			net.send({"k": "again", "keep": true, "seed": 1})      # 二番勝負：全員が「2戦目へ」を押すと進む
		elif _is_host():
			net.send({"k": "again", "keep": true, "seed": 1})      # 総当たり：次の試合へ
		return
	var t0 := _loc(0) / 2     # 共通のチーム1が、この画面のどちらか
	var w := int(g.s.winner)
	print("NET ok=true seat=%d winner_team=%d life=%d,%d acts=%d turns=%d pattern=%s" % [c_me, (w ^ t0) if w >= 0 else -1, int(g.s.teams[t0].life), int(g.s.teams[1 - t0].life), act_n, int(g.s.turn_no), game_pattern])
	await get_tree().create_timer(1.0).timeout
	get_tree().quit()


func _net_sit(c: int) -> void:
	if net == null or net.status != "open" or bool(lob.started):
		return
	var cur := String(lob.seats[c])
	if cur == cid:
		net.send({"k": "sit", "seat": -1, "name": my_name})
	elif cur == "" or not lob.on.has(cur):
		net.send({"k": "sit", "seat": c, "name": my_name})
	elif not (lob.seats as Array).has(cid):
		_toast("先に空いた席に座ると、%s に入れ替えを頼める" % String(lob.names.get(cur, "客")).substr(0, 8))
	elif String(lob.get("swaps", {}).get(cid, "")) == cur:
		net.send({"k": "swap_no", "req": cid})      # 頼んだ席をもう一度押す：取り消す
	else:
		net.send({"k": "swap", "seat": c})
		_toast("%s に入れ替えを頼んだ（15 秒）" % String(lob.names.get(cur, "客")).substr(0, 8))
	sfx.play("pick")


# ---- デッキ作りの時間切れ（部屋のつまみ build_min。時計は build_clock.gd、残りの埋め方は build.gd の timeup）
## 部屋のつまみ build_min（分・0＝なし）。部屋の設定（f-swap の room_opts）→ パターンの上書き の順に読む。
func _build_min() -> float:
	if build_min_arg >= 0.0:
		return build_min_arg
	var over: Dictionary = Patterns.apply(game_pattern)
	var v = over.get("build_min", 0)
	if online:
		v = lob_opt("build_min", v)
	var rm := int(RoomOpts.clean(cur_room_opts()).build_min)      # 部屋のつまみ（-1＝作り方の既定＝上のまま）
	if rm >= 0:
		v = rm
	return float(v) if (v is float or v is int) else 0.0


## 時計が 0 になった：親の画面（ひとり用は自分）が1回だけ「時間切れ」を流す。ほかの画面は待つ（届けば全員同じ山になる）。
func _build_timeup() -> void:
	if bld == null or spectator:
		bclock.sent = true
		return
	if online and not _is_host():
		return
	if _submit_build({"k": "timeup", "seat": c_me}, false):
		bclock.sent = true


## 構築の画面が読む：デッキ作りの残り秒数（時計なしは -1）。
func build_left() -> float:
	return bclock.left()


# ---- 待ち合わせ：席の入れ替えの頼み・くじ（ルールは lobby_swap.gd）
func _swap_entry(from: String, d: Dictionary, replay: bool) -> void:
	var res: Dictionary = lswap.apply(lob, from, d, _host_cid())
	if not bool(res.get("ok", false)):
		if not replay and from == cid and String(d.k) == "swap_ok":
			_toast("入れ替えられなかった（相手が席を移った）")
		return
	if replay:
		return
	lswap.note(d, from)
	match String(d.k):
		"swap":
			if String(lob.swaps.get(from, "")) == cid:
				sfx.play("bell")
		"swap_ok":
			if from == cid or String(d.get("req", "")) == cid:
				_toast("席を入れ替えた")
				sfx.play("place")
		"swap_no":
			if String(d.get("req", "")) == cid and from != cid:
				_toast("%s は今の席のままにした" % String(lob.names.get(from, "客")).substr(0, 8))
		"shuffle":
			_toast("くじで席を決めた")
			sfx.play("deal")


## 頼まれている人の答え（ok＝入れ替える）。
func _swap_answer(req: String, ok: bool) -> void:
	if net == null or net.status != "open" or bool(lob.started):
		return
	net.send({"k": "swap_ok" if ok else "swap_no", "req": req})
	lswap.seen.erase(req)
	_ui_key = ""
	_redraw()


## くじで席を決める（パターンを選ぶ人だけ）。押すたびに新しい種。
func _swap_shuffle() -> void:
	if not can_pick() or (lob.seats as Array).count("") == 4:
		return
	net.send({"k": "shuffle", "seed": randi() % 1000000 + 1})


## 毎コマ：頼みの期限（15 秒）。板の出し入れが変わったらボタンを組み直す。
var _swap_shown := ""
func _swap_tick() -> void:
	if net == null or net.status != "open":
		return
	var back: Dictionary = lswap.tick(lob, cid)
	if not back.is_empty():
		net.send(back)
	var asked: String = lswap.asked_by(lob, cid)
	var key := asked + "|" + str(lswap.left_sec(asked) if asked != "" else 0)
	if key != _swap_shown:
		if asked != _swap_shown.get_slice("|", 0):
			_ui_key = ""
		_swap_shown = key
		lay_over.queue_redraw()


## 入れ替えの板の四角（席の上）。
func swap_rect() -> Rect2:
	return Rect2(roundf(sz.x * 0.5 - 420.0), 420.0, 840.0, 258.0)


func _swap_draw(ci: CanvasItem) -> void:
	if phase != "lobby" or not online:
		return
	var req: String = lswap.asked_by(lob, cid)
	if req == "":
		return
	var a := (lob.seats as Array).find(req)
	var b := (lob.seats as Array).find(cid)
	if a < 0 or b < 0:
		return
	lswap.draw_panel(ci, look, Rect2(Vector2.ZERO, sz), swap_rect(), String(lob.names.get(req, "客")).substr(0, 8), b / 2, a / 2, lswap.left_sec(req))


func _net_start_ask() -> void:
	if net == null or net.status != "open" or bool(lob.started):
		return
	if not (lob.seats as Array).has(cid):
		_toast("先に席を選ぶ")
		return
	net.send({"k": "start", "seed": randi() % 1000000 + 1})


## 待ち合わせの席の札に出す文（[上の行, 名前, 自分の席か]）。
func lobby_text(c: int) -> Array:
	var x := String(lob.seats[c])
	var top := "チーム%d" % (c / 2 + 1)
	if String(lob.get("build", "preset")) == "swap":
		# 二番勝負：2戦目の相方（輪の右どなり。チーム1の1人目＋チーム2の2人目、チーム1の2人目＋チーム2の1人目）
		var m2 := String(lob.seats[two_mate2(c)])
		top += "　2戦目は %s と" % (String(lob.names.get(m2, "客")).substr(0, 8) if m2 != "" else "席%d" % (two_mate2(c) + 1))
	if lob.build=="throne": top="第%d席　個人戦"%(c+1)
	if String(lob.get("build", "preset")) == "preset":
		top += "　" + _lobby_deck(c)
	if x == "":
		return [top, "空き（ボットが入る）", false]
	var nm := String(lob.names.get(x, "客"))
	if not lob.on.has(x):
		return [top, "切断中（座れます）", false]
	var sw: Dictionary = lob.get("swaps", {})
	if x != cid and String(sw.get(cid, "")) == x:
		top += "　入れ替えを頼んだ…（押すと取り消す）"
	elif x != cid and String(sw.get(x, "")) == cid:
		top += "　入れ替えを頼まれている"
	elif x != cid and (lob.seats as Array).has(cid) and not bool(lob.started):
		top += "　押すと入れ替えを頼む"
	return [top, nm + ("（あなた）" if x == cid else ""), x == cid]


func _copy_invite() -> void:
	var code := room
	_js("window.r2copy=''; try { navigator.clipboard.writeText(location.href).then(()=>window.r2copy='ok',()=>window.r2copy='failed') } catch { window.r2copy='failed' }; void 0")
	for i in 20:
		await get_tree().create_timer(0.1).timeout
		if phase != "lobby" or room != code:
			return
		var result := _js("window.r2copy")
		if result == "ok":
			_toast("リンクをコピーした")
			return
		if result == "failed":
			break
	_toast("コピーを確認できません。部屋番号 %s を友達に伝えてください" % code)


func _key_net(k: int) -> void:
	if phase == "code":
		if k >= KEY_0 and k <= KEY_9 and room_typed.length() < 4:
			room_typed += str(k - KEY_0)
		elif k >= KEY_KP_0 and k <= KEY_KP_9 and room_typed.length() < 4:
			room_typed += str(k - KEY_KP_0)
		elif k == KEY_BACKSPACE:
			room_typed = room_typed.substr(0, maxi(0, room_typed.length() - 1))
		elif k == KEY_N:
			_create_room(true)
			return
		elif (k == KEY_ENTER or k == KEY_KP_ENTER) and room_typed.length() == 4:
			_net_join(room_typed)
			return
		elif k == KEY_ESCAPE:
			phase = "title"
		_redraw()
		return
	match k:
		KEY_ESCAPE, KEY_T:
			_net_leave()
			phase = "title"
		KEY_ENTER, KEY_KP_ENTER:
			_net_start_ask()
		KEY_G:
			if net != null and net.status == "open" and not bool(lob.started):
				var cur := int(lob.get("limit", 75))
				net.send({"k": "opt", "limit": LIMITS[(LIMITS.find(cur) + 1) % LIMITS.size()]})
		KEY_D:
			# デッキの作り方：この部屋のパターンで出来るものと、玉座戦を順に
			var bs := _lobby_builds()
			_net_opt({"build": bs[(bs.find(String(lob.get("build", "preset"))) + 1) % bs.size()]})
		KEY_P:
			pick_open()
		KEY_B:
			_key_bgm()
		KEY_1, KEY_2, KEY_3, KEY_4:
			_net_sit(k - KEY_1)
		KEY_C:
			if _is_web():
				_copy_invite()
			else:
				DisplayServer.clipboard_set(room)
				_toast("部屋の番号をコピーした")
		KEY_N:
			if _is_web():
				var nm := _js("prompt('名前（8文字まで）','')||''").strip_edges().substr(0, 8)
				if nm != "":
					my_name = nm
					_js("localStorage.setItem('r2v2name',%s)" % JSON.stringify(nm))
					var st := (lob.seats as Array).find(cid)
					net.send({"k": "sit", "seat": st, "name": my_name} if not bool(lob.started) else {"k": "here", "name": my_name})
	_redraw()
