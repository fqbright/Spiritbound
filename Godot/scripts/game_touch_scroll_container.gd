extends ScrollContainer
class_name TouchScrollContainer

# Fired when a drag ends, carrying the full press-to-release delta, whether or not that axis
# is actually scrollable — a screen with allow_horizontal=false (the map) still tracks the
# horizontal component of the drag, and uses this to drive its own left/right swipe gesture
# instead of duplicating touch-tracking logic.
signal swipe_released(delta: Vector2)

# Scroll position is kept as a float and only rounded on the way out; tracking it as an
# int loses every sub-pixel step and is what made slow drags feel like they stuttered.
var _touch_start := Vector2.ZERO
var _last_pos := Vector2.ZERO
var _last_time := 0.0
var _is_touching := false
var _is_dragging := false
var _velocity := Vector2.ZERO
var _pos := Vector2.ZERO
var drag_threshold := 8.0
var allow_horizontal := false
var allow_vertical := true
@export var show_vertical_scrollbar: bool = false: set = _set_show_vertical_scrollbar

# Fraction of the fling speed surviving one second. Lower stops sooner.
const FRICTION := 0.06
const MIN_SPEED := 8.0
const MAX_SPEED := 6000.0

func _set_show_vertical_scrollbar(val: bool) -> void:
	show_vertical_scrollbar = val
	if is_inside_tree():
		_apply_scrollbar_style()

func _apply_scrollbar_style() -> void:
	var v_bar := get_v_scroll_bar()
	if show_vertical_scrollbar:
		vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		if v_bar:
			v_bar.visible = true
			v_bar.modulate.a = 1.0
			v_bar.custom_minimum_size = Vector2(6, 0)
			v_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var track := StyleBoxFlat.new()
			track.bg_color = Color("0a1418", 0.55)
			track.set_corner_radius_all(3)
			v_bar.add_theme_stylebox_override("scroll", track)
			var grabber := StyleBoxFlat.new()
			grabber.bg_color = Color("c49b4f", 0.72)
			grabber.set_corner_radius_all(3)
			var grabber_active := StyleBoxFlat.new()
			grabber_active.bg_color = Color("e5be6e", 0.90)
			grabber_active.set_corner_radius_all(3)
			v_bar.add_theme_stylebox_override("grabber", grabber)
			v_bar.add_theme_stylebox_override("grabber_highlight", grabber_active)
			v_bar.add_theme_stylebox_override("grabber_pressed", grabber_active)
	else:
		vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
		if v_bar:
			v_bar.visible = false
			v_bar.modulate.a = 0.0
			v_bar.custom_minimum_size = Vector2.ZERO
			v_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
			v_bar.add_theme_stylebox_override("scroll", StyleBoxEmpty.new())
			var empty := StyleBoxEmpty.new()
			v_bar.add_theme_stylebox_override("grabber", empty)
			v_bar.add_theme_stylebox_override("grabber_highlight", empty)
			v_bar.add_theme_stylebox_override("grabber_pressed", empty)

func _ready() -> void:
	set_process(true)
	mouse_filter = Control.MOUSE_FILTER_PASS
	_pos = Vector2(float(scroll_horizontal), float(scroll_vertical))

	if horizontal_scroll_mode != ScrollContainer.SCROLL_MODE_DISABLED:
		horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER

	_apply_scrollbar_style()

	var h_bar := get_h_scroll_bar()
	if h_bar:
		h_bar.visible = false
		h_bar.modulate.a = 0.0
		h_bar.custom_minimum_size = Vector2.ZERO
		h_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h_bar.add_theme_stylebox_override("scroll", StyleBoxEmpty.new())
		var empty := StyleBoxEmpty.new()
		h_bar.add_theme_stylebox_override("grabber", empty)
		h_bar.add_theme_stylebox_override("grabber_highlight", empty)
		h_bar.add_theme_stylebox_override("grabber_pressed", empty)

func _limits() -> Vector2:
	var v_bar := get_v_scroll_bar()
	var h_bar := get_h_scroll_bar()
	var max_y: float = maxf(0.0, v_bar.max_value - v_bar.page) if v_bar else 0.0
	var max_x: float = maxf(0.0, h_bar.max_value - h_bar.page) if h_bar else 0.0
	return Vector2(max_x, max_y)

func _apply(offset: Vector2) -> void:
	var limit := _limits()
	if allow_horizontal:
		_pos.x = clampf(_pos.x + offset.x, 0.0, limit.x)
		scroll_horizontal = int(round(_pos.x))
	if allow_vertical:
		_pos.y = clampf(_pos.y + offset.y, 0.0, limit.y)
		scroll_vertical = int(round(_pos.y))

static var is_any_dragging := false
static var last_drag_finish_msec := 0

func _press(pos: Vector2) -> void:
	if not get_global_rect().has_point(pos): return
	_is_touching = true
	_is_dragging = false
	is_any_dragging = false
	_touch_start = pos
	_last_pos = pos
	_last_time = Time.get_ticks_msec() / 1000.0
	_velocity = Vector2.ZERO
	_pos = Vector2(float(scroll_horizontal), float(scroll_vertical))

func _drag_to(pos: Vector2) -> void:
	if not _is_touching: return
	var now := Time.get_ticks_msec() / 1000.0
	var dt: float = maxf(now - _last_time, 0.004)
	var delta: Vector2 = pos - _last_pos
	_last_pos = pos
	_last_time = now
	if not _is_dragging and (pos - _touch_start).length() > drag_threshold:
		_is_dragging = true
		is_any_dragging = true
	if not _is_dragging: return
	get_viewport().set_input_as_handled()
	_apply(-delta)
	# Blend towards the instantaneous speed so one jittery sample cannot define the fling.
	var instant: Vector2 = (-delta / dt).limit_length(MAX_SPEED)
	_velocity = _velocity.lerp(instant, 0.4)

func _release() -> void:
	if not _is_touching: return
	_is_touching = false
	if _is_dragging:
		get_viewport().set_input_as_handled()
		_is_dragging = false
		is_any_dragging = false
		last_drag_finish_msec = Time.get_ticks_msec()
		# A finger resting before release should stop the list, not fling it.
		if (Time.get_ticks_msec() / 1000.0) - _last_time > 0.09: _velocity = Vector2.ZERO
		swipe_released.emit(_last_pos - _touch_start)
	else:
		is_any_dragging = false
		_velocity = Vector2.ZERO

func _input(event: InputEvent) -> void:
	if not is_visible_in_tree(): return
	if event is InputEventScreenTouch:
		if event.pressed: _press(event.position)
		else: _release()
	elif event is InputEventScreenDrag:
		_drag_to(event.position)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed: _press(event.position)
		else: _release()
	elif event is InputEventMouseMotion:
		_drag_to(event.position)

func _process(delta: float) -> void:
	if _is_touching or _velocity.length() < MIN_SPEED: return
	_apply(_velocity * delta)
	var limit := _limits()
	# Kill the glide at the ends instead of grinding against them.
	if allow_vertical and (_pos.y <= 0.0 or _pos.y >= limit.y): _velocity.y = 0.0
	if allow_horizontal and (_pos.x <= 0.0 or _pos.x >= limit.x): _velocity.x = 0.0
	_velocity *= pow(FRICTION, delta)
	if _velocity.length() < MIN_SPEED: _velocity = Vector2.ZERO


