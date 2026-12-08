class_name ResourceGenSettings
extends Resource
## All numbers for the resource distribution. Three levels per resource:
## index 0 = Poor, 1 = Medium, 2 = Rich (like GameConfig.Level).
## Values from the original (reconstructed by klei1984/max).

@export var raw: Array[ResourceLevel] = []
@export var fuel: Array[ResourceLevel] = []
@export var gold: Array[ResourceLevel] = []

## Distance of the mixed patches (raw material + fuel at the same spot).
## Index = level of raw material + level of fuel (0–4), the richer, the denser.
@export var mixed_separation := PackedInt32Array([49, 44, 40, 36, 33])

@export_group("Formvariation")
## The spread of a patch varies by ± this value
@export_range(0, 3) var diffusion_variation := 1
## Patches are stretched up to this factor in x or y direction (1 = always round)
@export_range(1.0, 2.0) var max_stretch := 1.4
