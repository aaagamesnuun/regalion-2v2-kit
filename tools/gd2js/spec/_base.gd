extends RefCounted
## flow.gd が使う土台のクラス。

const KIND := "base"
const TABLE := {"a": 1, "b": [1, 2]}
enum Mode { SLOW, FAST = 5, LAST }
static var made := 0
static var log: Array = []

var n := 1
var f := 2.0
var name_ := "b"
var items: Array = []


func _init() -> void:
	made += 1
	log.append("init base")


static func _static_init() -> void:
	log.append("static base")


static func twice(x: int) -> int:
	return x * 2


static func kind() -> String:
	return "K" + KIND


func hello(who: String = "you", times: int = 1) -> String:
	return "%s:%s:%d" % [name_, who, times]


func calc(x: float) -> float:
	return x * f


func chain() -> String:
	return "[" + hello("chain") + "]"


func bump() -> int:
	n += 1
	return n
