extends Control
class_name PoolShotInterface
## UI only. The game/server will consume the requested shot, not this scene.
signal shoot_requested(direction: Vector3, power: float)
signal cancelled

@onready var dial = %AimDial
@onready var angle_input: SpinBox = %AngleInput
@onready var power_slider: HSlider = %PowerSlider
@onready var power_value: Label = %PowerValue
@onready var shoot_button: Button = %ShootButton
@onready var cancel_button: Button = %CancelButton
@onready var status: Label = %Status

var previous_mouse_mode: Input.MouseMode = Input.MOUSE_MODE_VISIBLE
var mouse_mode_saved := false

func _ready() -> void:
	dial.angle_changed.connect(_on_dial_angle)
	angle_input.value_changed.connect(_on_value_changed)
	power_slider.value_changed.connect(_on_value_changed)
	shoot_button.pressed.connect(_on_shoot)
	cancel_button.pressed.connect(_on_cancel)
	_refresh_preview()

## Call only after adding the interface to the scene tree.
func open_shot(initial_direction: Vector3 = Vector3.FORWARD, initial_power: float = 0.35) -> void:
	if not mouse_mode_saved:
		previous_mouse_mode = Input.mouse_mode
		mouse_mode_saved = true
	var horizontal := Vector2(initial_direction.x, -initial_direction.z)
	var heading := 0.0
	if horizontal.length_squared() > 0.000001:
		heading = fposmod(roundf(rad_to_deg(atan2(horizontal.x, horizontal.y))), 360.0)
	angle_input.value = heading
	power_slider.value = clampf(initial_power, 0.0, 1.0) * 100.0
	status.text = "Aim with the dial or enter an angle."
	_refresh_preview()
	show()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	power_slider.grab_focus()

func close_shot() -> void:
	hide()
	if mouse_mode_saved:
		Input.mouse_mode = previous_mouse_mode
		mouse_mode_saved = false

func get_shot_direction() -> Vector3:
	var a := deg_to_rad(angle_input.value)
	return Vector3(sin(a), 0.0, -cos(a))

func get_shot_power() -> float:
	return power_slider.value / 100.0

func _on_dial_angle(degrees: float) -> void:
	angle_input.value = degrees
	_refresh_preview()

func _on_value_changed(_value: float) -> void:
	_refresh_preview()

func _refresh_preview() -> void:
	power_value.text = "%d%%" % int(power_slider.value)
	shoot_button.disabled = power_slider.value <= 0.0
	dial.set_preview(angle_input.value, get_shot_power())

func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		_on_cancel()

func _on_shoot() -> void:
	if get_shot_power() <= 0.0:
		return
	var direction := get_shot_direction()
	var power := get_shot_power()
	if get_tree().current_scene == self:
		status.text = "Preview: %d° / %d%% power" % [int(angle_input.value), int(power_slider.value)]
		print("[SHOT UI] direction=", direction, " power=", power)
		shoot_requested.emit(direction, power)
		return
	close_shot()
	shoot_requested.emit(direction, power)

func _on_cancel() -> void:
	if get_tree().current_scene == self:
		status.text = "Cancelled (standalone preview)."
		cancelled.emit()
		return
	close_shot()
	cancelled.emit()
