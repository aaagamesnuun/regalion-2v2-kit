extends RefCounted
## ヘッドレステストの件数と失敗箇所をまとめる。

var ok := 0
var fail := 0


func check(passed: bool, label: String) -> void:
	if passed:
		ok += 1
	else:
		fail += 1
		print("FAIL ", label)


func finish(name: String) -> int:
	print("TEST %s ok=%d fail=%d" % [name, ok, fail])
	return 0 if fail == 0 else 1
