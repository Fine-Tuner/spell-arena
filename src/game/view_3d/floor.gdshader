// 아레나 바닥: 돌 타일 무늬 + 툰 셰이딩. 가장자리(용암과 맞닿은 곳)는 달아올라 주황색으로 빛난다.
// 무늬는 월드 좌표로 계산하므로 아레나가 줄어들어도 타일 크기는 그대로다.
shader_type spatial;

uniform vec4 stone_a : source_color = vec4(0.40, 0.38, 0.48, 1.0);
uniform vec4 stone_b : source_color = vec4(0.34, 0.32, 0.42, 1.0);
uniform vec4 grout : source_color = vec4(0.22, 0.20, 0.28, 1.0);
uniform vec4 cliff : source_color = vec4(0.20, 0.16, 0.20, 1.0);
uniform vec4 hot : source_color = vec4(1.0, 0.45, 0.12, 1.0);
uniform float tile = 0.9;
uniform float bands = 3.0;
uniform float radius = 7.5;     // 현재 아레나 반지름 (m)
uniform vec2 center = vec2(0.0); // 발판 중심 (결투장의 작은 경기장은 제각각)
uniform float warning = 0.0;    // 축소 경고 깜빡임 (0~1)

void fragment() {
	vec3 w = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 n = (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
	vec3 col;
	float glow = 0.0;
	if (n.y > 0.5) {
		// 윗면: 엇갈린 돌 타일
		vec2 uv = w.xz / tile;
		if (mod(floor(uv.y), 2.0) > 0.5) uv.x += 0.5;
		vec2 cell = floor(uv);
		vec2 f = fract(uv);
		float h = fract(sin(dot(cell, vec2(12.9898, 78.233))) * 43758.5453);
		col = h > 0.5 ? stone_a.rgb : stone_b.rgb;
		if (f.x < 0.06 || f.y < 0.08) col = grout.rgb;
		float d = length(w.xz - center);
		if (d > radius - 0.35) {   // 가장자리 띠
			col = mix(col, hot.rgb, 0.75);
			glow = 0.7 + warning * 1.5;
		}
	} else {
		// 옆면(절벽): 아래로 갈수록 용암 빛
		col = cliff.rgb;
		if (w.y < -0.35) { col = mix(col, hot.rgb, 0.6); glow = 0.6; }
	}
	ALBEDO = col;
	EMISSION = hot.rgb * glow * 0.6;
}

void light() {
	float ndl = clamp(dot(NORMAL, LIGHT), 0.0, 1.0) * ATTENUATION;
	float stepped = floor(ndl * bands + 0.4) / bands;
	DIFFUSE_LIGHT += stepped * LIGHT_COLOR / PI;
}
