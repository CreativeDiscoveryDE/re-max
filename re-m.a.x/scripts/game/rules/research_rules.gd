class_name ResearchRules
extends RefCounted
## Research (original ResearchMenu, ResearchManager): research centres work on a topic, finished
## levels improve the values of all units of the team.

const RESEARCH_CENTER := "research_center"

var _ref: WeakRef                   # the match (weak: it holds us, we do not hold it)
var _m: MatchState:
	get:
		return _ref.get_ref()


func _init(match_state: MatchState) -> void:
	_ref = weakref(match_state)


## Running research centres of the team per topic.
func research_labs(team: int) -> Array[int]:
	var labs: Array[int] = []
	labs.resize(Research.TOPICS.size())
	for unit in _m.units:
		if unit.team == team and unit.unit_id == RESEARCH_CENTER and unit.powered:
			labs[unit.research_topic] += 1
	return labs


## Turns until the topic reaches the next level with this many labs (0 = no labs).
func research_turns(team: int, topic: int, labs: int) -> int:
	if labs <= 0:
		return 0
	var t := _m.teams[team]
	var left := t.research_left[topic] if t.research_left[topic] > 0 \
			else Research.turns_for_level(topic, t.research_levels[topic])
	return ceili(float(left) / labs)


## Take over the assignment from the research menu: this many running centres per topic (original
## ResearchMenu_OnClick_Done: whoever is already on the right topic stays there).
func set_research(team: int, counts: Array) -> void:
	var wanted := counts.duplicate()
	var free: Array[UnitState] = []
	for unit in _m.units:
		if unit.team == team and unit.unit_id == RESEARCH_CENTER and unit.powered:
			if wanted[unit.research_topic] > 0:
				wanted[unit.research_topic] -= 1
			else:
				free.append(unit)
	for unit in free:
		var topic := -1
		for i in wanted.size():
			if wanted[i] > 0:
				topic = i
				break
		if topic < 0:
			unit.powered = false                   # needed nowhere: off (original ORDER_POWER_OFF)
		else:
			unit.research_topic = topic
			wanted[topic] -= 1
		_m.unit_changed.emit(unit)


## Start of turn: every running centre gives its topic 1 turn; finished levels apply at once.
func progress(team: int) -> void:
	var labs := research_labs(team)
	var t := _m.teams[team]
	for topic in labs.size():
		if labs[topic] <= 0:
			continue
		if t.research_left[topic] <= 0:
			t.research_left[topic] = Research.turns_for_level(topic, t.research_levels[topic])
		t.research_left[topic] -= labs[topic]
		if t.research_left[topic] <= 0:
			t.research_left[topic] = 0
			t.research_levels[topic] += 1
			_apply_research(team, topic)
			_m.research_completed.emit(team, topic, t.research_levels[topic])


## Apply a new level to all types – every one whose value changes gets a new model.
func _apply_research(team: int, topic: int) -> void:
	var field: String = Research.TOPICS[topic][0]
	var level := _m.teams[team].research_levels[topic]
	for unit_id: String in UnitDatabase.get_ids():
		var base := Upgrades.value(_m.teams[team].base_stats(unit_id), field)
		var change := Research.delta(topic, level, base)
		if change != 0:
			_m.teams[team].apply_upgrade(unit_id, {field: change})
