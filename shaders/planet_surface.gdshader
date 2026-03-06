shader_type canvas_item;

uniform float black_threshold : hint_range(0.0, 0.2) = 0.05;
uniform float fade_range : hint_range(0.0, 0.1) = 0.03;

void fragment() {
	vec4 tex_color = texture(TEXTURE, UV);
	
	// Calculate luminance to detect black/near-black pixels
	float luminance = dot(tex_color.rgb, vec3(0.299, 0.587, 0.114));
	
	// Make black areas transparent, with smooth transition
	float alpha = smoothstep(black_threshold, black_threshold + fade_range, luminance);
	
	COLOR = vec4(tex_color.rgb, tex_color.a * alpha);
}
