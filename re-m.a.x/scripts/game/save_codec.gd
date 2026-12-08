class_name SaveCodec
extends RefCounted
## Small helpers for save games: JSON knows no vectors and stores all numbers as
## decimals – here they are converted back and forth.


static func vec(v: Vector2i) -> Array:
	return [v.x, v.y]


static func to_vec(a: Array) -> Vector2i:
	return Vector2i(int(a[0]), int(a[1]))


static func vecs(list: Array) -> Array:
	return list.map(func(v: Vector2i) -> Array: return [v.x, v.y])


static func to_vecs(list: Array) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for a: Array in list:
		result.append(to_vec(a))
	return result


## Dictionary with numbers as values (from JSON: float) back to integers, e.g. {"tank": 3}.
static func to_int_dict(d: Dictionary) -> Dictionary:
	var result := {}
	for key in d:
		result[key] = int(d[key])
	return result
