extends Node

## The one Trichat conversation, shared by every Trichat tab and kept after tabs close.

signal message_added(message: Dictionary)
signal state_changed(state: State)

enum State { IDLE, THINKING, TYPING }

## Random delay range (seconds) the "thinking" animation plays before the answer starts typing.
@export var think_time_min: float = 1.0
@export var think_time_max: float = 2.2
## Typing speed of answers.
@export var characters_per_second: float = 55.0

@onready var _brain: TrichatBrain = %Brain

## Each entry: { "from_user": bool, "text": String, "sites": Array }.
## Answers also carry "started_at" and "duration" (seconds) so every tab types them in sync.
var messages: Array[Dictionary] = []
var state := State.IDLE

# Bumped on reset so answers still pending from the old game are dropped.
var _generation := 0
var _bbcode := RegEx.create_from_string("\\[[^\\]]*\\]")


func is_busy() -> bool:
	return state != State.IDLE


func now() -> float:
	return Time.get_ticks_msec() / 1000.0


func send(text: String) -> void:
	if is_busy():
		return

	_add({ "from_user": true, "text": text, "sites": [] })
	_set_state(State.THINKING)

	var generation := _generation
	await get_tree().create_timer(randf_range(think_time_min, think_time_max)).timeout
	if generation != _generation:
		return

	var answer := _brain.reply(text)
	answer.from_user = false
	answer.started_at = now()
	answer.duration = _bbcode.sub(answer.text, "", true).length() / characters_per_second
	_set_state(State.TYPING)
	_add(answer)

	await get_tree().create_timer(answer.duration).timeout
	if generation != _generation:
		return
	_set_state(State.IDLE)


func reset() -> void:
	_generation += 1
	messages.clear()
	_set_state(State.IDLE)


func _add(message: Dictionary) -> void:
	messages.append(message)
	message_added.emit(message)


func _set_state(value: State) -> void:
	if state == value:
		return
	state = value
	state_changed.emit(state)
