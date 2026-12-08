class_name Combat
extends RefCounted
## Combat as in the original (klei1984/max: UnitsManager_GetAttackDamage, Access_IsWithinAttackRange,
## UnitInfo::UpdateInfoDisplay, Paths): target kinds, range, damage, shot, area damage,
## return fire and attack order – no randomness. Signals are sent by the match (MatchState.unit_hit …).

## Only these may attack a submarine (original: Access_IsValidAttackTargetTypeEx)
const SUBMARINE_HUNTERS := ["ground_attack_plane", "submarine", "corvette", "alien_attack_plane", "sea_mine"]

var _ref: WeakRef                   # the match (weak: it holds us, we do not hold it)
var _m: MatchState:
	get:
		return _ref.get_ref()


func _init(match_state: MatchState) -> void:
	_ref = weakref(match_state)


func is_enemy(a: UnitState, b: UnitState) -> bool:
	return a != null and b != null and a.team != b.team


## May the weapon hit this target at all? Target kind of the weapon (WeaponData.targets) plus
## the special rules of the original (Access_IsValidAttackTargetTypeEx / ...TargetEx):
##   - the submarine can only be attacked by bomber, submarine, corvette, alien aircraft and sea mines
##   - submarine and corvette only shoot at targets on water or shore
func can_target(attacker: UnitState, target: UnitState) -> bool:
	return is_enemy(attacker, target) and can_hit(attacker, target)


## Like can_target, but without regard to the team – area damage also hits own units.
func can_hit(attacker: UnitState, target: UnitState) -> bool:
	var weapon := attacker.data.weapon
	if weapon == null or attacker.landed or attacker.disabled_turns > 0:   # on the ground or disabled: no shot
		return false
	if target.landed:
		return "land" in weapon.targets            # ... and counts as a land unit
	if target.unit_id == "submarine" and attacker.unit_id not in SUBMARINE_HUNTERS:
		return false
	if attacker.unit_id in ["submarine", "corvette"] and _m.map.get_terrain(target.cell) not in \
			[MapData.Terrain.WATER, MapData.Terrain.SHORE]:
		return false
	return target.data.target_class() in weapon.targets


## Range is a circle: dx² + dy² <= range² (in cells).
func in_range(attacker: UnitState, target: UnitState) -> bool:
	var r := attacker.data.weapon.range
	return (target.cell - attacker.cell).length_squared() <= r * r


## Damage of a shot: attack minus armour, at least 1.
func damage(attacker: UnitState, target: UnitState) -> int:
	return maxi(1, attacker.data.weapon.attack - target.data.armor)


## Can it shoot right now? Only at enemies the team sees.
func can_fire_at(attacker: UnitState, target: UnitState) -> bool:
	return can_target(attacker, target) and attacker in _m.units and target in _m.units \
			and _m.sees(attacker.team, target) and attacker.shots > 0 and attacker.ammo > 0 and in_range(attacker, target)


## Who would shoot at this unit now (return fire)? All enemies that may hit it,
## have it in range and still have a shot. In the turn-based original
## all react, not only units on sentry.
func reactors(trigger: UnitState) -> Array[UnitState]:
	var result: Array[UnitState] = []
	for unit in _m.units:
		if can_fire_at(unit, trigger):
			result.append(unit)
	return result


## Attack order. In range: ready to fire at once. Otherwise, as in the original, a path
## into range – to the cheapest cell in the range circle, so only as far as needed.
## It fires after the move if a shot is left (else next turn).
## false = no path.
func order_attack(unit: UnitState, target: UnitState) -> bool:
	if not can_target(unit, target) or not _m.sees(unit.team, target):
		return false
	_m.set_order(unit, UnitState.Order.NONE)
	unit.attack_target = target
	unit.path.clear()
	if in_range(unit, target):
		return true
	if not unit.data.is_mobile():
		unit.attack_target = null                  # turret: only what it hits from here
		return false
	var path := _m.pathfinder.find_path_into_range(unit, target.cell, unit.data.weapon.range)
	if path.is_empty():
		unit.attack_target = null
		return false
	_m.set_path(unit, path, target.cell)
	return true


## One shot: shot and ammo gone, it also costs movement (except "move and
## shoot"), subtract hits from the target. If the target is at 0, it is removed.
## Attack mode (attack_target) remains until the target is gone or the ammo is out.
## Returns whether the target was destroyed. Check can_fire_at first.
func fire(attacker: UnitState, target: UnitState) -> bool:
	_spend_shot(attacker, target.cell)
	target.hit_points -= damage(attacker, target)
	target.damaged = true
	_m.unit_changed.emit(attacker)
	_m.last_blast = _blast(attacker, target.cell, target)
	if target.hit_points <= 0:
		_m.destroy(target)
		_m.unit_hit.emit(target, attacker, true)
		return true
	_m.unit_changed.emit(target)
	_m.unit_hit.emit(target, attacker, false)
	return false


