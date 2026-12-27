extends RefCounted
## RandomNumberGenerator（PCG32）と、ふつうの山の切り方。


static func run() -> Array:
	var out: Array = []
	for sd in [0, 1, 7936, 123456789, 4294967296, -5]:
		var rng := RandomNumberGenerator.new()
		rng.seed = sd
		var a: Array = []
		for i in 30:
			a.append(rng.randi_range(0, 4))
			a.append(rng.randi_range(1, 4))
			a.append(rng.randi_range(-10, 1000000))
			a.append(rng.randi())
			a.append(rng.randf())
			a.append(rng.randf_range(-1.0, 2.5))
			a.append(rng.randi_range(3, 3))
		out.append(["pcg %d" % sd, a])
	return out
