shader_type canvas_item;

uniform float intensity : hint_range(0.0, 1.0) = 0.5;
uniform vec4 glow_color : source_color = vec4(1.0, 0.5, 0.2, 1.0);
uniform float edge_thickness : hint_range(0.05, 0.4) = 0.15;
uniform float glow_softness : hint_range(0.01, 0.3) = 0.1;

void fragment() {
	vec2 uv = UV;
	
	float dist_left = uv.x;
	float dist_right = 1.0 - uv.x;
	float dist_top = uv.y;
	float dist_bottom = 1.0 - uv.y;
	
	float dist_to_edge = min(min(dist_left, dist_right), min(dist_top, dist_bottom));
	
	float glow_start = edge_thickness;
	float glow_end = edge_thickness + glow_softness;
	float glow = 1.0 - smoothstep(0.0, glow_start, dist_to_edge);
	glow += (1.0 - smoothstep(glow_start, glow_end, dist_to_edge)) * 0.4;
	
	glow *= intensity;
	
	vec4 final_color = glow_color;
	final_color.a = glow * glow_color.a;
	
	COLOR = final_color;
}
