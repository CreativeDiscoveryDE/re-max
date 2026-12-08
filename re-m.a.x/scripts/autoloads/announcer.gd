extends Node
## Announcements as in the original: one speaker (F???.WAV, there is no male voice),
## per event one of several variants at random. She speaks the language of the game:
## German and French from the original language versions (voice/de, voice/fr), else English
## (the Italian version has no speech of its own). Optionally also a message (signal
## "message") that is shown at the bottom right and stays in the history (console).
## Messages with a location remember the spot: F1 jumps in turn to all since the last
## "End turn", the oldest first (the original only knows the last spot).
##
##   Announcer.say(&"no_path")                           announce an event
##   Announcer.say(&"unit_firing", cell, [name, target]) with location and names for the text
##   Announcer.unit_status(unit)                         state when selecting
##
## Announcements play one after the other (queue), never over each other. The same event comes
## again only after its cooldown – otherwise you would hear "Enemy spotted" five times.
## Volume: bus "Voice" (settings).

## Message for an announcement (already translated), cell = location or NO_CELL
signal message(text: String, cell: Vector2i)

const NO_CELL := Vector2i(-1, -1)

const DIR := "res://assets/audio/voice/"
const COOLDOWN := 4.0                  # seconds until the same event is announced again
const SPOTTED_VOICE_COOLDOWN := 5.0    # "Enemy spotted" (original GameManager_NotifyTimeout)
const MAX_JUMPS := 50                  # this many locations for F1 (original: MESSAGE_MANAGER_MAX_COUNT)

## Event -> [files (one is rolled), text key or ""]
## Files and occasions from the port (klei1984/max), contents listened to by Rene.
const EVENTS := {
	# state when selecting – without a text line, the info panel shows the values anyway
	&"ammo_depleted": [["f142"], ""],                      # "Ammo depleted"
	&"ammo_low": [["f138"], ""],                           # "Ammunition is low"
	&"movement_exhausted": [["f145"], ""],                 # "Movement exhausted"
	&"status_critical": [["f154", "f155"], ""],            # "Status red" / "Status critical"
	&"status_damaged": [["f150", "f151"], ""],             # "Status yellow" / "Status caution"
	&"surveying": [["f191", "f192"], ""],                  # "Surveying" / "Searching"
	&"attacking": [["f196", "f198"], ""],                  # "Attacking" / "Engaging enemy"
	&"sentry": [["f158"], ""],                             # "On sentry"
	&"clearing": [["f171"], ""],
	&"laying_mines": [["f181", "f182"], ""],              # minelayer lays (original laying_state 2)
	&"clearing_mines": [["f186", "f187"], ""],            # … clearing (laying_state 1)
	&"ready": [["f001", "f004", "f005", "f006"], ""],     # mobile unit with nothing special (original V_M001..V_F004)                           # bulldozer clearing (original: ORDER_CLEAR)
	# events – with a text line
	&"no_path": [["f094"], "MSG_NO_PATH"],                 # "No path to destination"
	&"path_blocked": [["f095"], "MSG_PATH_BLOCKED"],       # "Path blocked"
	&"unit_firing": [["f250", "f251"], "MSG_UNIT_FIRING"], # "Unit firing" / "Unit engages target"
	&"ammo_short": [["f270", "f271"], "MSG_AMMO_LOW"],     # start of turn: ammo does not suffice for all shots
	&"time_20": [["f272", "f273"], "MSG_TIME_20"],         # "20 seconds left" / "20 seconds to end turn"
	&"choose_landing": [["f278"], ""],                     # while choosing the landing site
	&"your_turn": [["f053"], ""],                          # it is your turn again
	&"transfer": [["f224"], ""],
	&"reloaded": [["f085"], "MSG_RELOADED"],               # "Unit resupplied with ammunition"
	&"repaired": [["f219", "f220"], "MSG_REPAIRED"],       # "Unit repaired" / "Repaired" (original: F210)
	&"reloaded_all": [["f089"], ""],                       # workshop "Reload all" (original V_F089)
	&"repaired_all": [["f210", "f211"], ""],               # "Units repaired" / "Repair is complete"
	&"saved": [["f013"], ""],                              # game saved (original V_F013)
	&"credits": [["f276"], ""],
	&"research_done": [["f093"], "MSG_RESEARCH_DONE"],     # research level done (original V_F093)
	# A team collects its first victory point (original V_M098 + team · 2): one announcement per team
	&"team_scoring_0": [["f098"], ""],
	&"team_scoring_1": [["f103"], ""],
	&"team_scoring_2": [["f108"], ""],
	&"team_scoring_3": [["f113"], ""],
	&"team_lead_0": [["f118"], ""],                        # new lead by points (original AnnounceWinner)
	&"team_lead_1": [["f122"], ""],
	&"team_lead_2": [["f126"], ""],
	&"team_lead_3": [["f130"], ""],
	&"unit_captured_by_enemy": [["f243"], ""],             # own unit stolen (original NotifyEvent 2)
	&"unit_disabled_by_enemy": [["f249"], ""],             # … disabled (NotifyEvent 3)
	&"victory": [["f283"], ""],                            # final screen: won (original V_F283)
	&"defeat": [["f010"], ""],                             # … lost (original V_F010)                                # gold refinery: first credit (original V_F276)
	# original GameManager_NotifyEvent: text always, voice only if the unit is not in view
	&"sabotage_disabled": [["f244"], ""],                  # infiltrator: disabled (original V_F244)
	&"sabotage_captured": [["f242"], ""],                  # … stolen (V_F242)
	&"sabotage_failed": [["f012"], ""],                    # … failed (V_F012)
	&"submarine_detected": [["f201"], ""],                 # own submarine discovered (original V_F201)
	&"enemy_spotted": [["f070", "f071"], ""],              # "Enemy spotted"
	&"unit_attacked": [["f229", "f230", "f231", "f232"], "MSG_UNIT_ATTACKED"],   # "Unit under attack" …
	&"unit_destroyed": [["f234", "f236"], "MSG_UNIT_DESTROYED"],                 # "Unit destroyed" / "Unit is gone"
	# storage in the network just became full – not in the original, but with its speech files
	&"raw_full": [["f061"], "MSG_RAW_FULL"],               # "Raw materials storage is full"
	&"fuel_full": [["f057"], "MSG_FUEL_FULL"],             # "Fuel storage is full"
	&"gold_full": [["f066"], "MSG_GOLD_FULL"],             # "Gold storage is full"
	&"place_tape": [["f049", "f050"], "MSG_BUILD_PLACE_TAPE"],   # tape appears: position it and click into it
	&"building": [["f284"], ""],                           # builder selected, still building
	&"build_finished": [["f166", "f169"], ""],             # builder selected, building done – drive out
	&"new_unit": [["f215", "f216", "f217"], ""],           # start of turn: a new building is done
	&"new_units": [["f206", "f207"], ""],                  # … several                           # transfer carried out (the game world writes the text)
	# f275 "We are running out of time": simultaneous mode, when another one is done (later)
}
## No speech file in the original – only the radar ping
const PING := "res://assets/audio/sfx_ui/ping.wav"   # from the original: only load when it is there

