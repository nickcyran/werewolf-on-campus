class_name TrichatMessage
extends VBoxContainer

## Emitted once a typed-out body (and its tags) is fully shown.
signal revealed

## Label shown above assistant messages.
@export var author: String = "TriChat"
@export_multiline var body: String = ""
## Player messages are right-aligned bubbles; assistant messages are plain text with a label.
@export var from_user: bool = false
## Widest a player bubble may grow, as a fraction of the message width.
@export_range(0.1, 1.0, 0.01) var user_max_width_ratio: float = 0.72

@onready var _user_row: HBoxContainer = %UserRow
@onready var _user_bubble: PanelContainer = %UserBubble
@onready var _user_text: Label = %UserText
@onready var _assistant_block: VBoxContainer = %AssistantBlock
@onready var _author_label: Label = %Author
@onready var _text: RichTextLabel = %Text
@onready var _tags: HFlowContainer = %Tags

var _pending_tags: Array[Control] = []
var _reveal_start := 0.0
var _reveal_duration := 0.0


func _ready() -> void:
	resized.connect(_fit_user_bubble)
	_apply()
	_flush_tags()
	_update_reveal()


func _process(_delta: float) -> void:
	_update_reveal()


## Types the body out over `duration` seconds, counted from `start_time` (TrichatSession.now()).
## Tags appear once the text is complete.
func reveal(start_time: float, duration: float) -> void:
	_reveal_start = start_time
	_reveal_duration = duration
	if is_node_ready():
		_update_reveal()


func is_revealed() -> bool:
	return _reveal_duration <= 0.0 || TrichatSession.now() >= _reveal_start + _reveal_duration


func configure(p_author: String, p_body: String, p_from_user: bool) -> void:
	author = p_author
	body = p_body
	from_user = p_from_user

	if is_node_ready():
		_apply()


## Adds a control (e.g. a site tag) to the row under the message body.
func add_tag(tag: Control) -> void:
	_pending_tags.append(tag)
	if is_node_ready():
		_flush_tags()


# Tags added before _ready (e.g. while the tab is in the background) wait here.
func _flush_tags() -> void:
	for tag in _pending_tags:
		_tags.add_child(tag)
	_pending_tags.clear()
	_tags.visible = _tags.get_child_count() > 0 && is_revealed()


func _update_reveal() -> void:
	var done := is_revealed()
	_text.visible_ratio = 1.0 if done else (TrichatSession.now() - _reveal_start) / _reveal_duration
	_tags.visible = _tags.get_child_count() > 0 && done
	if done && is_processing():
		revealed.emit()
	set_process(!done)


func _apply() -> void:
	_user_row.visible = from_user
	_assistant_block.visible = !from_user
	_user_text.text = body
	_author_label.text = author
	_text.text = body
	_fit_user_bubble()


# The bubble hugs short text and wraps once it reaches the max width.
func _fit_user_bubble() -> void:
	if !from_user || size.x <= 0.0:
		return

	var font := _user_text.get_theme_font(&"font")
	var font_size := _user_text.get_theme_font_size(&"font_size")
	var text_width := font.get_multiline_string_size(body, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var padding := _user_bubble.get_theme_stylebox(&"panel").get_minimum_size().x
	var max_width := size.x * user_max_width_ratio - padding
	_user_text.custom_minimum_size.x = ceilf(clampf(text_width + 2.0, 0.0, max_width))