## Subtract shot, ammo and (except "move and shoot") movement, turn towards the target.
@warning_ignore("integer_division")
func _spend_shot(attacker: UnitState, at: Vector2i) -> void:
	_m.visibility.reveal_shooter(attacker)            # the shot gives the shooter away (original AimAtTarget)
	var weapon := attacker.data.weapon
	attacker.shots -= 1
	attacker.ammo -= 1
	if not weapon.move_and_fire and attacker.data.is_mobile():
		# base speed ÷ shots, spread over the shots as integers (UpdateInfoDisplay)
		var base := attacker.data.movement.points
		var s := attacker.shots
		var cost := (s + 1) * base / weapon.shots - s * base / weapon.shots
		attacker.moves_left = maxi(0, attacker.moves_left - cost * Pathfinder.STRAIGHT)
	if attacker.ammo <= 0:
		attacker.attack_target = null              # attack mode ends without ammo
	var direction := attacker.direction_to(at)     # turn towards the target: turret or vehicle
	if attacker.data.sprite_row("turret") >= 0:
		attacker.turret_facing = direction
	else:
		attacker.facing = direction


## "Attack" button (original targeting_mode): shoot at any cell in range –
## where a hidden enemy is suspected. Not at the own cell.
func can_fire_at_cell(attacker: UnitState, cell: Vector2i) -> bool:
	var weapon := attacker.data.weapon
	if weapon == null or attacker not in _m.units or attacker.landed or attacker.disabled_turns > 0:
		return false
	if not _m.map.has_cell(cell) or cell in attacker.occupied_cells() or attacker.shots <= 0 or attacker.ammo <= 0:
		return false
	return (cell - attacker.cell).length_squared() <= weapon.range * weapon.range


## Enemy on the cell the shot hits (original Access_GetAttackTarget): hidden ones are
## discovered by it (submarine, infiltrator, mine). It never hits own units directly, only via the area effect.
func cell_target(attacker: UnitState, cell: Vector2i, reveal := false) -> UnitState:
	for unit in _m.units_at(cell):
		if unit.hit_points > 0 and can_target(attacker, unit):
			if reveal:
				_m.visibility.reveal(attacker.team, unit)
			if _m.sees(attacker.team, unit):
				return unit
	return null


## Shot at the cell: hits the enemy there (who gets discovered by it) like fire(); else it hits nothing,
## the area effect still applies. Returns {"target": enemy hit or null, "destroyed": bool}.
func fire_at_cell(attacker: UnitState, cell: Vector2i) -> Dictionary:
	var target := cell_target(attacker, cell, true)
	if target:
		return {"target": target, "destroyed": fire(attacker, target)}
	_spend_shot(attacker, cell)
	_m.unit_changed.emit(attacker)
	_m.last_blast = _blast(attacker, cell, null)
	return {"target": null, "destroyed": false}


## Area damage (original UnitInfo::AttackAreaTargets): every unit in the circle blast_radius around the
## target that the weapon may hit – also own ones. Damage by distance p = 2·max(|dx|,|dy|) +
## min(|dx|,|dy|): up to 1 full, else attack · (5 − p) / 4, at least 1 (UnitsManager_GetAttackDamage).
## Ground cover and connectors stay intact. Returns the others hit (destroyed ones already removed).
@warning_ignore("integer_division")
func _blast(attacker: UnitState, center: Vector2i, target: UnitState) -> Array[UnitState]:
	var hit: Array[UnitState] = []
	var r := attacker.data.weapon.blast_radius
	if r <= 0:
		return hit
	for unit: UnitState in _m.units.duplicate():
		if unit == target or unit.data.ground_cover or unit.data.connector or not can_hit(attacker, unit):
			continue
		var d := (unit.cell - center).abs()
		if d.length_squared() > r * r:
			continue
		var p := 2 * maxi(d.x, d.y) + mini(d.x, d.y)
		var attack := attacker.data.weapon.attack
		if p > 1:
			attack = (5 - p) * attack / 4
		unit.hit_points -= maxi(1, attack - unit.data.armor)
		unit.damaged = true
		hit.append(unit)
	for unit in hit:
		if unit.hit_points <= 0:
			_m.destroy(unit)
			_m.unit_hit.emit(unit, attacker, true)
		else:
			_m.unit_changed.emit(unit)
			_m.unit_hit.emit(unit, attacker, false)
	return hit


## After moving: shots = max shots × remaining movement ÷ base speed (rounded down), never more
## than before. Whoever has moved far can no longer shoot (as often).
@warning_ignore("integer_division")
func limit_shots_by_moves(unit: UnitState) -> void:
	var weapon := unit.data.weapon
	if weapon == null or weapon.move_and_fire:
		return
	var allowed := weapon.shots * unit.moves_left / (unit.data.movement.points * Pathfinder.STRAIGHT)
	unit.shots = mini(unit.shots, allowed)
