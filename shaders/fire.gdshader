shader_type canvas_item;

uniform float time_scale : hint_range(0.5, 3.0) = 2.0;
uniform vec4 color_core : source_color = vec4(1.0, 0.95, 0.5, 1.0);
uniform vec4 color_mid : source_color = vec4(1.0, 0.45, 0.1, 1.0);
uniform vec4 color_edge : source_color = vec4(0.7, 0.15, 0.0, 0.7);
uniform float intensity : hint_range(0.5, 2.0) = 1.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float hash2(vec2 p) {
	return fract(sin(dot(p, vec2(269.5, 183.3))) * 43758.5453);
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
	
	// Multiple flame tongues across the width
	float flame_value = 0.0;
	
	// Create several overlapping flame columns
	for (int i = 0; i < 5; i++) {
		float fi = float(i);
		// Offset each flame tongue horizontally
		float x_offset = (fi - 2.0) * 0.18;
		float local_x = uv.x - 0.5 - x_offset;
		
		// Each flame has slightly different timing
		float local_time = time + fi * 0.7;
		
		// Turbulent rising motion
		float turb_x = fbm(vec2(uv.x * 4.0 + fi, local_time * 0.8), 3) - 0.5;
		float turb_y = fbm(vec2(uv.x * 3.0 + fi * 2.0, local_time * 1.2), 4);
		
		// Flame height varies over time and position
		float flame_height = 0.4 + turb_y * 0.5;
		
		// Vertical gradient (flames rise from bottom, y=1)
		float rise = (1.0 - uv.y) / flame_height;
		rise = clamp(rise, 0.0, 1.0);
		
		// Horizontal width narrows toward top, with turbulence
		float width = mix(0.06, 0.18, rise) + turb_x * 0.08;
		float h_dist = abs(local_x + turb_x * 0.15 * (1.0 - rise));
		float h_mask = smoothstep(width, width * 0.3, h_dist);
		
		// Flickering intensity
		float flicker = 0.7 + 0.3 * sin(local_time * 8.0 + fi * 1.5);
		flicker *= 0.8 + 0.2 * noise(vec2(fi, time * 3.0));
		
		// Combine for this flame tongue
		float tongue = rise * h_mask * flicker;
		tongue = smoothstep(0.0, 0.4, tongue);
		
		flame_value = max(flame_value, tongue);
	}
	
	// Add chaotic small flames/embers at the base
	float base_chaos = fbm(vec2(uv.x * 12.0, time * 2.5), 3);
	float base_mask = smoothstep(0.6, 1.0, uv.y) * base_chaos;
	flame_value = max(flame_value, base_mask * 0.8);
	
	// Add flickering glow near the base
	float glow_noise = fbm(vec2(uv.x * 6.0, time * 1.5), 2);
	float base_glow = smoothstep(0.5, 1.0, uv.y) * glow_noise * 0.5;
	flame_value += base_glow;
	
	flame_value = clamp(flame_value, 0.0, 1.0);
	
	// Color based on intensity - hotter at base, cooler at tips
	float color_factor = flame_value * intensity;
	vec4 flame_color;
	
	if (color_factor > 0.65) {
		// Hot core: bright yellow-white
		float t = (color_factor - 0.65) / 0.35;
		flame_color = mix(color_mid, color_core, t);
	} else if (color_factor > 0.25) {
		// Mid: orange
		float t = (color_factor - 0.25) / 0.4;
		flame_color = mix(color_edge, color_mid, t);
	} else {
		// Edge: deep red, fading out
		flame_color = color_edge;
		flame_color.a *= color_factor / 0.25;
	}
	
	// Enhance brightness at base
	float base_boost = smoothstep(0.7, 1.0, uv.y) * 0.3;
	flame_color.rgb += vec3(base_boost);
	
	float alpha = flame_value * flame_color.a * intensity;
	
	COLOR = vec4(flame_color.rgb, clamp(alpha, 0.0, 1.0));
}