var _player := AudioStreamPlayer.new()
var _ping := AudioStreamPlayer.new()
var _queue: Array[StringName] = []
var _last_said := {}                   # event -> time (ms) of the last announcement
## Locations for F1 in the order of the messages, _jump_index = the next one not yet visited
var _jumps: Array[Vector2i] = []
var _jump_index := 0
var _jumps_wrapped := false            # all visited, F1 starts over: whatever comes in new is next


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS    # finish speaking also during the pause
	for player in [_player, _ping]:
		player.bus = &"Voice"
		add_child(player)
	if ResourceLoader.exists(PING):
		_ping.stream = load(PING)
	_player.finished.connect(_play_next)


## Announce an event (queue it at the end). Within the cooldown the voice stays silent; a message
## with a location still comes, so that F1 loses no spot (without a location nothing happens).
## cell: location for F1, args: values for the message text (e.g. unit names).
## voice = false: only the text (e.g. the unit is in view) – without cooldown, that applies to the voice.
func say(event: StringName, cell := NO_CELL, args: Array = [], voice := true) -> void:
	if not EVENTS.has(event):
		push_error("Unbekannte Ansage: %s" % event)
		return
	if not voice:
		var key: String = EVENTS[event][1]
		if key != "":
			_message(tr(key) % args if not args.is_empty() else tr(key), cell)
		return
	var now := Time.get_ticks_msec()
	var cooling: bool = now - _last_said.get(event, -100000) < COOLDOWN * 1000 or event in _queue
	if cooling and cell == NO_CELL:
		return
	var text_key: String = EVENTS[event][1]
	if text_key != "":
		_message(tr(text_key) % args if not args.is_empty() else tr(text_key), cell)
	else:
		add_jump(cell)
	if not cooling:
		_last_said[event] = now
		_enqueue(event)


## Text only, without speech (e.g. economy: "Adjustments made").
## cells: all locations F1 jumps through in turn.
func notice(text: String, cells: Array[Vector2i] = []) -> void:
	if cells.is_empty():
		message.emit(text, NO_CELL)
		return
	for cell in cells:
		add_jump(cell)
	message.emit(text, cells[0])


func _message(text: String, cell: Vector2i) -> void:
	add_jump(cell)
	message.emit(text, cell)


