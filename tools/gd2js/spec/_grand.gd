extends "_child.gd"
## flow.gd が使う孫のクラス（super() と super.別の名前()）。


func _init() -> void:
	super()
	name_ = "g"
	log.append("init grand")


static func kind() -> String:
	return "grand of " + super()


func hello(who: String = "me too", times: int = 3) -> String:
	return "<" + super(who, times) + ">"


func calc(x: float) -> float:
	return super(x) + super.calc(1) + 0.5


func plain() -> Array:
	return [super.hello("p"), super.hello(), hello("p"), super.only_child(), super.bump() + super.bump(), n]
