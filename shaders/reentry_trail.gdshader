shader_type canvas_item;

// Plasma trail effect for atmospheric re-entry
// Creates stretched flames that stream upward/outward (trailing behind descent)

uniform float time_scale : hint_range(0.5, 3.0) = 1.5;
uniform float trail_length : hint_range(0.5, 3.0) = 1.0;
uniform float trail_angle : hint_range(-1.0, 1.0) = 0.0; // -1 = left, 0 = up, 1 = right
uniform float turbulence_strength : hint_range(0.0, 1.0) = 0.6;
uniform float intensity : hint_range(0.0, 2.0) = 1.0;

uniform vec4 color_core : source_color = vec4(1.0, 0.98, 0.9, 1.0);  // White-hot
uniform vec4 color_hot : source_color = vec4(1.0, 0.85, 0.3, 1.0);   // Bright yellow
uniform vec4 color_mid : source_color = vec4(1.0, 0.45, 0.1, 1.0);   // Orange
uniform vec4 color_edge : source_color = vec4(0.8, 0.2, 0.05, 0.6);  // Deep red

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

float fbm(vec2 p, int octaves) {
	float value = 0.0;
	float amplitude = 0.5;
	float frequency = 1.0;
	
	for (int i = 0; i < octaves; i++) {
		value += amplitude * noise(p * frequency);
		amplitude *= 0.5;
		frequency *= 2.0;
	}
	return value;
}

void fragment() {
	vec2 uv = UV;
	float time = TIME * time_scale;
	
	// Transform UV based on trail angle
	// Trail streams from bottom (y=1) toward top (y=0)
	// Angle shifts the trail horizontally as it rises
	vec2 trail_uv = uv;
	float rise_factor = 1.0 - uv.y; // 0 at bottom, 1 at top
	trail_uv.x -= trail_angle * rise_factor * 0.3;
	
	// Center horizontally
	float centered_x = trail_uv.x - 0.5;
	
	// Multiple plasma streams with varied timing
	float plasma_value = 0.0;
	
	for (int i = 0; i < 4; i++) {
		float fi = float(i);
		float stream_offset = (fi - 1.5) * 0.12;
		float local_x = centered_x - stream_offset;
		float local_time = time + fi * 0.5;
		
		// Turbulent motion - plasma wisps
		float turb_x = fbm(vec2(trail_uv.y * 3.0 + fi, local_time * 0.7), 3) - 0.5;
		float turb_y = fbm(vec2(trail_uv.x * 4.0 + fi * 2.0, local_time * 1.0), 4);
		
		turb_x *= turbulence_strength;
		
		// Plasma stretches along the trail (longer at higher trail_length)
		float stretch = trail_length * (0.6 + turb_y * 0.4);
		
		// Vertical gradient - plasma originates from bottom, fades toward top
		float trail_fade = pow(1.0 - trail_uv.y, 1.0 / stretch);
		trail_fade = clamp(trail_fade, 0.0, 1.0);
		
		// Width narrows toward the end of the trail
		float base_width = 0.15 + fi * 0.02;
		float width = mix(base_width * 0.2, base_width, trail_fade);
		width += turb_x * 0.1;
		
		// Horizontal falloff with turbulence
		float dist = abs(local_x + turb_x * 0.2 * (1.0 - trail_fade));
		float h_mask = smoothstep(width, width * 0.2, dist);
		
		// Flickering
		float flicker = 0.75 + 0.25 * sin(local_time * 6.0 + fi * 2.0);
		flicker *= 0.85 + 0.15 * noise(vec2(fi, time * 2.5));
		
		// Combine
		float stream = trail_fade * h_mask * flicker;
		stream = smoothstep(0.0, 0.35, stream);
		
		plasma_value = max(plasma_value, stream);
	}
	
	// Add wispy tendrils at the edges
	float wisp_noise = fbm(vec2(centered_x * 8.0 + time * 0.5, trail_uv.y * 4.0 - time * 2.0), 3);
	float wisp_mask = smoothstep(0.1, 0.0, abs(centered_x) - 0.2) * (1.0 - trail_uv.y);
	float wisps = wisp_noise * wisp_mask * 0.4;
	plasma_value = max(plasma_value, wisps);
	
	// Bright core at the base (origin point)
	float base_glow = smoothstep(0.3, 1.0, 1.0 - trail_uv.y);
	float base_width_mask = smoothstep(0.25, 0.0, abs(centered_x));
	float core_glow = base_glow * base_width_mask * 0.6;
	plasma_value = max(plasma_value, core_glow);
	
	plasma_value = clamp(plasma_value * intensity, 0.0, 1.0);
	
	// Color gradient based on intensity and position
	// Hotter (whiter) at the base, cooler (redder) at the trail end
	float temp_factor = plasma_value * (0.5 + 0.5 * (1.0 - trail_uv.y));
	
	vec4 plasma_color;
	if (temp_factor > 0.75) {
		// White-hot core
		float t = (temp_factor - 0.75) / 0.25;
		plasma_color = mix(color_hot, color_core, t);
	} else if (temp_factor > 0.5) {
		// Bright yellow
		float t = (temp_factor - 0.5) / 0.25;
		plasma_color = mix(color_mid, color_hot, t);
	} else if (temp_factor > 0.2) {
		// Orange
		float t = (temp_factor - 0.2) / 0.3;
		plasma_color = mix(color_edge, color_mid, t);
	} else {
		// Deep red, fading
		plasma_color = color_edge;
		plasma_color.a *= temp_factor / 0.2;
	}
	
	// Add extra brightness at the very base
	float base_boost = smoothstep(0.7, 1.0, 1.0 - trail_uv.y) * base_width_mask * 0.4;
	plasma_color.rgb += vec3(base_boost);
	
	float alpha = plasma_value * plasma_color.a;
	
	COLOR = vec4(plasma_color.rgb, clamp(alpha, 0.0, 1.0));
}
