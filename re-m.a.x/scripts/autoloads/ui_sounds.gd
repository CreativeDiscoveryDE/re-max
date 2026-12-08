extends Node
## Click sounds of the interface as in the original. There every button has a click kind
## (Button::SetSfx in the port), several kinds share the same WAV:
##
##   "menu"    MENGENS4  buttons of the bar (menu, pause, end turn …), unit menu, help
##   "cancel"  MENGENS3  cancel, continue (close the menu)
##   "done"    MENU38    done, save, load
##   "select"  KBUY0     choice in lists, scrolling
##   "option"  IHITS0    map options at the minimap
##   "open"    IOPEN0    slide the minimap out
##   "close"   ICLOS0L   slide the minimap in
##   "quit"    FQUIT     quit the game
##
## Usage:  UiSounds.attach(node, "menu")   all buttons below click with "menu";
##         a single button with metadata ui_sound = "done" sounds different.
##              UiSounds.play("open")           play directly
## Components (game menu, settings …) only set the metadata; attaching happens in ONE
## place (HUD) – so nothing clicks twice when one component sits inside another.

const DIR := "res://assets/audio/sfx_ui/"
const SOUNDS := {
	"menu": "MENGENS4.WAV",
	"cancel": "MENGENS3.WAV",
	"done": "MENU38.WAV",
	"select": "KBUY0.WAV",
	"option": "IHITS0.WAV",
	"open": "IOPEN0.WAV",
	"close": "ICLOS0L.WAV",
	"quit": "FQUIT.WAV",
}
## Boost per click kind in dB: MENGENS4 was recorded quietly (peak ~39 %), next to the
## unit sounds it got lost. +6 dB doubles the level without clipping.
const VOLUME_DB := {
	"menu": 6.0,
}

var _player := AudioStreamPlayer.new()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS    # also clicks in the paused game menu
	_player.bus = &"SFX"
	add_child(_player)


func play(kind: String) -> void:
	if not SOUNDS.has(kind):
		push_error("Unbekannter Klick: " + kind)
		return
	_player.stream = load(DIR + SOUNDS[kind])
	_player.volume_db = VOLUME_DB.get(kind, 0.0)
	_player.play()


## Let all buttons below node click (call once after the buttons have been built).
## Buttons with metadata "ui_sound" take their own click, "" = silent.
func attach(node: Node, default_kind: String) -> void:
	for button: BaseButton in node.find_children("*", "BaseButton", true, false):
		var kind: String = button.get_meta("ui_sound", default_kind)
		if kind != "":
			button.pressed.connect(play.bind(kind))
