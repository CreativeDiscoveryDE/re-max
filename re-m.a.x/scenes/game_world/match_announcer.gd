class_name MatchAnnouncer
extends Node
## Messages and announcements about events of the match (as in the original): enemy spotted, sabotage, hits
## outside the view, buildings finished at the start of a turn, economy switched, storage full, satellite,
## research, points, first credit. Only for the player at this computer (units.player_team).

@onready var _world: GameWorld = get_parent()


## Listen to the events of the match (GameWorld calls this during setup).
func setup() -> void:
	var match_state := _world.match_state
	var player := _world.units.player_team
	match_state.visibility.spotted.connect(_on_spotted)
	match_state.sabotaged.connect(_on_sabotaged)
	match_state.unit_hit.connect(_on_unit_hit)
	match_state.team_scoring.connect(func(team: int):
		if team != player:                         # original: the others hear "Team … is collecting points"
			Announcer.say(StringName("team_scoring_%d" % team)))
	match_state.research_completed.connect(func(team: int, topic: int, level: int):
		if team == player:                         # original V_F093 "Research complete"
			Announcer.say(&"research_done", Announcer.NO_CELL, [tr(Research.TOPICS[topic][2]), level * 10]))
	match_state.credits_changed.connect(func(team: int, before: int, after: int):
		if team == player and before <= 0 and after > 0:
			Announcer.say(&"credits"))             # original UpdateProduction: V_F276, first credit
	match_state.economy_adjusted.connect(_on_economy_adjusted)
	match_state.satellite_launched.connect(func(team: int):   # satellite (not in the original)
		if team == player:
			Announcer.notice(tr("MSG_SATELLITE_LAUNCHED") % match_state.teams[team].satellite_turns)
		else:
			Announcer.notice(tr("MSG_ENEMY_SATELLITE")))
	match_state.satellite_low.connect(func(team: int):
		if team == player:
			Announcer.notice(tr("MSG_SATELLITE_LOW")))
	match_state.satellite_ended.connect(func(team: int):
		if team == player:
			Announcer.notice(tr("MSG_SATELLITE_ENDED")))
	match_state.builds_completed.connect(_on_builds_completed)


## Infiltrator made an attempt: messages for both sides (original AttemptStealthAction, DisableUnit,
## CaptureUnit, NotifyEvent 2–5).
func _on_sabotaged(unit: UnitState, target: UnitState, victim_team: int, steal: bool, ok: bool, turns: int) -> void:
	var at: Array[Vector2i] = [target.cell]
	var target_name := tr(target.data.name_key)
	if unit.team == _world.units.player_team:
		if turns < 0:
			Announcer.notice(tr("MSG_SABOTAGE_UNABLE_CAPTURE" if steal else "MSG_SABOTAGE_UNABLE_DISABLE"), at)
		elif not ok:
			Announcer.notice(tr("MSG_SABOTAGE_NO_CAPTURE" if steal else "MSG_SABOTAGE_NO_DISABLE"), at)
			Announcer.say(&"sabotage_failed", target.cell)
		elif steal:
			Announcer.notice(tr("MSG_SABOTAGE_CAPTURED"), at)
			Announcer.say(&"sabotage_captured", target.cell)
		else:
			Announcer.notice(tr("MSG_SABOTAGE_DISABLED_1") if turns == 1 else tr("MSG_SABOTAGE_DISABLED_N") % turns, at)
			Announcer.say(&"sabotage_disabled", target.cell)
	elif victim_team == _world.units.player_team and turns >= 0:
		if ok:
			Announcer.notice(tr("MSG_UNIT_CAPTURED" if steal else "MSG_UNIT_DISABLED") % target_name, at)
			Announcer.say(&"unit_captured_by_enemy" if steal else &"unit_disabled_by_enemy", target.cell)
		else:
			Announcer.notice(tr("MSG_UNIT_CAPTURE_TRY" if steal else "MSG_UNIT_DISABLE_TRY") % target_name, at)
			Announcer.say(&"sabotage_failed", target.cell)   # original NotifyEvent 4/5: V_F012


## Enemy newly in sight: radar ping with a message as in the original (UnitInfo::RadarPing) – only for
## vehicles (not while building or clearing) and mines, not for buildings.
func _on_spotted(team: int, enemy: UnitState) -> void:
	if enemy.team == _world.units.player_team and enemy.unit_id == "submarine" and not _world.match_state.loading:
		Announcer.say(&"submarine_detected", enemy.cell)   # original V_F201
	if team != _world.units.player_team or _world.match_state.loading or _world.match_state.phase != MatchState.Phase.PLAYING:
		return
	var pings := enemy.unit_id in ["land_mine", "sea_mine"] or (enemy.data.is_mobile() \
			and enemy.order not in [UnitState.Order.BUILDING, UnitState.Order.CLEARING])
	if pings:
		Announcer.enemy_spotted(tr(enemy.data.name_key), enemy.cell, not _on_screen(enemy))


