class_name TrichatBrain
extends Node

## Fake "AI": scores the prompt against every question in the JSON and returns the best answer.
##
## JSON format (see trichat_responses.json):
##   "fallback":  list of replies used when nothing matches well enough.
##   "too_vague": list of replies for prompts with one meaningful word or less (e.g. "campus").
##   "responses": { "question | alternate phrasing | ...": answer or [answer, answer, ...] }
## An answer is a string, or { "text": "...", "sites": ["site_key", ...] } to show site tags.
## Site keys map to scenes in Trichat's `site_links` (Inspector).
## Short prompts like "thanks" still work when they are listed as a phrasing themselves.

@export var responses: JSON
## Minimum match score (0-1) before an answer is used instead of a fallback.
@export_range(0.0, 1.0, 0.01) var match_threshold: float = 0.6
## Share of the prompt's meaningful words that must belong to the matched answer's topic
## (all of its phrasings together). Stops "i hate campus news" from matching "campus news".
@export_range(0.0, 1.0, 0.01) var min_topic_share: float = 0.75
## Scales how many typos a word may have and still count (0 = exact spelling only).
@export_range(0.0, 2.0, 0.05) var typo_tolerance: float = 1.0
## A prompt with at most one meaningful word must be this similar to a whole listed phrasing
## (or be that phrasing's only meaningful word), otherwise it gets a "too vague" reply.
@export_range(0.0, 1.0, 0.01) var short_prompt_threshold: float = 0.85

# Filler that says nothing about which question was meant.
const STOP_WORDS: PackedStringArray = [
	"a", "an", "the", "is", "are", "was", "were", "be", "been", "am", "do", "does", "did",
	"i", "im", "ive", "me", "my", "you", "your", "we", "our", "it", "its", "this", "that", "these", "those",
	"to", "of", "in", "on", "at", "for", "with", "about", "from", "by", "as", "and", "or", "but",
	"can", "could", "would", "should", "will", "please", "tell", "know", "hey", "hi", "trichat",
	"what", "whats", "who", "how", "why", "when", "where", "which",
	"so", "just", "any", "some", "there", "if", "then", "like", "really", "actually", "honestly",
	"much", "very", "lot", "ok", "okay", "um", "uh", "anyone", "think", "wonder", "wondering",
]
const DEFAULT_FALLBACK := "As an AI chatbot, I cannot help you with that request."
## Match credit for a misspelled word, slightly below an exact match.
const TYPO_CREDIT := 0.9
const KEYBOARD_ROWS: PackedStringArray = ["qwertyuiop", "asdfghjkl", "zxcvbnm"]

var _questions: Array[Dictionary] = []
var _vocabulary: Dictionary = {}  # every keyword used by any phrasing -> true
var _fallbacks: Array = []
var _too_vague: Array = []
var _key_positions: Dictionary = {}  # letter -> Vector2 on a QWERTY keyboard
var _non_word := RegEx.create_from_string("[^a-z0-9]+")


func _ready() -> void:
	for row in KEYBOARD_ROWS.size():
		for column in KEYBOARD_ROWS[row].length():
			_key_positions[KEYBOARD_ROWS[row][column]] = Vector2(column + row * 0.5, row)

	if !responses || !(responses.data is Dictionary):
		push_error("TrichatBrain: 'responses' must be a JSON resource containing an object.")
		return

	var data: Dictionary = responses.data
	_fallbacks = _as_array(data.get("fallback", []))
	_too_vague = _as_array(data.get("too_vague", []))
	var table: Dictionary = data.get("responses", {})
	for key: String in table:
		var answers := _as_array(table[key])
		var topic := PackedStringArray()
		var group: Array[Dictionary] = []
		for question in key.split("|", false):
			var normalized := _normalize(question)
			if normalized.is_empty():
				continue
			var words := _keywords(normalized, false)
			for word in words:
				_vocabulary[word] = true
				if !topic.has(word):
					topic.append(word)
			group.append({ "text": normalized, "words": words, "answers": answers })
		# Every phrasing of an answer shares one topic vocabulary.
		for question in group:
			question["topic"] = topic
			_questions.append(question)


