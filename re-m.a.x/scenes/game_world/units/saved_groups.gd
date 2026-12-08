class_name SavedGroups
extends Node
## Saved groups (extension, not in the original): CTRL+digit remembers the selection, the digit selects
## it again, pressed twice quickly the camera jumps there. A unit may be in several; the digit on
## it shows the one assigned last. In the save game as uid lists.

const GROUP_KEYS := 9                               # groups on 1–9
const DOUBLE_PRESS_MSEC := 400                      # twice this quickly: the camera jumps there
var lists: Array = []                               # per digit 1–9 (index 0 unused) an Array[UnitState]
var _badges := {}                                   # UnitState -> digit on the unit
var _last_group_key := 0
var _last_group_msec := 0

@onready var _layer: UnitLayer = get_parent()
var _match: MatchState:
	get:
		return _layer.match_state


func _ready() -> void:
	lists.resize(GROUP_KEYS + 1)
	for i in lists.size():
		lists[i] = [] as Array[UnitState]


## The unit is gone: remove it from all groups.
func forget(unit: UnitState) -> void:
	for members: Array in lists:
		members.erase(unit)
	_badges.erase(unit)


## Digit pressed: with CTRL remember the selection (own mobile units) as a group – an empty
## selection clears it –, else select the group; pressed twice quickly the camera jumps there.
func key_pressed(key: int, store: bool) -> void:
	if store:
		var members: Array[UnitState] = []
		for unit in (_layer.group if _layer.group.size() > 1 else [_layer.selected]):
			if unit and unit.team == _layer.player_team and unit.data.is_mobile():
				members.append(unit)
		for unit: UnitState in lists[key]:
			if _badges.get(unit) == key:
				_set_badge(unit, _badge_from_others(unit, key))
		lists[key] = members
		for unit in members:
			_set_badge(unit, key)
		return
	var members: Array[UnitState] = lists[key]
	if members.is_empty():
		return
	var now := Time.get_ticks_msec()
	if key == _last_group_key and now - _last_group_msec < DOUBLE_PRESS_MSEC and _layer.selected in members:
		_layer.focus_requested.emit(_layer.view_of(_layer.selected).position)
	else:
		var leader := _layer.selected if _layer.selected in members else members[0]
		_layer.select_group(members, leader)
	_last_group_key = key
	_last_group_msec = now


## Another group the unit is still in (the highest), 0 = none.
func _badge_from_others(unit: UnitState, without: int) -> int:
	for key in range(GROUP_KEYS, 0, -1):
		if key != without and unit in lists[key]:
			return key
	return 0


func _set_badge(unit: UnitState, key: int) -> void:
	if key == 0:
		_badges.erase(unit)
	else:
		_badges[unit] = key
	var view := _layer.view_of(unit)
	if view:
		view.set_group_badge(key)


## For save games: groups as uid lists, plus the digit on every unit.
func to_dict() -> Dictionary:
	var groups := []
	for saved: Array in lists:
		groups.append(saved.map(func(u: UnitState) -> int: return u.uid))
	var badges := {}
	for unit: UnitState in _badges:
		badges[str(unit.uid)] = _badges[unit]
	return {"groups": groups, "badges": badges}


func from_dict(d: Dictionary) -> void:
	var by_uid := {}
	for unit in _match.units:
		by_uid[unit.uid] = unit
	var groups: Array = d.get("groups", [])
	for key in mini(groups.size(), lists.size()):
		var members: Array[UnitState] = []
		for uid in groups[key]:
			if by_uid.has(int(uid)):
				members.append(by_uid[int(uid)])
		lists[key] = members
	var badges: Dictionary = d.get("badges", {})
	for uid in badges:
		if by_uid.has(int(uid)):
			_set_badge(by_uid[int(uid)], int(badges[uid]))
