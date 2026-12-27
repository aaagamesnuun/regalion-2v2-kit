extends RefCounted
## デッキ作りの残り時間（部屋のつまみ build_min。分・0＝なし）。時計は画面ごと（ルールには使わない）。
## 0 になったら、卓が親の画面から {k:"timeup"} を1回だけ流す（build.gd が全員ぶん自動で決める＝どの画面でも同じ山）。

const RED_SEC := 60.0

var limit_s := 0.0
var t0 := 0
var sent := false


func start(minutes: float) -> void:
	limit_s = maxf(0.0, minutes) * 60.0
	t0 = Time.get_ticks_msec()
	sent = false


func stop() -> void:
	limit_s = 0.0


func on() -> bool:
	return limit_s > 0.0


## 残りの秒数（時計なしは -1）。
func left() -> float:
	if limit_s <= 0.0:
		return -1.0
	return maxf(0.0, limit_s - float(Time.get_ticks_msec() - t0) / 1000.0)


## 時間切れを流すときか（まだ流していない）。
func due() -> bool:
	return limit_s > 0.0 and not sent and left() <= 0.0


## 出す字（「残り 9:59」）。
static func text(sec: float) -> String:
	var s := int(ceil(sec))
	return "残り %d:%02d" % [s / 60, s % 60]