## Queue a location for F1 at the end, unless it is already waiting (five hits on the same unit = one jump).
func add_jump(cell: Vector2i) -> void:
	if cell == NO_CELL or not _jumps_wrapped and cell in _jumps.slice(_jump_index):
		return
	if _jumps_wrapped:
		_jump_index = _jumps.size()
		_jumps_wrapped = false
	_jumps.append(cell)
	if _jumps.size() > MAX_JUMPS:
		_jumps.pop_front()
		_jump_index = maxi(_jump_index - 1, 0)


## Next location for F1: the oldest spot not yet visited; once all are visited, from the start again.
## Whatever comes in after that is next. NO_CELL = none.
func next_jump_cell() -> Vector2i:
	if _jumps.is_empty():
		return NO_CELL
	if _jump_index >= _jumps.size():
		_jump_index = 0
		_jumps_wrapped = true
	_jump_index += 1
	return _jumps[_jump_index - 1]


## A new turn of the player starts counting ("End turn") or a new match: clear the list.
func clear_jumps() -> void:
	_jumps.clear()
	_jump_index = 0
	_jumps_wrapped = false


func _enqueue(event: StringName) -> void:
	_queue.append(event)
	if not _player.playing:
		_play_next()


## "Enemy spotted": radar ping and text as in the original ("Enemy Ground Attack Plane in radar
## range"); if the enemy is not in view, also the voice F070/F071 (GameManager_NotifyEvent,
## at most every 5 seconds).
func enemy_spotted(enemy_name: String, cell: Vector2i, off_screen := false) -> void:
	var now := Time.get_ticks_msec()
	_message(tr("MSG_ENEMY_SPOTTED") % enemy_name, cell)    # text and F1 always, only the sound has a cooldown
	if now - _last_said.get(&"enemy_ping", -100000) < COOLDOWN * 1000:
		return
	_last_said[&"enemy_ping"] = now
	_ping.play()
	if off_screen and now - _last_said.get(&"enemy_spotted", -100000) >= SPOTTED_VOICE_COOLDOWN * 1000:
		_last_said[&"enemy_spotted"] = now
		_enqueue(&"enemy_spotted")


## State of an own unit just selected, order as in the original:
## ammo, movement, damage – and only if none of these applies, what it is doing right now.
## Previous announcements are dropped (new selection = new announcement), but only if there is something
## new to say – a unit without a state announcement does not cut off e.g. "Transfer complete".
## There is no cooldown here: whoever clicks the same unit twice hears it twice.
func unit_status(unit: UnitState) -> void:
	var events := _status_events(unit)
	if events.is_empty():
		return
	_queue.clear()
	_player.stop()
	for event in events:
		_enqueue(event)


@warning_ignore("integer_division")
func _status_events(unit: UnitState) -> Array[StringName]:
	var events: Array[StringName] = []
	var data := unit.data
	if data.weapon and data.weapon.ammo > 0:
		if unit.ammo == 0:
			events.append(&"ammo_depleted")
		elif unit.ammo <= data.weapon.ammo / 4:
			events.append(&"ammo_low")
	if data.is_mobile() and unit.moves_left == 0:
		events.append(&"movement_exhausted")
	if unit.hit_points <= data.hit_points / 4:
		events.append(&"status_critical")
	elif unit.hit_points <= data.hit_points / 2:
		events.append(&"status_damaged")
	if not events.is_empty():
		return events
	if unit.order == UnitState.Order.CLEARING:
		events.append(&"clearing")
	elif unit.order == UnitState.Order.BUILDING and (data.is_mobile() or unit.powered):
		events.append(&"building")                     # stopped factory: silent (original ORDER_HALT_BUILDING)
	elif unit.order == UnitState.Order.BUILD_DONE:
		events.append(&"build_finished")
	elif data.survey > 0 and data.is_mobile():         # original: every surveyor
		events.append(&"surveying")
	elif unit.attack_target:
		events.append(&"attacking")
	elif unit.laying == 2:
		events.append(&"laying_mines")
	elif unit.laying == 1:
		events.append(&"clearing_mines")
	elif unit.order == UnitState.Order.SENTRY:
		events.append(&"sentry")
	elif data.is_mobile() and unit.order == UnitState.Order.NONE:
		events.append(&"ready")                         # original: every mobile unit without another message
	return events


func _play_next() -> void:
	if _queue.is_empty():
		return
	var files: Array = EVENTS[_queue.pop_front()][0]
	_player.stream = load(_voice_path(files.pick_random()))
	_player.play()


## Speech file in the language of the game (voice/de/f094.wav …), else the English one.
func _voice_path(file: String) -> String:
	var localized := DIR + TranslationServer.get_locale().substr(0, 2) + "/" + file + ".wav"
	return localized if ResourceLoader.exists(localized) else DIR + file + ".wav"
