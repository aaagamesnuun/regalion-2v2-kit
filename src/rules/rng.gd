extends RefCounted
## 決まった種から同じ列が出る乱数（xorshift32）。状態は 32bit の整数1つなので、写し・保存・通信でそのまま運べる。
## ゲームの中身（山札・ランダムな効果・ボットの選択）は全部これを使う。見た目と音は Godot の乱数でよい。

var s: int = 1


func _init(seed_value: int = 1) -> void:
	s = mix(seed_value)


## どんな整数からでも 0 でない 32bit の状態を作る。
static func mix(v: int) -> int:
	var x := (v * 2654435761 + 0x9E3779B9) & 0xFFFFFFFF
	x ^= x >> 16
	x = (x * 0x45D9F3B) & 0xFFFFFFFF
	x ^= x >> 16
	return x if x != 0 else 1


static func step(x: int) -> int:
	x ^= (x << 13) & 0xFFFFFFFF
	x ^= x >> 17
	x ^= (x << 5) & 0xFFFFFFFF
	return x & 0xFFFFFFFF


func next() -> int:
	s = step(s)
	return s


## 0 以上 n 未満。
func below(n: int) -> int:
	return (next() >> 3) % n if n > 0 else 0


func rangei(a: int, b: int) -> int:
	return a + below(b - a + 1)


func unit() -> float:
	return float(next()) / 4294967296.0


func shuffle(arr: Array) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := below(i + 1)
		var t = arr[i]
		arr[i] = arr[j]
		arr[j] = t


func pick(arr: Array):
	return arr[below(arr.size())]
