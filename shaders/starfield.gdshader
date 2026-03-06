shader_type canvas_item;

uniform float star_density : hint_range(0.0, 0.01) = 0.002;
uniform float twinkle_speed : hint_range(0.0, 5.0) = 0.8;
uniform float star_size_variation : hint_range(0.0, 1.0) = 0.5;
uniform vec4 star_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform vec4 background_color : source_color = vec4(0.02, 0.02, 0.05, 1.0);

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float hash2(vec2 p) {
	return fract(sin(dot(p, vec2(269.5, 183.3))) * 43758.5453);
}

void fragment() {
	vec2 grid_size = vec2(600.0, 400.0);
	vec2 grid = floor(UV * grid_size);
	vec2 grid_uv = fract(UV * grid_size);
	
	// Determine if this cell has a star
	float star_chance = hash(grid);
	float is_star = step(1.0 - star_density, star_chance);
	
	// Star position within cell (slightly randomized)
	vec2 star_pos = vec2(hash(grid + 0.1), hash(grid + 0.2)) * 0.6 + 0.2;
	float dist = distance(grid_uv, star_pos);
	
	// Star size varies
	float base_size = 0.08 + hash2(grid) * 0.12 * star_size_variation;
	float star_shape = smoothstep(base_size, 0.0, dist);
	
	// Brightness variation
	float brightness = hash(grid + 0.5) * 0.6 + 0.4;
	
	// Subtle twinkle effect
	float twinkle = sin(TIME * twinkle_speed + hash(grid) * 6.28318) * 0.15 + 0.85;
	
	// Combine
	float star_value = is_star * star_shape * brightness * twinkle;
	
	// Mix background with star color
	vec3 final_color = mix(background_color.rgb, star_color.rgb, star_value);
	COLOR = vec4(final_color, 1.0);
}
