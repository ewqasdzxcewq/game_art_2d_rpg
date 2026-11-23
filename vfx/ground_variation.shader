shader_type canvas_item;
render_mode blend_mul;

uniform sampler2D noise : hint_white;
uniform float noise_scale = 0.001;
uniform float strength : hint_range(0.0, 0.5) = 0.12;

varying vec2 world_position;

void vertex() {
	world_position = (WORLD_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

void fragment() {
	COLOR = vec4(vec3(1.0 - strength * texture(noise, world_position * noise_scale).r), 1.0);
}