## Returns { "text": String, "sites": Array of site keys }.
func reply(prompt: String) -> Dictionary:
	var text := _normalize(prompt)
	var words := _keywords(text, true)
	if words.size() <= 1:
		return _reply_to_short(text, words)

	var best_score := 0.0
	var best_answers: Array = []

	for question in _questions:
		var score := _score(words, question.words, question.topic)
		if score > best_score:
			best_score = score
			best_answers = question.answers

	if best_score >= match_threshold && !best_answers.is_empty():
		return _to_answer(best_answers.pick_random())
	return _pick(_fallbacks)


# One keyword can't say which question was meant, so it has to be a whole phrasing,
# or the only meaningful word of one ("thank you so much" -> "thank you").
func _reply_to_short(text: String, words: PackedStringArray) -> Dictionary:
	var best_score := 0.0
	var best_answers: Array = []
	for question in _questions:
		var score := 1.0 if _is_typo_of(text, question.text) else text.similarity(question.text)
		if words.size() == 1 && question.words.size() == 1:
			score = maxf(score, _word_match(words[0], question.words))
		if score > best_score:
			best_score = score
			best_answers = question.answers

	if best_score >= short_prompt_threshold && !best_answers.is_empty():
		return _to_answer(best_answers.pick_random())
	return _pick(_too_vague if !_too_vague.is_empty() else _fallbacks)


func _pick(replies: Array) -> Dictionary:
	return _to_answer(DEFAULT_FALLBACK if replies.is_empty() else replies.pick_random())


# F1 of: how much of this phrasing the prompt covers, and how much of the prompt is on the answer's topic.
# Prompts with too many off-topic words score 0 no matter how well they cover the phrasing.
func _score(words: PackedStringArray, q_words: PackedStringArray, topic: PackedStringArray) -> float:
	if q_words.is_empty():
		return 0.0

	var recall := _coverage(q_words, words)
	var precision := _coverage(words, topic)
	if precision < min_topic_share || recall + precision == 0.0:
		return 0.0
	return 2.0 * recall * precision / (recall + precision)


# Fraction of `words` that have a match in `targets`.
func _coverage(words: PackedStringArray, targets: PackedStringArray) -> float:
	var hits := 0.0
	for word in words:
		hits += _word_match(word, targets)
	return hits / words.size()


func _word_match(word: String, candidates: PackedStringArray) -> float:
	var best := 0.0
	for candidate in candidates:
		if candidate == word:
			return 1.0
		if best < TYPO_CREDIT && (_is_typo_of(word, candidate) || _is_typo_of(candidate, word)):
			best = TYPO_CREDIT
	return best


func _normalize(text: String) -> String:
	return _non_word.sub(text.to_lower().replace("'", ""), " ", true).strip_edges()


## [param drop_filler_typos] also drops misspelled filler ("ther", "teh") that isn't a known keyword.
func _keywords(normalized: String, drop_filler_typos: bool) -> PackedStringArray:
	var result := PackedStringArray()
	for word in normalized.split(" ", false):
		if STOP_WORDS.has(word):
			continue
		var singular := _singular(word)
		if drop_filler_typos && !_vocabulary.has(singular) && _is_filler_typo(word):
			continue
		if !result.has(singular):
			result.append(singular)
	return result


# Rough plural folding so "werewolves", "werewolfs" and "werewolf" are the same word.
func _singular(word: String) -> String:
	if word.length() <= 3:
		return word
	if word.ends_with("ves"):
		return word.left(-3) + "f"
	if word.ends_with("ies"):
		return word.left(-3) + "y"
	if word.ends_with("s") && !word.ends_with("ss"):
		return word.left(-1)
	return word


