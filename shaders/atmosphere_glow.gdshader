shader_type canvas_item;

uniform vec4 glow_color : source_color = vec4(0.4, 0.75, 1.0, 0.8);
uniform vec4 burn_color : source_color = vec4(1.0, 0.35, 0.1, 0.9);
uniform float glow_intensity : hint_range(0.0, 3.0) = 1.2;
uniform float glow_falloff : hint_range(0.5, 10.0) = 2.5;
uniform float burn_mix : hint_range(0.0, 1.0) = 0.0;
uniform float glow_height : hint_range(0.0, 1.0) = 0.6;

void fragment() {
	// Vertical position - 0 at bottom (planet edge), 1 at top (space)
	float vertical = UV.y;
	
	// Glow is strongest at the bottom, fading upward
	float glow_factor = pow(max(0.0, 1.0 - vertical / glow_height), glow_falloff);
	glow_factor *= glow_intensity;
	
	// Add slight horizontal falloff at edges for curved appearance
	float horizontal_center = abs(UV.x - 0.5) * 2.0;
	float horizontal_falloff = 1.0 - pow(horizontal_center, 3.0) * 0.3;
	glow_factor *= horizontal_falloff;
	
	// Mix between normal glow and burn color
	vec4 current_color = mix(glow_color, burn_color, burn_mix);
	
	// Apply glow with soft alpha
	float alpha = clamp(glow_factor * current_color.a, 0.0, 1.0);
	COLOR = vec4(current_color.rgb, alpha);
}
