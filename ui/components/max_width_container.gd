@tool
class_name MaxWidthContainer
extends Container

## Children fill the height and are centered horizontally, never wider than this (like CSS max-width).
@export var max_width: float = 640.0:
	set(value):
		max_width = value
		update_minimum_size()
		queue_sort()


func _notification(what: int) -> void:
	if what != NOTIFICATION_SORT_CHILDREN:
		return

	var width := minf(size.x, max_width)
	var rect := Rect2((size.x - width) / 2.0, 0.0, width, size.y)
	for child in get_children():
		if child is Control && child.visible && !child.top_level:
			fit_child_in_rect(child, rect)


func _get_minimum_size() -> Vector2:
	var result := Vector2.ZERO
	for child in get_children():
		if child is Control && child.visible && !child.top_level:
			var child_min: Vector2 = child.get_combined_minimum_size()
			result.x = maxf(result.x, minf(child_min.x, max_width))
			result.y = maxf(result.y, child_min.y)
	return result
