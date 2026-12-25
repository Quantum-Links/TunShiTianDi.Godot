shader_type canvas_item;
render_mode unshaded;

#include "res://game/world/hd2d/canvas_color.gdshaderinc"
#include "res://game/battle/battle_light.gdshaderinc"
#include "res://game/world/hd2d/sunbeams.gdshaderinc"

uniform float snow = 0.0;

void fragment() {
	vec3 color, glow;
	battle_light(UV, TIME, color, glow);
	vec3 sun = terrain == 7 ? vec3(0.262, 0.422, 0.74) : vec3(1.08, 0.83, 0.58);
	float row = UV.y * span.y * 16.0 - horizon;
	// 光束主要落在远景，淡出后保留地面云影。
	glow += sunbeams(UV, span.x / span.y, TIME, terrain == 3) * (1.0 - 0.84 * smoothstep(0.0, 12.0, row));
	float face = mix(0.62, 0.777, smoothstep(-2.0, 5.0, row));
	float slope = smoothstep(0.0, 1.0, UV.y);
	float haze = (1.0 - smoothstep(-horizon, 1.0, row));
	vec3 air = terrain == 7 ? vec3(0.015, 0.027, 0.064) : vec3(0.115, 0.105, 0.085);
	glow += air * haze;
	// 雪天保留地形原色和城墙轮廓，地面转为冷色，避免白色数字融进雪光。
	if (snow > 0.0) {
		float luma = dot(color, vec3(0.2126, 0.7152, 0.0722));
		float ice = smoothstep(-2.0, 12.0, row);
		vec3 winter = vec3(luma) * vec3(0.71, 0.94, 1.24) + vec3(0.017, 0.024, 0.033) * ice;
		color = mix(color, winter, snow * (0.34 + 0.61 * ice));
		glow += snow * haze * vec3(0.04, 0.065, 0.105);
	}
	// 收窄远处环境光的明暗区，交战区仍用原来的阵位和命中坐标。
	float side = abs(UV.x - 0.5) * span.x / span.y;
	float margin = smoothstep(0.08, 0.38, side / (0.68 + slope * 0.72));
	color *= 1.0 - 0.18 * margin * smoothstep(0.0, 22.0, row);
	// 轻微收敛草地/林地/丘陵的荧光绿饱和度，令 CRT 与古战场质感更协调。
	if (terrain <= 2 && snow <= 0.01) {
		float luma = dot(color, vec3(0.2126, 0.7152, 0.0722));
		vec3 earthy = mix(color, vec3(luma) * vec3(1.04, 0.97, 0.88), 0.18);
		color = mix(color, earthy, smoothstep(-4.0, 10.0, row));
	}
	COLOR = vec4(film_color(color * (SKY_LIGHT + sun * face) + glow), 1.0);
}
