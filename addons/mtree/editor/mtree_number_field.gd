@tool
class_name MTreeNumberField
extends LineEdit
## Touch-friendly number field (adapted from the DragNumber in the dock plugin you sent):
## drag right/up = increase, left/down = decrease; a short tap opens the keyboard to type.

signal value_changed(new_value: float)
signal drag_started
signal drag_ended

const PIXELS_PER_STEP := 8.0
const TAP_LIMIT := 8.0

var value: float = 0.0
var min_value: float = -INF
var max_value: float = INF
var drag_step: float = 1.0  # change per 8 px of drag
var is_int: bool = false

var _pressed: bool = false
var _dragging: bool = false
var _moved: Vector2 = Vector2.ZERO
var _start: float = 0.0


func _init() -> void:
	editable = false
	selecting_enabled = false
	context_menu_enabled = false
	alignment = HORIZONTAL_ALIGNMENT_CENTER
	custom_minimum_size = Vector2(110, 44)
	text_submitted.connect(_on_submitted)
	focus_exited.connect(_finish_typing)


func _notification(what: int) -> void:
	if what == NOTIFICATION_EXIT_TREE and _dragging:  # never leave the preview stuck in low quality
		_dragging = false
		_pressed = false
		drag_ended.emit()


func setup(v: float, min_v: float, max_v: float, step: float, as_int: bool) -> void:
	min_value = min_v
	max_value = max_v
	drag_step = step
	is_int = as_int
	virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_DEFAULT if min_v < 0.0 else (LineEdit.KEYBOARD_TYPE_NUMBER if as_int else LineEdit.KEYBOARD_TYPE_NUMBER_DECIMAL)
	set_value(v, false)


func set_value(v: float, emit: bool = true) -> void:
	v = clampf(v, min_value, max_value)
	v = roundf(v) if is_int else snappedf(v, 0.0001)
	var changed := not is_equal_approx(v, value)
	value = v
	text = _format(v)
	if emit and changed:
		value_changed.emit(v)


func _format(v: float) -> String:
	if is_int:
		return str(int(v))
	var s := String.num(v, 4)
	if "." in s:
		s = s.rstrip("0")
		if s.ends_with("."):
			s += "0"
	return s


func _gui_input(event: InputEvent) -> void:
	if editable:
		return  # typing: let LineEdit handle input
	if event is InputEventScreenDrag or event is InputEventScreenTouch:
		accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		if event.pressed:
			_pressed = true
			_dragging = false
			_moved = Vector2.ZERO
			_start = value
		elif _pressed:
			_pressed = false
			if _dragging:
				_dragging = false
				drag_ended.emit()
			else:
				editable = true
				grab_focus()
				edit()
				select_all()
	elif event is InputEventMouseMotion and _pressed:
		accept_event()
		_moved += event.relative
		if not _dragging and _moved.length() > TAP_LIMIT:
			_dragging = true
			drag_started.emit()
		if _dragging:
			var steps := int((_moved.x - _moved.y) / PIXELS_PER_STEP)
			set_value(_start + steps * drag_step, true)


func _on_submitted(_t: String) -> void:
	_finish_typing()


func _finish_typing() -> void:
	if not editable:
		return
	var typed := text.replace(",", ".")
	editable = false
	if typed.is_valid_float():
		set_value(typed.to_float(), true)
	else:
		text = _format(value)
