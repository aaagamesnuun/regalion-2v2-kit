extends "_base.gd"
## flow.gd が使う子のクラス。

const EXTRA := 3


func _init() -> void:
	name_ = "c"
	log.append("init child")


static func _static_init() -> void:
	log.append("static child")


static func kind() -> String:
	return "child"


func hello(who: String = "me", times: int = 2) -> String:
	return super(who, times) + "!"


func only_child() -> int:
	return EXTRA
