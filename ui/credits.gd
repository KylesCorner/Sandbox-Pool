extends Control
## Credits screen reached from the CREDITS button on the pool table.
## Edit the text in the CreditsText node (ui/credits.tscn) to change the credits.

const POOL_ROOM_SCENE := "res://objects/pool_room.tscn"
const MENU_SCENE := "res://ui/main.tscn"

@export var scroll_speed: float = 40.0

@onready var scroll: ScrollContainer = %Scroll
@onready var back_button: Button = %BackButton
@onready var menu_button: Button = %MenuButton
var auto_scroll := true
var scroll_pos := 0.0

func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	back_button.pressed.connect(_back_to_table)
	menu_button.pressed.connect(_back_to_menu)
	back_button.grab_focus()

func _process(delta: float) -> void:
	if not auto_scroll:
		return
	var bar := scroll.get_v_scroll_bar()
	if bar.max_value - bar.page <= 0.0:
		return
	scroll_pos += scroll_speed * delta
	if scroll_pos >= bar.max_value - bar.page:
		scroll_pos = bar.max_value - bar.page
		auto_scroll = false
	scroll.scroll_vertical = int(scroll_pos)

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		auto_scroll = false

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_ESCAPE:
			_back_to_table()
			get_viewport().set_input_as_handled()
		elif event.physical_keycode in [KEY_UP, KEY_DOWN, KEY_PAGEUP, KEY_PAGEDOWN]:
			auto_scroll = false
	elif event is InputEventMouseButton:
		auto_scroll = false

func _back_to_table() -> void:
	get_tree().chwss://skirts-constitution-goal-town.trycloudflare.comange_scene_to_file.call_deferred(POOL_ROOM_SCENE)

func _back_to_menu() -> void:
	if PoolNetwork.is_connected_to_game() and not PoolNetwork.current_room.is_empty():
		PoolNetwork.leave_room()
	get_tree().change_scene_to_file.call_deferred(MENU_SCENE)
