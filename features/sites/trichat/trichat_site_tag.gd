class_name TrichatSiteTag
extends Button

## Emitted on click with the site scene this tag links to.
signal site_requested(scene: PackedScene)

var _scene: PackedScene


func _ready() -> void:
	pressed.connect(func() -> void: site_requested.emit(_scene))


## The label comes from the site's root Site node.
func configure(scene: PackedScene) -> void:
	_scene = scene
	text = str(_root_property(&"site_name", scene.resource_path.get_file().get_basename()))


func _root_property(prop: StringName, fallback: Variant) -> Variant:
	var state := _scene.get_state()
	for i in state.get_node_property_count(0):
		if state.get_node_property_name(0, i) == prop:
			return state.get_node_property_value(0, i)
	return fallback
