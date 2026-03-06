shader_type canvas_item;

// Heat envelope effect for atmospheric re-entry
// Creates a tight, bottom-heavy glow wrapping around the module

uniform float depth_ratio : hint_range(0.0, 1.0) = 0.5;
uniform float time_scale : hint_range(0.5, 3.0) = 1.0;
uniform float envelope_size : hint_range(0.05, 0.3) = 0.15;
uniform float bottom_intensity : hint_range(1.0, 4.0) = 2.5;

uniform vec4 color_core : source_color = vec4(1.0, 0.95, 0.8, 1.0);
uniform vec4 color_hot : source_color = vec4(1.0, 0.65, 0.2, 1.0);
uniform vec4 color_mid : source_color = vec4(1.0, 0.4, 0.1, 0.9);
uniform vec4 color_edge : source_color = vec4(0.85, 0.2, 0.05, 0.6);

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

float fbm(vec2 p) {
	float v = 0.0;
	v += 0.5 * noise(p); p *= 2.0;
	v += 0.25 * noise(p); p *= 2.0;
	v += 0.125 * noise(p);
	return v;
}

void fragment() {
	vec2 uv = UV;
	float time = TIME * time_scale;
	
	// Module occupies center of rect, envelope_size is the margin ratio
	vec2 module_min = vec2(envelope_size);
	vec2 module_max = vec2(1.0 - envelope_size);
	vec2 module_center = vec2(0.5);
	
	// Clamp point to module bounds to find nearest edge point
	vec2 nearest = clamp(uv, module_min, module_max);
	float dist = distance(uv, nearest);
	
	// Normalize distance (0 at edge, 1 at envelope boundary)
	float norm_dist = dist / envelope_size;
	
	// Inside module = transparent
	float outside = step(0.001, dist);
	
	// === TIGHT GLOW FALLOFF ===
	// Sharp exponential falloff - glow stays close to module
	float glow = exp(-norm_dist * 5.0);
	
	// === BOTTOM INTENSITY ===
	// Which edge are we near? Bottom edge gets boost
	float near_bottom = step(module_max.y - 0.01, nearest.y) * step(nearest.y, module_max.y + 0.01);
	float near_side = step(0.01, abs(nearest.x - module_min.x) * abs(nearest.x - module_max.x) < 0.001 ? 0.0 : 1.0);
	
	// Simpler: boost based on Y position
	float y_boost = smoothstep(0.4, 0.95, uv.y);
	float intensity_mult = 1.0 + y_boost * (bottom_intensity - 1.0);
	
	// Reduce glow at top
	float top_fade = smoothstep(0.0, 0.3, uv.y);
	
	// === SUBTLE FLICKER ===
	float flicker = 0.92 + 0.08 * fbm(vec2(uv.x * 6.0, uv.y * 4.0 - time * 1.5));
	
	// === SOFT WISPS ON SIDES ===
	// Only where we're near side edges
	float at_left = step(abs(nearest.x - module_min.x), 0.001);
	float at_right = step(abs(nearest.x - module_max.x), 0.001);
	float at_side = max(at_left, at_right);
	
	// Rising wisp noise
	float wisp_noise = fbm(vec2(uv.x * 10.0, uv.y * 5.0 - time * 2.5));
	float wisp_fade = smoothstep(0.2, 0.6, uv.y) * smoothstep(0.95, 0.7, uv.y);
	float wisps = at_side * wisp_noise * wisp_fade * glow * 0.3;
	
	// === COMBINE ===
	float total = glow * intensity_mult * top_fade * flicker + wisps;
	total *= 0.5 + depth_ratio * 0.5;
	total *= outside;
	total = clamp(total, 0.0, 1.0);
	
	// === COLOR ===
	float temp = uv.y * total;
	
	vec4 col;
	float t1 = smoothstep(0.55, 0.8, temp);
	float t2 = smoothstep(0.3, 0.55, temp) * (1.0 - t1);
	float t3 = smoothstep(0.1, 0.3, temp) * (1.0 - t1 - t2);
	float t4 = 1.0 - t1 - t2 - t3;
	col = color_core * t1 + color_hot * t2 + color_mid * t3 + color_edge * t4;
	
	// Brighten bottom edge
	float bottom_bright = y_boost * (1.0 - norm_dist) * 0.25;
	col.rgb += vec3(bottom_bright, bottom_bright * 0.7, bottom_bright * 0.3);
	
	float alpha = total * col.a;
	alpha *= 0.96 + 0.04 * sin(time * 3.0);
	
	COLOR = vec4(col.rgb, clamp(alpha, 0.0, 1.0));
}
