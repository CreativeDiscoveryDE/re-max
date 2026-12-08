class_name Workshop
extends RefCounted
## Workshop and upgrades: depot, hangar and dock reload stored units, repair and upgrade
## them (original RepairShopMenu, UnitInfo::Upgrade), paid from the raw material storages of the network;
## buildings upgrade themselves; buying upgrades (upgrade menu) with credit.

var _ref: WeakRef                   # the match (weak: it holds us, we do not hold it)
var _m: MatchState:
	get:
		return _ref.get_ref()


func _init(match_state: MatchState) -> void:
	_ref = weakref(match_state)


## Buy upgrades (upgrade menu, "Done"): {unit_id: {field: plus}}. The price is recomputed here step by
## step (Upgrades.cost); if the credit does not suffice, nothing happens. Returns the price.
func buy_upgrades(team: int, purchases: Dictionary) -> int:
	var total := 0
	for unit_id: String in purchases:
		total += upgrade_price(team, unit_id, purchases[unit_id])
	if total > _m.teams[team].credits:
		return 0
	for unit_id: String in purchases:
		var deltas: Dictionary = purchases[unit_id]
		if deltas.values().any(func(v: int) -> bool: return v > 0):
			_m.teams[team].apply_upgrade(unit_id, deltas)
	var before := _m.teams[team].credits
	_m.teams[team].credits -= total
	if total > 0:
		_m.credits_changed.emit(team, before, _m.teams[team].credits)
	return total


## What research contributed to a value – does not count for the upgrade price.
func research_share(team: int, field: String, base_value: int) -> int:
	var topic := Research.topic_of(field)
	return Research.share(topic, _m.teams[team].research_levels[topic], base_value) if topic >= 0 else 0


## Price of these plus values for a type, starting from the current team values.
func upgrade_price(team: int, unit_id: String, deltas: Dictionary) -> int:
	var base := _m.teams[team].base_stats(unit_id)
	var stats := _m.teams[team].get_stats(unit_id)
	var total := 0
	for entry: Array in Upgrades.available(unit_id):
		var plus: int = deltas.get(entry[0], 0)
		var base_value := Upgrades.value(base, entry[0])
		var current := Upgrades.value(stats, entry[0]) - research_share(team, entry[0], base_value)
		var step := Upgrades.step(base_value)
		while plus > 0:
			total += Upgrades.cost(entry, current, base_value)
			current += step
			plus -= step
	return total


func is_shop(unit: UnitState) -> bool:
	return Logistics.CARRIERS.has(unit.unit_id) and not unit.data.is_mobile()


## Raw material the workshop can take from its network.
func shop_raw(shop: UnitState) -> int:
	return Economy.stored(Economy.complex_of(_m, shop), "raw")


func can_shop_reload(shop: UnitState, unit: UnitState) -> bool:
	return is_shop(shop) and shop.team == _m.active_team and unit in shop.loaded and unit.data.weapon != null \
			and unit.ammo < unit.data.weapon.ammo and shop_raw(shop) > 0


func can_shop_repair(shop: UnitState, unit: UnitState) -> bool:
	return is_shop(shop) and shop.team == _m.active_team and unit in shop.loaded \
			and unit.hit_points < unit.data.hit_points and shop_raw(shop) > 0


## Upgrade to the team's current model (original UnitInfo::Upgrade): costs a quarter of the
## build cost in raw material from the network.
@warning_ignore("integer_division")
func shop_upgrade_cost(unit: UnitState) -> int:
	return Construction.build_cost(unit.data) / 4


func can_shop_upgrade(shop: UnitState, unit: UnitState) -> bool:
	return is_shop(shop) and shop.team == _m.active_team and unit in shop.loaded \
			and unit.mark < _m.teams[unit.team].get_mark(unit.unit_id) and shop_raw(shop) >= shop_upgrade_cost(unit)


## Returns the cost, 0 = nothing happened.
func shop_upgrade(shop: UnitState, unit: UnitState) -> int:
	if not can_shop_upgrade(shop, unit):
		return 0
	var cost := shop_upgrade_cost(unit)
	take_raw(shop, cost)
	upgrade_unit(unit)
	_m.unit_changed.emit(shop)
	return cost


## Upgrade a building (original popup "Upgrade"): a quarter of the build cost from its own network.
func can_upgrade_building(unit: UnitState) -> bool:
	return not unit.data.is_mobile() and unit.team == _m.active_team and unit in _m.units \
			and unit.mark < _m.teams[unit.team].get_mark(unit.unit_id)


## Returns the cost, 0 = nothing happened (raw material does not suffice).
func upgrade_building(unit: UnitState) -> int:
	var cost := shop_upgrade_cost(unit)
	if not can_upgrade_building(unit) or shop_raw(unit) < cost:
		return 0
	take_raw(unit, cost)
	upgrade_unit(unit)
	_m.unit_changed.emit(unit)
	return cost


## "Upgrade all": all buildings of this type of the team, each from its network, as long as it suffices
## (original Popup_OnClick_UpgradeAll). Returns [count, total cost, last upgraded].
func upgrade_all_buildings(unit: UnitState) -> Array:
	var count := 0
	var total := 0
	var last: UnitState = null
	for other: UnitState in _m.units.duplicate():
		if other.unit_id == unit.unit_id and other.team == unit.team and can_upgrade_building(other):
			var cost := upgrade_building(other)
			if cost > 0:
				count += 1
				total += cost
				last = other
	return [count, total, last]


## Bring a unit to the team values: new model, hits grow by the difference with
## (original UpgradeInt), the ammo stays.
func upgrade_unit(unit: UnitState) -> void:
	var stats := _m.teams[unit.team].get_stats(unit.unit_id)
	unit.hit_points += stats.hit_points - unit.data.hit_points
	unit.data = stats
	unit.mark = _m.teams[unit.team].get_mark(unit.unit_id)


func shop_reload(shop: UnitState, unit: UnitState) -> bool:
	if not can_shop_reload(shop, unit):
		return false
	take_raw(shop, 1)
	unit.ammo = unit.data.weapon.ammo
	_m.unit_changed.emit(shop)
	return true


func shop_repair(shop: UnitState, unit: UnitState) -> int:
	if not can_shop_repair(shop, unit):
		return 0
	var done := _m.logistics.repair_with(unit, shop_raw(shop))
	if done[0] <= 0:
		return 0
	unit.hit_points += done[0]
	take_raw(shop, done[1])
	_m.unit_changed.emit(shop)
	return done[1]


## Take raw material from the network's storages, storage by storage.
func take_raw(shop: UnitState, amount: int) -> void:
	for building: UnitState in Economy.complex_of(_m, shop):
		if amount <= 0:
			break
		if building.data.cargo_type == "raw" and building.cargo > 0:
			var take := mini(amount, building.cargo)
			building.cargo -= take
			amount -= take
			_m.unit_changed.emit(building)
