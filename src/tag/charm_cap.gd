extends Node2D
## ガチャのカプセル1つ（丸ごと・上のガラス・下の受け皿）。受け皿の口を手前へ向けると、丸い札の枠になる（Charm3D.facing）。
## 1枚の板の上で、球・帯・口を計算して描く（frames/charm3d/capsule.gdshader）。

const Charm = preload("charm.gd")
const Charm3D = preload("charm3d.gd")
const SKIN := preload("res://src/tag/frames/charm3d/capsule.gdshader")

var r := 100.0                  # 球の半径（帯は 1.03 倍）
var turn := Basis.IDENTITY      # 向き（物 → 見ている側。x 右・y 上・z 手前）
var dim := 1.0
var hot := 0.0
var fade := 1.0


## part 0＝丸ごと　1＝上のガラス　2＝下の受け皿／side 0＝全部　1＝奥だけ　2＝手前の外の壁だけ
func setup(cid: String, part: int = 0, side: int = 0) -> void:
	var d := Charm.deck_of(cid)
	material = ShaderMaterial.new()
	material.shader = SKIN
	material.set_shader_parameter("pic", Charm3D.tex("capsule"))
	material.set_shader_parameter("bowl", Charm3D.tex("shell_" + d))
	var t := Charm3D.tint(cid)
	material.set_shader_parameter("tint", Vector3(t.r, t.g, t.b))
	material.set_shader_parameter("part", part)
	material.set_shader_parameter("side", side)


## 変えた値を絵に出す（毎コマ呼ぶ）。
func lay(on: bool = true) -> void:
	visible = on and r > 1.0 and fade > 0.003
	if not visible:
		return
	material.set_shader_parameter("rot", turn)
	material.set_shader_parameter("px", r * maxf(0.2, get_global_transform_with_canvas().get_scale().x))
	material.set_shader_parameter("dim", dim)
	material.set_shader_parameter("hot", hot)
	modulate.a = fade
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(-r * 1.1, -r * 1.1, r * 2.2, r * 2.2), Color.WHITE)
