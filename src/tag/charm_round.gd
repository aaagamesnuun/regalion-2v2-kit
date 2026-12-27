extends Node2D
## 触れたチャームの、立体の丸い札：枠の口とチャームが、いっしょに傾く（ほかの札の、触れたときの窓と同じ役目）。

const Charm = preload("charm.gd")
const Charm3D = preload("charm3d.gd")
const Cap = preload("charm_cap.gd")

var now := ""
var t := 0.0
var look := Vector2.ZERO
var _bowl
var _ch


func show_at(cid: String, c: Vector2, r: float, dt: float) -> void:
	var d := Charm.deck_of(cid)
	if d != now:
		clear()
		now = d
		_bowl = Cap.new()
		_bowl.setup(cid, 2)
		add_child(_bowl)
		_ch = Charm3D.new()
		_ch.setup(cid, 320, Viewport.MSAA_2X)
		_ch.shade = 1.0
		add_child(_ch)
		t = 0.0
		look = Vector2(-0.9, 0.0)
	t += dt
	var k := 1.0 + 0.10 * maxf(0.0, 1.0 - t / 0.14)
	look = look.lerp(Vector2(0.42 * sin(t * 1.3), 0.10 * sin(t * 0.9)), 1.0 - exp(-dt * 8.0))
	position = c
	_bowl.r = r / 1.03 * k
	_bowl.turn = Charm3D.facing(look * 0.45)
	_bowl.lay()
	_ch.px = r * 2.0 * Charm3D.IN_COIN * k
	_ch.yaw = look.x
	_ch.pitch = look.y
	_ch.lay()


func clear() -> void:
	if now == "":
		return
	now = ""
	for n in [_bowl, _ch]:
		n.queue_free()
