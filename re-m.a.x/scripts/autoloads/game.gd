extends Node

const TEAM_COLORS: Array[Color] = [
	Color("#a02020"),   # 1 red
	Color("#208030"),   # 2 green
	Color("#2040a0"),   # 3 blue
	Color("#808080"),   # 4 grey
]
## Colour of the alien wrecks (original TeamDerelictColorIndices: grey tones 209–216 of the palette)
const ALIEN_COLOR := Color("#5a5656")

## Without a remembered team choice: player 1 = human, player 2 = computer, 3 and 4 = none
const DEFAULT_TEAMS := [PlayerSetup.Kind.HUMAN, PlayerSetup.Kind.COMPUTER, PlayerSetup.Kind.NONE, PlayerSetup.Kind.NONE]

## Settings of the next or running match (the match itself: MatchState)
var config: GameConfig
## Save game the game world begins with on its next start (instead of the landing), {} = none
var pending_load := {}
## Result of the finished match for the final screen (EndScreen), {} = none
var end_result := {}
## Esc while choosing the landing site: the main menu opens the purchase again right away (with the previous selection)
var back_to_purchase := false
## After the intro: the main menu first shows the M.A.X. logo (the menu music is already playing)
var show_logo := false
## Intro via "Introduction" in the main menu: also plays with the intro switched off, then back without the logo
var replay_intro := false


func _ready() -> void:
	new_game()

## Creates a new config with the values chosen last (options menu, team choice), else
## the default values.
func new_game() -> void:
	config = GameConfig.new()
	config.apply_custom(Settings.custom_game)
	config.match_seed = randi()
	for i in 4:
		var player := PlayerSetup.new()
		player.team = i
		player.color = TEAM_COLORS[i]
		player.clan = randi_range(1, Clans.COUNT)
		config.players.append(player)
	var teams: Array = Settings.custom_game.get("teams", DEFAULT_TEAMS)
	set_teams(teams if teams.size() == 4 else DEFAULT_TEAMS)


## Who plays which team (one PlayerSetup.Kind per team, team choice): the human is named as in the
## settings, computer "Computer".
func set_teams(kinds: Array) -> void:
	for player in config.players:
		var kind := int(kinds[player.team]) as PlayerSetup.Kind
		if kind != player.kind:
			player.clear_purchase()                    # another player: the purchase no longer applies
		player.kind = kind
		match player.kind:
			PlayerSetup.Kind.HUMAN: player.player_name = Settings.game_name
			PlayerSetup.Kind.COMPUTER: player.player_name = "Computer"
			_: player.player_name = ""


## Colour of a team – also of the alien team after the players.
func team_color(team: int) -> Color:
	return config.players[team].color if team < config.players.size() else ALIEN_COLOR
