class_name TurnExecutor
extends RefCounted
## Carries out commands that take time (moving, shooting, loading/unloading, driving out) – for the
## computer turn (ComputerTurn). Two implementations:
##   ViewExecutor   in the game: via the display, animated (UnitLayer, Unit.drive …)
##   RulesExecutor  without a picture: only the rules, at once (tests, AI against AI)
## What happens by the rules along the way (return fire after every step and shot, landing, boarding
## and firing on after arrival) both do the same; only the display waits for animations.
## All methods may await – always call with await.


## Before every action: let the game draw a frame now and then.
func tick() -> void:
	pass


## May the computer continue? (game: end-turn time, without a picture: always)
func has_time() -> bool:
	return true


## Drive the remembered path as far as the points reach.
func drive(_unit: UnitState) -> void:
	pass


## Let several move at once (group, already started with order_group_move).
func drive_group(_units: Array[UnitState]) -> void:
	pass


## One shot including return fire; false = did not work.
func shoot(_attacker: UnitState, _target: UnitState) -> bool:
	return false


## Enemies may shoot at trigger (e.g. after a failed infiltrator attempt).
func react_to(_trigger: UnitState) -> void:
	pass


func load_into(_carrier: UnitState, _cargo: UnitState) -> void:
	pass


func unload(_carrier: UnitState, _cargo: UnitState, _cell: Vector2i) -> void:
	pass


## Leave a finished construction site or factory: the building appears or the unit comes out.
func exit_site(_unit: UnitState, _cell: Vector2i) -> void:
	pass


## Surveyors with auto survey drive their spiral (at the end of the turn).
func drive_auto(_team: int) -> void:
	pass
