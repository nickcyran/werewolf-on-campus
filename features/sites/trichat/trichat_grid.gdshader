shader_type canvas_item;

// Square grid that is strongest at the left/right edges and fades out toward the center.

uniform vec4 line_color : source_color = vec4(0.777, 0.780, 0.774, 1.0);
uniform float cell_size = 34.0;
uniform float line_width = 1.0;
uniform float opacity : hint_range(0.0, 1.0) = 0.7;
// Fraction of the width, measured from each side, where the grid has fully faded.
uniform float fade_start : hint_range(0.02, 0.48) = 0.29;
uniform float edge_alpha : hint_range(0.0, 1.0) = 0.55;
uniform float mid_alpha : hint_range(0.0, 1.0) = 0.2;

varying vec2 local_pos;

void vertex() {
	local_pos = VERTEX;
}

void fragment() {
	vec2 cell = mod(local_pos, cell_size);
	float line = max(step(cell.x, line_width), step(cell.y, line_width));

	float edge = min(UV.x, 1.0 - UV.x);
	float soft = max(0.0, fade_start - 0.14);
	float mask;
	if (edge < soft) {
		mask = mix(edge_alpha, mid_alpha, edge / soft);
	} else {
		mask = mix(mid_alpha, 0.0, clamp((edge - soft) / (fade_start - soft), 0.0, 1.0));
	}

	COLOR = vec4(line_color.rgb, line_color.a * line * mask * opacity);
}
