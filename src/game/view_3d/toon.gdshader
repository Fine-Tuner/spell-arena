// 툰 셰이딩: 명암을 부드럽게 번지게 하지 않고 몇 단계로 "계단처럼" 끊는다.
// 레퍼런스 영상의 핵심 기법. 그림자(ATTENUATION)도 같은 계단에 맞춰져서 경계가 또렷해진다.
shader_type spatial;

uniform vec4 albedo : source_color = vec4(1.0);
uniform float bands : hint_range(1.0, 6.0) = 3.0;          // 명암 단계 수
uniform float flash : hint_range(0.0, 1.0) = 0.0;          // 피격 번쩍임 (흰색)
uniform vec4 tint : source_color = vec4(1.0, 0.3, 0.2, 0.0); // 색 덮어쓰기 (a = 세기)
uniform float emission_strength = 0.0;                      // 스스로 빛나는 정도

void fragment() {
	vec3 base = mix(albedo.rgb, tint.rgb, tint.a);
	ALBEDO = mix(base, vec3(1.0), flash);
	EMISSION = base * emission_strength + vec3(flash) * 0.5;
}

void light() {
	float ndl = clamp(dot(NORMAL, LIGHT), 0.0, 1.0) * ATTENUATION;
	float stepped = floor(ndl * bands + 0.4) / bands;
	DIFFUSE_LIGHT += stepped * LIGHT_COLOR / PI;
}