func _is_filler_typo(word: String) -> bool:
	if word.length() < 3:
		return false
	for stop in STOP_WORDS:
		if stop.length() < 3 || absi(stop.length() - word.length()) > 1:
			continue
		# Three-letter filler only counts when the letters are swapped ("teh"); a different
		# letter is too likely to be a real word ("ate" is not "are").
		if stop.length() == 3 && _sorted_letters(word) != _sorted_letters(stop):
			continue
		if _typo_cost(word, stop) <= (0.5 if stop.length() == 3 else 0.75):
			return true
	return false


func _sorted_letters(word: String) -> String:
	var letters := Array(word.split(""))
	letters.sort()
	return "".join(letters)


# -- typo model ----------------------------------------------------------------
# Edit distance where the likely slips are cheap: a neighbouring key (0.5), a swapped
# pair (0.5), an extra key beside the intended one (0.5), a missed doubled letter (0.5).
# Other missing letters cost 0.75; anything else costs 1.

func _is_typo_of(typed: String, target: String) -> bool:
	var length := maxi(typed.length(), target.length())
	var allowance := 0.5 if length <= 3 else (0.75 if length <= 5 else (1.5 if length <= 8 else 2.0))
	allowance *= typo_tolerance
	if allowance <= 0.0 || absi(typed.length() - target.length()) * 0.5 > allowance:
		return false
	return _typo_cost(typed, target) <= allowance


func _typo_cost(typed: String, target: String) -> float:
	var n := typed.length()
	var m := target.length()
	var w := m + 1
	var d := PackedFloat32Array()
	d.resize((n + 1) * w)
	for i in range(1, n + 1):
		d[i * w] = d[(i - 1) * w] + _extra_cost(typed, i - 1)
	for j in range(1, m + 1):
		d[j] = d[j - 1] + _missing_cost(target, j - 1)

	for i in range(1, n + 1):
		for j in range(1, m + 1):
			var a := typed[i - 1]
			var b := target[j - 1]
			var swap_cost := 0.0 if a == b else (0.5 if _keys_adjacent(a, b) else 1.0)
			var best := d[(i - 1) * w + j - 1] + swap_cost
			best = minf(best, d[(i - 1) * w + j] + _extra_cost(typed, i - 1))
			best = minf(best, d[i * w + j - 1] + _missing_cost(target, j - 1))
			if i > 1 && j > 1 && a == target[j - 2] && typed[i - 2] == b:
				best = minf(best, d[(i - 2) * w + j - 2] + 0.5)
			d[i * w + j] = best
	return d[n * w + m]


# A typed letter that shouldn't be there: cheap when it doubles or sits beside a neighbour's key.
func _extra_cost(s: String, k: int) -> float:
	var c := s[k]
	if (k > 0 && (c == s[k - 1] || _keys_adjacent(c, s[k - 1]))) \
			|| (k + 1 < s.length() && (c == s[k + 1] || _keys_adjacent(c, s[k + 1]))):
		return 0.5
	return 1.0


# A letter the player skipped: cheap when it was one of a doubled pair.
func _missing_cost(s: String, k: int) -> float:
	var c := s[k]
	if (k > 0 && c == s[k - 1]) || (k + 1 < s.length() && c == s[k + 1]):
		return 0.5
	return 0.75


func _keys_adjacent(a: String, b: String) -> bool:
	if !_key_positions.has(a) || !_key_positions.has(b):
		return false
	var offset: Vector2 = _key_positions[a] - _key_positions[b]
	return absf(offset.x) <= 1.0 && absf(offset.y) <= 1.0


func _as_array(value: Variant) -> Array:
	if value is Array:
		return value
	return [value]


# An answer is either plain text or { "text": ..., "sites": [...] }.
func _to_answer(value: Variant) -> Dictionary:
	if value is Dictionary:
		return { "text": str(value.get("text", "")), "sites": _as_array(value.get("sites", [])) }
	return { "text": str(value), "sites": [] }
