extends RefCounted
## 五色と、役者（絵 ink）ごとの色。決まりの正は design/formats/colors.md、表は design/pools/colors.json の写し（tests/test_colors.gd が一致を確かめる）。
## 色はどの箱でも同じ役者なら同じ。画面・ルールはここをじかに読まず、cards.gd の口（Cards.color・color_mark…）を使う。
## hue は紺の地で読める明るさへ寄せた色味（colors.json の hue が出発点）。盤で意味のある色
## （攻撃＝琥珀・体力と敵＝赤・マナと味方＝水色・動かせる＝緑）より彩度を落とし、色相もずらしてある。見分けは紋の字が主。

const LIST := [
	{"id": "r", "name": "赤", "mark": "火", "hue": Color("d9826a")},
	{"id": "u", "name": "青", "mark": "水", "hue": Color("8f9df0")},
	{"id": "g", "name": "緑", "mark": "森", "hue": Color("7fb08c")},
	{"id": "p", "name": "紫", "mark": "墓", "hue": Color("c084dc")},
	{"id": "y", "name": "黄", "mark": "空", "hue": Color("d6cf62")},
]
## 札の枠と名前の帯の色。字が無くても見分けられるよう、hue より鮮やかに離してある。
const EDGE := {"r": Color("e8694a"), "u": Color("5b8cf5"), "g": Color("46b56b"), "p": Color("b56be6"), "y": Color("ead04a"), "": Color("bdb8a8")}
const ORDER := ["r", "u", "g", "p", "y"]
const BY_INK := {
	"r": ["k705", "k801", "k723", "k701", "k704", "k888", "k501", "k575", "k546", "k506", "k729", "k510", "k846", "k812", "k826", "k600"],
	"u": ["k716", "k854", "k509", "k624", "k619", "k641", "k541", "k514", "k622", "k502", "k607", "k508", "k590", "k887", "k721", "k631"],
	"g": ["k714", "k719", "k571", "k724", "k588", "k823", "k867", "k516", "k711", "k884", "k545", "k639", "k634", "k505", "k725", "k609"],
	"p": ["k849", "k850", "k876", "k820", "k858", "k503", "k863", "k821", "k815", "k819", "k833", "k871", "k808", "k902", "k828", "k563"],
	"y": ["k708", "k709", "k578", "k905", "k507", "k581", "k728", "k710", "k517", "k651", "k633", "k843", "k599", "k720", "k722", "k591"],
	"": ["k861", "k715", "k818", "k717", "k718", "k646", "k713", "k605", "k561", "k613", "k585", "k866", "k807", "k727", "k872", "k841", "k840", "k627", "k587", "k562"],
}

static var _of: Dictionary = {}
static var _sets: Dictionary = {}


static func of_ink(ink: String) -> String:
	if _of.is_empty():
		for c in BY_INK:
			for k in BY_INK[c]:
				_of[k] = c
	return String(_of.get(ink, ""))


static func get_def(c: String) -> Dictionary:
	var i := ORDER.find(c)
	return LIST[i] if i >= 0 else {}


## 五色から n 色を選ぶ組み合わせ全部（n＝2 なら 10 通り。ORDER の順）。
static func sets(n: int) -> Array:
	n = clampi(n, 0, ORDER.size())
	if not _sets.has(n):
		var out: Array = []
		for bits in range(1 << ORDER.size()):
			var one: Array = []
			for i in ORDER.size():
				if bits & (1 << i):
					one.append(ORDER[i])
			if one.size() == n:
				out.append(one)
		out.sort_custom(func(a, b):
			for i in a.size():
				if a[i] != b[i]:
					return ORDER.find(a[i]) < ORDER.find(b[i])
			return false)
		_sets[n] = out
	return _sets[n]


static func sorted(cols: Array) -> Array:
	return ORDER.filter(func(c): return cols.has(c))