## Own unit hit or destroyed by an enemy (original GameManager_NotifyEvent):
## always a message with F1, the voice only when it is not in view.
func _on_unit_hit(unit: UnitState, attacker: UnitState, destroyed: bool) -> void:
	if unit.team != _world.units.player_team or attacker.team == unit.team:
		return
	Announcer.say(&"unit_destroyed" if destroyed else &"unit_attacked", unit.cell,
			[tr(unit.data.name_key)], not _on_screen(unit))


## Is the unit visible in the map view right now?
func _on_screen(unit: UnitState) -> bool:
	return _world.camera.get_visible_world_rect().has_point(_world.match_state.map.cell_center(unit.cell, unit.data.size))


## Start of turn: report finished buildings as in the original ("Begin turn 7 – A new
## mine is available this turn"), F1 jumps to the construction sites.
func _on_builds_completed(team: int, builders: Array, unit_ids: Array) -> void:
	if team != _world.units.player_team:
		return
	if builders.is_empty():
		Announcer.notice(tr("MSG_TURN_BEGIN") % _world.match_state.turn)
		return
	var counts := {}                               # building -> count, in order of appearance
	var cells: Array[Vector2i] = []
	for i in builders.size():
		counts[unit_ids[i]] = counts.get(unit_ids[i], 0) + 1
		cells.append(builders[i].cell)
	var parts: PackedStringArray = []
	var total := 0
	for unit_id: String in counts:
		var data := UnitDatabase.get_unit(unit_id)
		var n: int = counts[unit_id]
		total += n
		if n == 1:
			parts.append(tr("MSG_NEW_UNIT_%d" % data.gender) % tr(data.name_key))
		else:
			parts.append(tr("MSG_NEW_UNITS_%d" % data.gender) % [n, tr(data.name_key)])
	var text := parts[0]
	for i in range(1, parts.size()):
		text += (tr("MSG_AND") if i == parts.size() - 1 else tr("MSG_LIST_SEP")) + parts[i]
	text = text.substr(0, 1).to_upper() + text.substr(1)
	text += (tr("MSG_IS") + tr("MSG_AVAILABLE_ONE")) if total == 1 else (tr("MSG_ARE") + tr("MSG_AVAILABLE_MANY"))
	Announcer.notice(tr("MSG_TURN_BEGIN") % _world.match_state.turn + "\n" + text, cells)
	Announcer.say(&"new_unit" if total == 1 else &"new_units")
	for builder: UnitState in builders:            # engineer's path: continues by itself
		_world.commands.continue_path_build(builder)


## The economy switched because of a shortage: one message as in the original
## (ProductionManager::ComposeIndustryMessage / DrawResourceMessage) – each building type only once,
## "Adjustments made:" in front, except when it is about the building just switched.
func _on_economy_adjusted(team: int, notes: Array) -> void:
	if team != _world.units.player_team:
		return
	var lines: PackedStringArray = []
	var cells: Array[Vector2i] = []                # F1 jumps in turn to all affected buildings
	var seen := {}
	for note: Array in notes:
		if note[0] == Economy.FULL:                # storage full: own announcement, F1 jumps to the storage
			var store: UnitState = note[3]
			Announcer.say(StringName(note[1] + "_full"), store.cell)
	for note: Array in notes:
		if note[0] in [Economy.MINING, Economy.FULL]:
			continue
		var unit: UnitState = note[3]
		if unit.cell not in cells:
			cells.append(unit.cell)
		if seen.has(note[2]):
			continue
		seen[note[2]] = true
		var need := tr({"power": "ECO_POWER", "fuel": "ECO_FUEL", "raw": "ECO_RAW", "workers": "ECO_WORKERS", "gold": "ECO_GOLD"}[note[1]])
		var unit_name := tr(UnitDatabase.get_unit(note[2]).name_key)
		if note[0] == Economy.CANT_ON:
			lines.append(tr("ECO_CANT_ON") % [unit_name, need])
		else:
			if lines.is_empty():
				lines.append(tr("ECO_ADJUSTMENTS"))
			lines.append(tr("ECO_MORE_ON" if note[0] == Economy.MORE_ON else "ECO_MORE_OFF") % [need, unit_name])
	for note: Array in notes:
		if note[0] == Economy.MINING:
			if lines.is_empty():
				lines.append(tr("ECO_ADJUSTMENTS"))
			lines.append(tr("ECO_MINING_%s_%s" % [note[1].to_upper(), "UP" if note[3] else "DOWN"]) % note[2])
	if not lines.is_empty():
		Announcer.notice("\n".join(lines), cells)
