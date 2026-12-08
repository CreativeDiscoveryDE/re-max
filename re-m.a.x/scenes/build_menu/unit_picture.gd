class_name UnitPicture
extends TextureRect
## Large picture of a unit in the build and factory menu (original AbstractBuildMenu::Draw): the portrait
## (P_…), otherwise the animation from the info panel.

var _anim: AtlasTexture
var _anim_frames := 0
var _anim_frame_ms := 0


func show_unit(data: UnitData) -> void:
	_anim = null
	var path := data.portrait_path() if data else ""
	if path != "" and ResourceLoader.exists(path):
		texture = load(path)
	elif data and data.animation_path() != "":
		var strip: Texture2D = load(data.animation_path())
		var side := strip.get_height()
		_anim = AtlasTexture.new()
		_anim.atlas = strip
		_anim.region = Rect2(0, 0, side, side)
		_anim_frames = int(strip.get_width() / float(side))
		_anim_frame_ms = maxi(data.animation_frame_ms, 1)
		texture = _anim
	else:
		texture = null


func _process(_delta: float) -> void:
	if is_visible_in_tree() and _anim:
		var frame := int(Time.get_ticks_msec() / float(_anim_frame_ms)) % _anim_frames
		_anim.region.position.x = frame * _anim.region.size.x
