extends Site

## Emitted when the player sends a prompt.
signal prompt_submitted(text: String)

@export var message_scene: PackedScene
@export var site_tag_scene: PackedScene
## Keys used in the responses JSON "sites" lists, mapped to the site they open.
@export var site_links: Dictionary[String, PackedScene] = {}
@export var user_name: String = "You"
@export var assistant_name: String = "TriChat"
## Shown at the bottom of the transcript while TriChat is "thinking".
@export var thinking_scene: PackedScene

@onready var _input: TextEdit = %Input
@onready var _send_btn: Button = %SendBtn
@onready var _suggestions: HFlowContainer = %Suggestions
@onready var _transcript: VBoxContainer = %Transcript
@onready var _scroll: ScrollContainer = %TranscriptScroll

var _thinking_indicator: Control


func _ready() -> void:
	_input.text_changed.connect(_refresh_send_state)
	_input.gui_input.connect(_on_input_gui_input)
	_send_btn.pressed.connect(_submit)
	tree_entered.connect(_scroll_to_bottom)

	for chip in _suggestions.get_children():
		if chip is Button:
			(chip as Button).pressed.connect(_fill_input.bind((chip as Button).text))

	# Rebuild the shared conversation, then follow it live (also while this tab is in the background).
	for message in TrichatSession.messages:
		_show_message(message)
	_on_state_changed(TrichatSession.state)
	TrichatSession.message_added.connect(_show_message)
	TrichatSession.state_changed.connect(_on_state_changed)

	_refresh_send_state()
	_scroll_to_bottom()


# Keeps the newest text in view while an answer types out.
func _process(_delta: float) -> void:
	if is_inside_tree():
		_scroll.scroll_vertical = int(_scroll.get_v_scroll_bar().max_value)


# Enter sends, Shift+Enter drops a newline.
func _on_input_gui_input(event: InputEvent) -> void:
	if event is InputEventKey && event.pressed && !event.shift_pressed:
		if event.keycode == KEY_ENTER || event.keycode == KEY_KP_ENTER:
			_input.accept_event()
			_submit()


func _fill_input(text: String) -> void:
	_input.text = text
	_input.set_caret_column(text.length())
	_input.grab_focus()
	_refresh_send_state()


func _refresh_send_state() -> void:
	_send_btn.disabled = TrichatSession.is_busy() || _input.text.strip_edges().is_empty()


func _submit() -> void:
	var text := _input.text.strip_edges()
	if TrichatSession.is_busy() || text.is_empty():
		return

	_input.clear()
	prompt_submitted.emit(text)
	TrichatSession.send(text)


func _show_message(message: Dictionary) -> void:
	var from_user: bool = message.from_user
	var msg := _add_message(user_name if from_user else assistant_name, message.text, from_user)
	if message.has("started_at"):
		msg.reveal(message.started_at, message.duration)
		msg.revealed.connect(_scroll_to_bottom)
	for key in message.sites:
		_add_site_tag(msg, str(key))
	_scroll_to_bottom()


func _on_state_changed(state: int) -> void:
	var thinking := state == TrichatSession.State.THINKING
	if thinking && !_thinking_indicator:
		_thinking_indicator = thinking_scene.instantiate()
		_transcript.add_child(_thinking_indicator)
		_scroll_to_bottom()
	elif !thinking && _thinking_indicator:
		_transcript.remove_child(_thinking_indicator)
		_thinking_indicator.queue_free()
		_thinking_indicator = null

	set_process(state == TrichatSession.State.TYPING)
	_refresh_send_state()
	if state == TrichatSession.State.IDLE:
		_scroll_to_bottom()


func _add_message(author: String, body: String, from_user: bool) -> TrichatMessage:
	var msg: TrichatMessage = message_scene.instantiate()
	msg.configure(author, body, from_user)
	_transcript.add_child(msg)
	# Keep the thinking indicator below everything else.
	if _thinking_indicator:
		_transcript.move_child(_thinking_indicator, -1)
	return msg


func _add_site_tag(msg: TrichatMessage, key: String) -> void:
	var scene: PackedScene = site_links.get(key)
	if !scene:
		push_warning("Trichat: no site_links entry for '%s'." % key)
		return

	var tag: TrichatSiteTag = site_tag_scene.instantiate()
	tag.configure(scene)
	tag.site_requested.connect(request_new_tab)
	msg.add_tag(tag)


func _scroll_to_bottom() -> void:
	if !is_inside_tree():
		return
	await get_tree().process_frame
	if is_inside_tree():
		_scroll.scroll_vertical = int(_scroll.get_v_scroll_bar().max_value)
