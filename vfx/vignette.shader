shader_type canvas_item;

uniform vec4 tint : hint_color = vec4(0.06, 0.03, 0.02, 1.0);
uniform vec4 danger_tint : hint_color = vec4(0.5, 0.04, 0.06, 1.0);
uniform float strength : hint_range(0.0, 1.0) = 0.6;
uniform float danger : hint_range(0.0, 1.0) = 0.0;
uniform float inner : hint_range(0.0, 1.5) = 0.55;
uniform float outer : hint_range(0.0, 1.5) = 1.3;

void fragment() {
	float d = length((UV - 0.5) * vec2(1.0, 0.75)) * 2.0;
	float edge = smoothstep(inner - danger * 0.25, outer, d);
	COLOR = vec4(mix(tint.rgb, danger_tint.rgb, danger), edge * min(strength + danger * 0.3, 1.0));
}
