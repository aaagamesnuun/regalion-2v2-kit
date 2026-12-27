extends Node2D
## 題の画面の、丸い札（相方チャーム）の説明の板。PC は触れている間だけ、スマホは押すと出て、どこかを押すと消える。
## 持ち主は home_view.gd（PC）と phone.gd（スマホ）。板の形は、山づくりと試合の説明と同じ（mate_view.gd の detail）。

const Charm = preload("charm.gd")
const Charm3D = preload("charm3d.gd")
const MateView = preload("mate_view.gd")

var look
var live: Callable            # いま出してよい画面か
var id := ""
var w := 0.0
var _face: Node2D             # 丸い札の層（油絵の絵なので、なめらかに縮めて描く）


func setup(look_, live_: Callable) -> void:
	look = look_
	live = live_
	_face = Node2D.new()
	Charm3D.soft(_face)
	add_child(_face)
	draw.connect(func():
		if shown():
			MateView.detail(look, self, Vector2.ZERO, w, _d()))
	_face.draw.connect(func():
		if shown():
			Charm3D.coin(_face, id, MateView.DETAIL_C, MateView.DETAIL_R))


func shown() -> bool:
	return id != "" and bool(live.call())


## "" で消す。at＝左上・w＝幅・k＝拡大（スマホは大きく）。変わったら true
func put(id_: String, at: Vector2 = Vector2.ZERO, w_: float = 0.0, k: float = 1.0) -> bool:
	if id_ == id:
		return false
	id = id_
	w = w_
	position = look.snap(at)
	scale = Vector2.ONE * k
	queue_redraw()
	_face.queue_redraw()
	return true


## 板の場所（親の座標）。試験が見る
func rect() -> Rect2:
	return Rect2(position, MateView.detail(look, self, Vector2.ZERO, w, _d(), false).size * scale)


func _d() -> Dictionary:
	return {"id": id, "head": "チャーム", "text": Charm.text_mate(id), "foot": "この中の4つが、1人に1つずつ出る。"}
