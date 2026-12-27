extends Node2D
## 描き方を外から渡せる小さな部品（案内・ボタン・ログなど）。
var draw_fn: Callable


func _draw() -> void:
	if draw_fn.is_valid():
		draw_fn.call(self)
