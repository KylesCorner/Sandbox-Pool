extends Control
## Top-down heading selector. Up = world -Z; right = world +X.
signal angle_changed(degrees: float)

var angle_degrees: float = 0.0
var power: float = 0.35
var dragging := false

func _ready() -> void:
	mouse_default_cursor_shape = Control.CURSOR_CROSS
	resized.connect(queue_redraw)

func set_preview(degrees: float, normalized_power: float) -> void:
	angle_degrees = fposmod(degrees, 360.0)
	power = clampf(normalized_power, 0.0, 1.0)
	queue_redraw()

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		dragging = event.pressed
		if dragging:
			_pick_angle(event.position)
		accept_event()
	elif event is InputEventMouseMotion and dragging:
		_pick_angle(event.position)
		accept_event()

func _pick_angle(point: Vector2) -> void:
	var offset := point - size * 0.5
	if offset.length() < 8.0:
		return
	angle_degrees = fposmod(roundf(rad_to_deg(atan2(offset.x, -offset.y))), 360.0)
	angle_changed.emit(angle_degrees)
	queue_redraw()

func _draw() -> void:
	var center := size * 0.5
	var radius := minf(size.x, size.y) * 0.5 - 24.0
	if radius < 20.0:
		return
	var font := ThemeDB.fallback_font
	var muted := Color("9cb9ad")
	var accent := Color("f1c77b")
	draw_circle(center, radius, Color("173c32"), true, -1.0, true)
	draw_arc(center, radius, 0.0, TAU, 96, Color("61877a"), 1.5, true)
	draw_arc(center, radius * 0.67, 0.0, TAU, 72, Color("365c50"), 1.0, true)
	for i in range(36):
		var a := deg_to_rad(float(i) * 10.0)
		var axis := Vector2(sin(a), -cos(a))
		var major := i % 9 == 0
		draw_line(center + axis * (radius - (10.0 if major else 5.0)), center + axis * radius, muted if major else Color("52776b"), 2.0 if major else 1.0, true)
	var captions := ["0°", "90°", "180°", "270°"]
	for i in range(4):
		var a := deg_to_rad(float(i) * 90.0)
		var axis := Vector2(sin(a), -cos(a))
		var label: String = captions[i]
		var text_size := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12)
		var at := center + axis * (radius + 13.0) + Vector2(-text_size.x * 0.5, 4.0)
		draw_string(font, at, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, muted)
	var radians := deg_to_rad(angle_degrees)
	var direction := Vector2(sin(radians), -cos(radians))
	var side := Vector2(-direction.y, direction.x)
	# Show the cue behind the ball, and travel direction in front.
	var pullback := power * 23.0
	draw_line(center - direction * (radius - 14.0), center - direction * (16.0 + pullback), Color("b98a54"), 6.0, true)
	draw_line(center - direction * (23.0 + pullback), center - direction * (15.0 + pullback), Color("eee3c5"), 5.0, true)
	var tip := center + direction * lerpf(27.0, radius - 12.0, power)
	var arrow_base := tip - direction * 10.0
	draw_line(center + direction * 15.0, arrow_base, accent, 3.0, true)
	draw_colored_polygon(PackedVector2Array([tip, arrow_base + side * 5.0, arrow_base - side * 5.0]), accent)
	draw_circle(center, 13.0, Color("f3f2e8"), true, -1.0, true)
	draw_arc(center, 13.0, 0.0, TAU, 48, Color("b3c6bd"), 1.2, true)
	draw_circle(center + Vector2(-4.0, -4.0), 3.0, Color.WHITE, true, -1.0, true)
