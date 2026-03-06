shader_type canvas_item;

// Bow shock / leading edge effect for atmospheric re-entry
// Creates a bright compression wave at the leading edge of the station

uniform float time_scale : hint_range(0.5, 3.0) = 2.0;
uniform float intensity : hint_range(0.0, 2.0) = 1.0;
uniform float wave_thickness : hint_range(0.05, 0.5) = 0.15;
uniform float glow_falloff : hint_range(0.1, 1.0) = 0.4;

uniform vec4 color_core : source_color = vec4(1.0, 1.0, 1.0, 1.0);    // White center
uniform vec4 color_hot : source_color = vec4(1.0, 0.95, 0.7, 1.0);    // Bright yellow-white  
uniform vec4 color_glow : source_color = vec4(1.0, 0.6, 0.2, 0.8);    // Orange glow

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	
	float a = hash(i);
	float b = hash(i + vec2(1.0, 0.0));
	float c = hash(i + vec2(0.0, 1.0));
	float d = hash(i + vec2(1.0, 1.0));
	
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void fragment() {
	vec2 uv = UV;
	float time = TIME * time_scale;
	
	// The bow shock is brightest at the center-bottom, curving upward at edges
	// UV.y = 0 is top, UV.y = 1 is bottom (where the shock wave is)
	
	// Create a curved shock line - parabolic shape
	float curve_amount = 0.3;
	float curve = curve_amount * pow(uv.x - 0.5, 2.0) * 4.0;
	float shock_line_y = 1.0 - wave_thickness - curve;
	
	// Distance from the shock line
	float dist_from_shock = abs(uv.y - shock_line_y);
	
	// Add noise to the shock line for turbulent edge
	float edge_noise = noise(vec2(uv.x * 15.0, time * 3.0)) * 0.03;
	edge_noise += noise(vec2(uv.x * 8.0 - time * 2.0, time * 1.5)) * 0.02;
	dist_from_shock += edge_noise;
	
	// Core brightness - very bright at the shock line
	float core_width = wave_thickness * 0.3;
	float core = smoothstep(core_width, 0.0, dist_from_shock);
	
	// Hot zone around the core
	float hot_width = wave_thickness * 0.6;
	float hot = smoothstep(hot_width, core_width * 0.5, dist_from_shock);
	
	// Outer glow
	float glow_width = wave_thickness + glow_falloff;
	float glow = smoothstep(glow_width, wave_thickness * 0.3, dist_from_shock);
	
	// Only show below the shock line (the heated region)
	float below_shock = smoothstep(shock_line_y - wave_thickness, shock_line_y + glow_falloff, uv.y);
	
	// Flickering intensity
	float flicker = 0.85 + 0.15 * sin(time * 8.0 + uv.x * 10.0);
	flicker *= 0.9 + 0.1 * noise(vec2(uv.x * 5.0, time * 4.0));
	
	// Horizontal fade at edges
	float edge_fade = smoothstep(0.0, 0.15, uv.x) * smoothstep(1.0, 0.85, uv.x);
	
	// Combine layers
	vec4 final_color = vec4(0.0);
	
	// Glow layer
	float glow_alpha = glow * below_shock * edge_fade * flicker * intensity * 0.6;
	final_color = mix(final_color, color_glow, glow_alpha);
	
	// Hot layer  
	float hot_alpha = hot * below_shock * edge_fade * flicker * intensity * 0.8;
	final_color = mix(final_color, color_hot, hot_alpha);
	
	// Core layer (brightest)
	float core_alpha = core * below_shock * edge_fade * flicker * intensity;
	final_color = mix(final_color, color_core, core_alpha);
	
	// Add streaking heat lines below the shock
	float heat_below = uv.y - shock_line_y;
	if (heat_below > 0.0) {
		float streak_noise = noise(vec2(uv.x * 20.0, uv.y * 5.0 - time * 4.0));
		float streaks = smoothstep(0.4, 0.7, streak_noise) * (1.0 - heat_below / glow_falloff);
		streaks *= edge_fade * flicker * intensity * 0.4;
		final_color.rgb += color_glow.rgb * streaks;
		final_color.a = max(final_color.a, streaks * color_glow.a);
	}
	
	COLOR = final_color;
}
