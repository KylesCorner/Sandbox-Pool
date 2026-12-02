extends Control

@onready var address: LineEdit = %Address
@onready var player_name: LineEdit = %PlayerName
@onready var connect_button: Button = %ConnectButton
@onready var disconnect_button: Button = %DisconnectButton
@onready var browser: VBoxContainer = %Browser
@onready var room_panel: VBoxContainer = %RoomPanel
@onready var room_list: ItemList = %RoomList
@onready var room_name: LineEdit = %RoomName
@onready var unlisted: CheckBox = %Unlisted
@onready var code_input: LineEdit = %CodeInput
@onready var status: Label = %Status
var loading_room := false

func _ready() -> void:
	if "--server" in OS.get_cmdline_user_args() or OS.has_feature("dedicated_server"):
		hide()
		var err := PoolNetwork.start_server()
		if err != OK:
			push_error("Server failed: " + error_string(err))
			get_tree().quit(1)
		return
	address.text = PoolNetwork.DEFAULT_URL
	%SingleButton.pressed.connect(func(): get_tree().change_scene_to_file("res://objects/pool_room.tscn"))
	PoolNetwork.connected.connect(_connected)
	PoolNetwork.disconnected.connect(_disconnected)
	PoolNetwork.room_list_changed.connect(_show_rooms)
	PoolNetwork.room_changed.connect(_show_room)
	PoolNetwork.request_failed.connect(_show_error)
	connect_button.pressed.connect(_connect_pressed)
	disconnect_button.pressed.connect(PoolNetwork.disconnect_from_server)
	%RefreshButton.pressed.connect(PoolNetwork.refresh_rooms)
	%CreateButton.pressed.connect(func(): PoolNetwork.create_room(room_name.text, player_name.text, unlisted.button_pressed))
	%JoinButton.pressed.connect(_join_selected)
	%JoinCodeButton.pressed.connect(func(): PoolNetwork.join_room(code_input.text, player_name.text))
	%LeaveButton.pressed.connect(PoolNetwork.leave_room)
	%CopyCodeButton.pressed.connect(_copy_code)
	room_list.item_activated.connect(func(_index: int): _join_selected())
	_set_connection_ui(PoolNetwork.is_connected_to_game())
	if PoolNetwork.is_connected_to_game():
		_show_rooms(PoolNetwork.public_rooms)
		PoolNetwork.refresh_rooms()
		status.text = "Connected. Create or join a room."

func _set_connection_ui(online: bool) -> void:
	connect_button.disabled = online
	disconnect_button.disabled = not online
	address.editable = not online
	%SingleButton.disabled = online
	browser.visible = online and PoolNetwork.current_room.is_empty()
	room_panel.visible = online and not PoolNetwork.current_room.is_empty()

func _connect_pressed() -> void:
	connect_button.disabled = true
	disconnect_button.disabled = false
	status.text = "Connecting..."
	var err := PoolNetwork.connect_to_server(address.text)
	if err != OK:
		_disconnected(error_string(err))

func _connected() -> void:
	_set_connection_ui(true)
	status.text = "Connected. Create or join a room."

func _disconnected(reason: String) -> void:
	_set_connection_ui(false)
	status.text = reason

func _show_rooms(data: Array) -> void:
	room_list.clear()
	for room in data:
		var index := room_list.add_item("%s — %d/%d" % [room["name"], room["count"], room["capacity"]])
		room_list.set_item_metadata(index, room["code"])

func _join_selected() -> void:
	var selected := room_list.get_selected_items()
	if selected.is_empty():
		_show_error("Select a room first.")
		return
	PoolNetwork.join_room(str(room_list.get_item_metadata(selected[0])), player_name.text)

func _show_room(room: Dictionary) -> void:
	_set_connection_ui(PoolNetwork.is_connected_to_game())
	if room.is_empty():
		status.text = "Back in room browser."
		return
	status.text = "Joining pool room..."
	_load_pool_room.call_deferred()

func _load_pool_room() -> void:
	if loading_room or PoolNetwork.current_room.is_empty():
		return
	loading_room = true
	var err := get_tree().change_scene_to_file("res://objects/pool_room.tscn")
	if err != OK:
		loading_room = false
		_show_error("Could not load pool room: " + error_string(err))
		PoolNetwork.leave_room()

func _copy_code() -> void:
	if not PoolNetwork.current_room.is_empty():
		DisplayServer.clipboard_set(str(PoolNetwork.current_room["code"]))

func _show_error(message: String) -> void:
	status.text = message
