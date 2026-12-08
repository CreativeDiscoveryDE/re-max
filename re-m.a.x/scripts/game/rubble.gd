class_name Rubble
extends RefCounted
## Scrap: remains when a unit or a building is destroyed (original SMLRUBLE /
## LRGRUBLE). You can drive over it, but not build there. A bulldozer clears it and
## gets the resources inside it – half the build cost plus whatever was loaded.

var cell := Vector2i.ZERO              # top left cell
var size := 1                          # 1 = small heap, 2 = large (2×2, from buildings)
var amount := 0                        # resources inside
var variant := 0                       # which image (rolled)


## All cells the heap covers.
func cells() -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for y in size:
		for x in size:
			result.append(cell + Vector2i(x, y))
	return result


func to_dict() -> Dictionary:
	return {"cell": SaveCodec.vec(cell), "size": size, "amount": amount, "variant": variant}

