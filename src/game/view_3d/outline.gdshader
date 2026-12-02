// 외곽선 (inverted hull): 모델을 법선 방향으로 살짝 부풀려 "뒷면만" 어둡게 그린다.
// 원래 모델 뒤로 테두리만 삐져나와 1픽셀 외곽선처럼 보인다. 모든 렌더러에서 동작.
shader_type spatial;
render_mode unshaded, cull_front;

uniform vec4 color : source_color = vec4(0.07, 0.05, 0.1, 1.0);
uniform float thickness = 0.03;

void vertex() {
	VERTEX += NORMAL * thickness;
}

void fragment() {
	ALBEDO = color.rgb;
}
