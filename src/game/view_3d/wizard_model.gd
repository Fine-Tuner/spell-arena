class_name WizardModel
extends Node3D
## 마법사 한 명의 3D 모델. 기본 도형(원뿔·구·원기둥·상자)을 조합해서 만든다.
## 나중에 진짜 3D 모델로 바꿔도 update_state()/hit()/cast_pop()/die()/orb_position() 함수만 유지하면 된다.
##
## 모델의 "앞"은 +Z (눈이 붙은 쪽). 바라보는 방향으로 Y축 회전시킨다. 지팡이는 +X 쪽 손에 든다.
## 뼈대(노드 계층):
##   self (위치·바라보는 방향)
##    └ _body (발 기준: 출렁임·기울기·찌그러짐·점멸 늘어남)
##       ├ _hips (골반 비틀기) ─ 다리 둘(_legs[0]=+X, [1]=-X, 부츠) · _skirt (로브 아랫자락)
##       └ _torso (허리: 상체 비틀기·시전 동작) ─ 윗옷·허리띠 · 팔 둘(_arms, 소매+손, +X 손에 _staff) · _head (얼굴·수염·모자, 모자 끝 _hat_tip)
##
## 움직임은 전부 코드로 만든 절차적 애니메이션 (원칙: 예비동작 → 동작 → 뒤따름, 스프링으로 부드럽게):
##   걷기   화면 위치 변화로 "실제 속도"를 구해 걸음 위상을 이동 거리에 맞춰 진행 (보폭 = 디딘 발이 미끄러지지 않는 길이)
##          다리 교차 + 옮기는 발 들기, 팔은 반대로 + 앞으로 갈 때 옆으로 벌어짐(위에서 보여야 하니까), 골반/상체 비틀기,
##          디딘 발 쪽으로 골반 기울기(로브 자락이 좌우로), 한 걸음에 두 번 살짝 오르내림(디딜 때 가장 낮게), 디딘 자세에 조금 더 머묾
##          30px 크기에서도 읽히게: 로브를 걷어 올려 다리가 보이고, 부츠는 크고 밝은 색. 눈은 옆쪽으로 넓게, 머리는 카메라 쪽을 살짝 돌아봄
##          멈추면 걷기 비중(스프링)이 0으로 → 두 발을 모으고 선다. 발이 땅에 닿는 순간 그 발에서 먼지
##   돌기   각도 스프링 + 최대 회전 속도. 뒤로 돌 때는 얼굴이 카메라 쪽을 지나가게
##   시전   걷기 자세 위에 더하는 키프레임: 지팡이 든 팔을 뒤로 젖혔다(예비) → 앞으로 내지르고(타격, 지팡이 번짐) → 천천히 제자리(뒤따름)
##   점멸   시뮬에서는 순간이동. 화면에서는 2프레임 웅크렸다가 0.12초 동안 날아가며(진행 방향으로 늘어남) 잔상을 남긴다
##   피격   하얗게 번쩍 + 히트스톱(0.07초) 뒤 반동 스프링이 1~2번 출렁이며 돌아옴. 밀려나는 동안 버티는 자세 (느려지면 풀림)
## 자세 비중(걷기·밀려남·점멸·시전)은 모두 임계 감쇠 스프링으로 쫓아가서 상태가 바뀌어도 자세가 툭 바뀌지 않는다.
##
## 생김새는 style 사전으로 바꿀 수 있다 (나중에 캐릭터 고르기용): WizardModel.new(색, {"beard": false, "hat_height": 1.3})

const SKIN := Color("#f2c9a0")
const WOOD := Color("#6b4a2f")
const EYE := Color("#1a1420")
const BELT := Color("#3a2a1e")

## 생김새 기본값. null이면 로브 색에서 만든다
const DEFAULT_STYLE := {
	"skin": SKIN,
	"hat_color": null,          ## 기본: 로브 색을 어둡게
	"hat_height": 1.0,          ## 모자 높이 배율
	"hat_bend": 0.5,            ## 모자 끝이 뒤로 꺾인 정도 (라디안)
	"band_color": Color("#ffd84d"),   ## 모자 띠·허리띠 버클
	"trim_color": null,         ## 로브 밑단·옷깃·소맷부리. 기본: 로브 색을 어둡게
	"beard": true,
	"beard_color": Color("#ece6f4"),
	"beard_length": 1.0,
	"boots": Color("#c9813f"),   ## 밝은 가죽색: 로브(플레이어 색)·바닥(보라)과 대비 → 걸음이 읽힌다
	"legs": Color("#241c2e"),
	"staff_wood": WOOD,
	"orb_color": null,          ## 기본: 로브 색을 밝게
}

# ── 걷기 ──
const WALK_SPEED := Tuning.PLAYER_SPEED * 0.05   ## 걷는 속도 (m/s, 시뮬 1단위 = 5cm)
const LEG_LEN := 0.31           ## 골반 → 발바닥 (모델 단위)
const LEG_SWING := 0.8          ## 다리 앞뒤 각도 (라디안)
## 한 주기(두 걸음) 동안 나아가는 거리 (모델 단위). 디딘 발이 몸과 같은 속도로 뒤로 가게 → 발이 미끄러지지 않는다
## (다리 각속도 × 다리 길이 = 이동 속도). 월드 m로는 × 모델 배율(1.3) ≈ 2m → 약 초당 4.4걸음
const STRIDE := LEG_SWING * LEG_LEN * TAU
const FOOT_LIFT := 0.1          ## 발을 앞으로 옮길 때 드는 높이 (발이 "들려서" 옮겨지는 게 보이게)
const ARM_SWING := 0.8          ## 빈손 팔 앞뒤 흔들기 (지팡이 팔은 40%)
const ARM_FLARE := 0.3          ## 팔이 앞으로 갈 때 옆으로도 벌어짐 (42° 위에서 보면 앞뒤 흔들기는 몸에 가려서)
const BOB := 0.026              ## 걸음마다 오르내림 (두 번/주기, 디딜 때 가장 낮게). 화면 약 1.2픽셀
const HIP_ROLL := 0.07          ## 걸음마다 골반이 디딘 발 쪽으로 기울기 → 로브 자락이 좌우로 흔들려 걸음이 읽힌다
const LEAN := 0.1               ## 걸을 때 앞으로 기울기 (약 6°)
# ── 돌기 ──
const TURN_SPRING := 30.0
const TURN_MAX := 17.0          ## 최대 회전 속도 (라디안/초). 180°에 약 0.2초
const TURN_MAX_FAST := 20.0     ## 시전·점멸 중 (180°에 약 0.16초 → 타격 순간엔 조준 방향을 본다)
# ── 점멸 ──
const DASH_WINDUP := 0.035      ## 점멸 예비동작 (2프레임 웅크림. 길면 굼떠 보인다)
const DASH_TIME := 0.12         ## 예비동작 뒤 날아가는 시간
const GHOST_LIFE := 0.2
const HIT_FREEZE := 0.07        ## 히트스톱
# ── 시전 (키프레임: 시간, 지팡이 팔, 지팡이 각도, 빈손 팔, 상체 비틀기, 상체 숙이기, 찌그러짐) ──
# 걷기 자세 위에 "더하는" 값이다 (처음·끝이 0이라 시작·끝에서 자세가 튀지 않는다). 다리·출렁임은 계속 걷는다
const CAST_KEYS := [
	[0.00, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
	[0.07, 0.75, -0.85, -0.3, 0.36, -0.09, 0.06],   # 예비: 팔을 뒤로 젖히고 몸을 웅크림
	[0.15, -1.4, 1.3, 0.6, -0.3, 0.18, -0.06],      # 타격: 앞으로 내지르며 몸을 편다
	[0.27, -1.25, 1.1, 0.45, -0.2, 0.12, 0.0],      # 잠깐 유지
	[0.5, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],            # 뒤따름: 천천히 제자리
]
const CAST_TIME := 0.5

## 걸을 때 몸·팔·골반·머리 흔들림 배율 (1 = 원래). 모바일은 1.6배 확대되고 카메라가 캐릭터에 고정이라
## 원래 크기(30px)에서 읽히라고 키워 둔 흔들림이 "꿈틀거림"으로 보여서 WorldView3D가 줄여서 넣는다
var motion := 1.0
var color := Color.WHITE
var style: Dictionary

## 걸을 때 발이 땅에 닿은 프레임이면 true (View가 확인해서 step_dust_position에 먼지를 뿌린다)
var wants_step_dust := false
var step_dust_position := Vector3.ZERO
## 사망 연출 남은 시간 (0보다 크면 죽었어도 잠깐 보인다)
var dying := 0.0
## View가 매 프레임 알려준다: 내 캐릭터인가(예측 위치라 스냅샷보다 먼저 순간이동한다) / 지금 점멸 연출을 해도 되는 단계인가
var is_local := false
var allow_dash := true

const DEATH_TIME := 0.6
var _dying_in_lava := true
var _dying_fall := false        ## 낭떠러지에서 떨어짐: 아래로 쭉 빠지며 빙글

var _body: Node3D
var _hips: Node3D
var _skirt: Node3D
var _legs: Array[Node3D] = []
var _feet: Array[Node3D] = []
var _torso: Node3D
var _head: Node3D
var _eyes: Array[Node3D] = []
var _arms: Array[Node3D] = []
var _staff: Node3D
var _orb: MeshInstance3D
var _hat_tip: Node3D
var _hat: Node3D
var _hands: Array[Node3D] = []
var _shield: MeshInstance3D
var _materials: Array[ShaderMaterial] = []

# 상태
var _was_alive := false
var _last_raw := Vector3.ZERO     ## 지난 프레임 위치 (View가 준 그대로)
var _last_warp := 0
var _vel := Vector3.ZERO          ## 화면 위치로 구한 속도 (부드럽게)
var _accel := Vector3.ZERO
var _yaw := 0.0
var _yaw_vel := 0.0
var _gait := 0.0                  ## 걸음 위상 (라디안). 이동 거리에 비례
var _last_step := 0
var _walk_w := 0.0                ## 걷기 자세 비중 0~1
var _walk_s := Vector2.ZERO       ## 걷기 비중 스프링
var _knock_w := Vector2.ZERO      ## 밀려나는 자세 비중 (스프링)
var _dash_w := Vector2.ZERO       ## 점멸 자세 비중 (스프링)
var _cast_w := Vector2.ZERO       ## 시전 중 팔 흔들기를 줄이는 비중 (스프링)
var _hit_pitch := Vector2.ZERO    ## 피격 반동 (걷기 기울기 위에 더한다. 1~2번 출렁이다 멈춤)
var _hit_roll := Vector2.ZERO
var _staff_prev := 0.0            ## 지팡이 각도 (번짐 계산용)
var _orb_flare := 0.0
var _pitch := Vector2.ZERO        ## 스프링 (x = 값, y = 속도)
var _roll := Vector2.ZERO
var _squash := Vector2.ZERO
var _hat_x := Vector2.ZERO
var _hat_z := Vector2.ZERO
var _skirt_x := Vector2.ZERO
var _cast_t := -1.0
var _was_casting := false
var _dash_t := -1.0
var _dash_from := Vector3.ZERO    ## 점멸 시작 위치 - 도착 위치 (월드)
var _dash_visual := Vector3.ZERO  ## 지금 그리는 위치 - 실제 위치
var _last_ghost := Vector3.ZERO
var _freeze := 0.0                ## 히트스톱: 맞은 순간 잠깐 멈칫하며 떨린다
var _freeze_flip := 1.0
var _flash := 0.0
var _lava_tint := 0.0
var _idle_t := 0.0
var _blink_timer := 2.5           ## 눈 깜빡임


func _init(p_color: Color, p_style: Dictionary = {}) -> void:
	color = p_color
	style = DEFAULT_STYLE.merged(p_style, true)


func _ready() -> void:
	var robe := color
	var trim: Color = style["trim_color"] if style["trim_color"] != null else color.darkened(0.35)
	var hat_color: Color = style["hat_color"] if style["hat_color"] != null else color.darkened(0.35)
	var skin: Color = style["skin"]

	_body = Node3D.new()
	add_child(_body)

	# ── 하체: 다리(부츠) + 로브 아랫자락. 자락이 짧아서 걸을 때 부츠가 앞뒤로 나온다
	_hips = _node(_body, Vector3(0, LEG_LEN, 0))
	for side in [1.0, -1.0]:
		var leg := _node(_hips, Vector3(0.09 * side, 0, 0))
		_part(leg, MeshKit.cylinder(0.046, 0.046, 0.24, 6), Vector3(0, -0.12, 0), style["legs"])
		_part(leg, MeshKit.box(Vector3(0.12, 0.1, 0.2)), Vector3(0, -0.26, 0.04), style["boots"])   # 큰 부츠 (약 1.3배)
		_legs.append(leg)
		_feet.append(_node(leg, Vector3(0, -LEG_LEN, 0.05)))
	# 로브 아랫자락: 짧게 걷어 올려서(밑단 ≈ 0.24) 다리가 보인다
	_skirt = _node(_hips, Vector3(0, 0.13, 0))
	_part(_skirt, MeshKit.cylinder(0.15, 0.205, 0.2), Vector3(0, -0.1, 0), robe)
	_part(_skirt, MeshKit.cylinder(0.208, 0.215, 0.035), Vector3(0, -0.195, 0), trim)

	# ── 상체
	_torso = _node(_body, Vector3(0, 0.44, 0))
	_part(_torso, MeshKit.cylinder(0.12, 0.16, 0.22), Vector3(0, 0.11, 0), robe)
	_part(_torso, MeshKit.cylinder(0.168, 0.168, 0.045), Vector3(0, 0.0, 0), BELT)
	_part(_torso, MeshKit.box(Vector3(0.06, 0.045, 0.03)), Vector3(0, 0.0, 0.165), style["band_color"], false)
	_part(_torso, MeshKit.cylinder(0.12, 0.145, 0.04), Vector3(0, 0.21, 0), trim)

	# 팔: 어깨에서 내려오는 소매 + 손. +X 손에 지팡이
	for side in [1.0, -1.0]:
		var arm := _node(_torso, Vector3(0.15 * side, 0.18, 0))
		_part(arm, MeshKit.cylinder(0.045, 0.072, 0.2, 8), Vector3(0, -0.1, 0), robe)
		_part(arm, MeshKit.cylinder(0.074, 0.074, 0.03, 8), Vector3(0, -0.2, 0), trim)
		var hand := _node(arm, Vector3(0, -0.24, 0))
		_part(hand, MeshKit.sphere(0.058, 8), Vector3.ZERO, skin)
		_hands.append(hand)
		_arms.append(arm)
	_staff = _node(_arms[0], Vector3(0, -0.24, 0))
	_part(_staff, MeshKit.cylinder(0.022, 0.022, 0.95, 6), Vector3(0, 0.15, 0), style["staff_wood"])
	_part(_staff, MeshKit.cylinder(0.045, 0.02, 0.07, 6), Vector3(0, 0.6, 0), style["staff_wood"])
	var orb_color: Color = style["orb_color"] if style["orb_color"] != null else color.lightened(0.55)
	_orb = MeshKit.add(_staff, MeshKit.sphere(0.07, 8), Vector3(0, 0.68, 0), MeshKit.glow_material(orb_color))

	# ── 머리: 얼굴 + 수염 + 꺾인 모자
	_head = _node(_torso, Vector3(0, 0.21, 0))
	_part(_head, MeshKit.sphere(0.22), Vector3(0, 0.18, 0), skin)
	_part(_head, MeshKit.sphere(0.045, 6), Vector3(0, 0.15, 0.215), skin.darkened(0.12), false)   # 코
	for side in [1.0, -1.0]:
		# 눈을 얼굴 옆쪽으로 넓게 붙인다 (옆모습·위에서도 가까운 눈이 보이게. 작은 캐릭터 표현 요령)
		var eye := _node(_head, Vector3(0.115 * side, 0.17, 0.183))
		eye.rotation.y = 0.56 * side
		_part(eye, MeshKit.box(Vector3(0.066, 0.1, 0.045)), Vector3.ZERO, EYE, false)
		_eyes.append(eye)
	if style["beard"]:
		# 수염은 머리·모자 그늘에 가려도 읽히게 살짝 스스로 빛나게
		var beard_len := 0.3 * float(style["beard_length"])
		var beard_mat := MeshKit.toon_material(style["beard_color"], true, 0.7)
		_materials.append(beard_mat)
		var beard := MeshKit.add(_head, MeshKit.cylinder(0.15, 0.0, beard_len, 8), Vector3(0, 0.12 - beard_len * 0.5, 0.165), beard_mat)
		beard.rotation.x = -0.35
	var hat := _node(_head, Vector3(0, 0.37, -0.07))
	hat.rotation.x = -0.34   # 뒤로 젖혀 써서 위(카메라)에서도 눈이 보이게
	_hat = hat
	_hat_tip = _build_hat(hat, hat_color, style["band_color"], float(style["hat_height"]), _materials)

	# 반사막 (평소엔 숨김)
	_shield = MeshKit.add(self, MeshKit.sphere(0.62, 16), Vector3(0, 0.55, 0), MeshKit.glow_material(Look.SPELL_COLORS[Tuning.Spell.REFLECT], 0.35))
	_shield.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_shield.visible = false


## 모자 (챙 + 띠 + 아래 원뿔 + 뒤로 꺾인 끝). 끝 부분 노드를 돌려준다 (흔들림용)
static func _build_hat(parent: Node3D, hat_color: Color, band: Color, height: float, mats: Array) -> Node3D:
	var add := func(node: Node3D, mesh: Mesh, pos: Vector3, c: Color) -> void:
		var m := MeshKit.toon_material(c)
		mats.append(m)
		MeshKit.add(node, mesh, pos, m)
	add.call(parent, MeshKit.cylinder(0.235, 0.235, 0.035, 14), Vector3.ZERO, hat_color)
	add.call(parent, MeshKit.cylinder(0.185, 0.19, 0.045, 12), Vector3(0, 0.035, 0), band)
	var lower_h := 0.24 * height
	add.call(parent, MeshKit.cylinder(0.1, 0.19, lower_h, 12), Vector3(0, 0.02 + lower_h * 0.5, 0), hat_color)
	var tip := Node3D.new()
	tip.position = Vector3(0, 0.02 + lower_h, 0)
	parent.add_child(tip)
	add.call(tip, MeshKit.cylinder(0.0, 0.1, 0.26 * height, 10), Vector3(0, 0.13 * height, 0), hat_color)
	return tip


## 모자만 따로 (용암 사망 때 떠다니는 모자). 원점 = 챙
static func make_hat(robe_color: Color, p_style: Dictionary = {}) -> Node3D:
	var s := DEFAULT_STYLE.merged(p_style, true)
	var hat_color: Color = s["hat_color"] if s["hat_color"] != null else robe_color.darkened(0.35)
	var root := Node3D.new()
	var tip := _build_hat(root, hat_color, s["band_color"], float(s["hat_height"]), [])
	tip.rotation.x = -float(s["hat_bend"])
	return root


## 매 프레임: 스냅샷 항목으로 자세를 정한다. 위치(position)는 View가 이미 넣어 두었다
func update_state(entry: Dictionary, delta: float) -> void:
	var dt := clampf(delta, 0.0001, 0.1)
	wants_step_dust = false
	var flags: int = entry.get("fl", 0)
	var alive := (flags & PlayerState.FLAG_ALIVE) != 0
	var raw := position

	# 히트스톱: 자세를 멈춘 채 좌우로 떨기만 한다 (짧아서 조작감은 해치지 않고 타격감만 준다)
	if _freeze > 0.0:
		_freeze -= delta
		_freeze_flip = -_freeze_flip
		_body.position.x = 0.02 * _freeze_flip
		position = raw + _dash_visual
		_last_raw = raw
		_set_flash()
		return
	_body.position.x = 0.0

	# 사망 연출: 용암이면 가라앉고, 아니면 빙글 돌며 작아진다
	if dying > 0.0:
		dying = maxf(0.0, dying - delta)
		var k := 1.0 - dying / DEATH_TIME
		if _dying_fall:
			_body.position.y = -k * k * 7.0
			_body.rotation.z = k * 2.2
			_body.rotation.x = k * 0.8
			_arms[0].rotation.x = lerpf(_arms[0].rotation.x, -2.9, 1.0 - exp(-dt * 12.0))
			_arms[1].rotation.x = lerpf(_arms[1].rotation.x, -2.9, 1.0 - exp(-dt * 12.0))
		elif _dying_in_lava:
			_body.position.y = -k * 1.3
			_body.rotation.z = k * 0.5
			_arms[0].rotation.x = lerpf(_arms[0].rotation.x, -2.6, 1.0 - exp(-dt * 10.0))  # 팔을 허우적
			_arms[1].rotation.x = lerpf(_arms[1].rotation.x, -2.4, 1.0 - exp(-dt * 10.0))
			_lava_tint = 0.7
		else:
			_body.scale = Vector3.ONE * maxf(1.0 - k, 0.01)
			_body.rotation.y += delta * 25.0
		_was_alive = false
		_set_flash()
		return
	if not alive:
		_was_alive = false
		return

	var knocked := (flags & PlayerState.FLAG_KNOCKED) != 0
	var in_lava := (flags & PlayerState.FLAG_LAVA) != 0
	var casting := float(entry.get("ct", 0.0)) > 0.0
	var warp: int = entry.get("w", 0)
	var dir2 := Vector2.from_angle(entry.get("f", 0.0))
	var target_yaw := atan2(dir2.x, dir2.y)   # 시뮬 각도 → 3D (x는 x, 시뮬 y는 z)

	# ── 1) 실제 이동 속도 + 점멸(순간이동) 감지
	if not _was_alive:
		_reset_motion(raw, warp, target_yaw)
	var jump := raw - _last_raw
	if warp != _last_warp or jump.length() > maxf(1.0, 45.0 * dt):
		var d := jump.length()
		# 내 캐릭터는 예측 위치라 시전 정보(ct)보다 먼저 옮겨진다 → is_local이면 시전 확인 생략
		if allow_dash and d > 0.3 and d < 9.0 and (casting or is_local):
			_start_dash(_last_raw + _dash_visual, raw)
		else:
			_dash_t = -1.0
			_dash_visual = Vector3.ZERO
		_vel = Vector3.ZERO
		_accel = Vector3.ZERO
	else:
		var new_vel := _vel.lerp(jump / dt, 1.0 - exp(-dt * 18.0))
		_accel = _accel.lerp((new_vel - _vel) / dt, 1.0 - exp(-dt * 12.0))
		_vel = new_vel
	_last_raw = raw
	_last_warp = warp
	_was_alive = true

	# 점멸: 2프레임 웅크렸다(예비) → 이전 위치에서 도착 위치까지 빠르게 날아감(처음 빠르고 끝에 감속), 지나간 자리에 잔상
	var dashing := _dash_t >= 0.0
	var dash_windup := false
	if dashing:
		_dash_t += dt
		if _dash_t < DASH_WINDUP:
			dash_windup = true
			_dash_visual = _dash_from
		else:
			var k := clampf((_dash_t - DASH_WINDUP) / DASH_TIME, 0.0, 1.0)
			_dash_visual = _dash_from * pow(1.0 - k, 3.0)
			if (raw + _dash_visual).distance_to(_last_ghost) > 0.7:
				_spawn_ghost(raw + _dash_visual)
			if k >= 1.0:
				_dash_t = -1.0
				_dash_visual = Vector3.ZERO
				_squash.x = 0.06   # 착지: 살짝 찌그러짐
				dashing = false
	position = raw + _dash_visual
	# 자세 비중은 전부 임계 감쇠 스프링으로 쫓아간다 (상태가 바뀌어도 자세가 툭 바뀌지 않는다)
	_dash_w = _spring(_dash_w, 1.0 if (dashing and not dash_windup) else 0.0, 40.0 if dashing else 20.0, 1.0, dt)
	var dw := clampf(_dash_w.x, 0.0, 1.0)

	# ── 2) 시전 시작 감지 (스냅샷의 ct가 처음 켜질 때. 이벤트로 cast_pop()이 먼저 불렸으면 무시)
	if casting and not _was_casting:
		cast_pop()
	_was_casting = casting
	var key: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	if _cast_t >= 0.0:
		_cast_t += dt
		if _cast_t > CAST_TIME:
			_cast_t = -1.0
		else:
			key = _sample_cast(_cast_t)
	_cast_w = _spring(_cast_w, 1.0 if (_cast_t >= 0.0 and _cast_t < CAST_TIME - 0.12) else 0.0, 30.0, 1.0, dt)
	var cw := clampf(_cast_w.x, 0.0, 1.0)

	# ── 3) 돌기: 각도 스프링 + 최대 속도
	var err := angle_difference(_yaw, target_yaw)
	if absf(err) > 2.8:
		# 거의 뒤로 돌기: 이미 돌고 있으면 그 방향, 아니면 얼굴(+Z)이 카메라 쪽을 지나가는 방향으로
		var through_front := angle_difference(_yaw, 0.0)
		var prefer := signf(_yaw_vel) if absf(_yaw_vel) > 2.0 else signf(through_front if absf(through_front) > 0.05 else err)
		if signf(err) != prefer:
			err -= signf(err) * TAU
	var max_turn := TURN_MAX_FAST if (_cast_t >= 0.0 or dashing) else TURN_MAX
	_yaw_vel += (TURN_SPRING * TURN_SPRING * err - 2.0 * 0.9 * TURN_SPRING * _yaw_vel) * dt
	_yaw_vel = clampf(_yaw_vel, -max_turn, max_turn)
	_yaw = wrapf(_yaw + _yaw_vel * dt, -PI, PI)
	rotation.y = _yaw
	var forward := Vector3(sin(_yaw), 0, cos(_yaw))
	var to_local := Basis(Vector3.UP, _yaw).inverse()

	# ── 4) 걷기 위상: 이동 거리에 맞춰 진행 → 빨리 걸으면 빨리, 천천히면 천천히, 디딘 발이 미끄러지지 않게
	var speed := Vector2(_vel.x, _vel.z).length()
	var fwd_speed := _vel.dot(forward)
	var walk_target := 0.0 if (knocked or dashing) else clampf(speed / (WALK_SPEED * 0.45), 0.0, 1.0)
	_walk_s = _spring(_walk_s, walk_target, 24.0, 1.0, dt)
	_walk_w = clampf(_walk_s.x, 0.0, 1.0)
	# 밀려나는 자세: 빠를수록 크게, 느려지면 풀린다 (약간 덜 감쇠 → 풀릴 때 살짝 출렁)
	_knock_w = _spring(_knock_w, clampf((speed - 1.0) / 5.0, 0.15, 1.0) if knocked else 0.0, 20.0, 0.5, dt)
	var kw := clampf(_knock_w.x, 0.0, 1.1)
	var backwards := fwd_speed < -0.5 * speed   # 시전 중 뒷걸음질이면 다리도 거꾸로
	if not knocked and not dashing:
		_gait += TAU * speed * dt / (STRIDE * maxf(scale.x, 0.01)) * (-1.0 if backwards else 1.0)
	# 발이 땅에 닿는 순간(다리가 가장 벌어질 때) = 먼지
	var step_index := floori((_gait - PI * 0.5) / PI)
	if step_index != _last_step:
		_last_step = step_index
		if _walk_w > 0.5:
			wants_step_dust = true
			var front := 1 if sin(_gait) > 0.0 else 0   # 앞에 나간 발
			step_dust_position = _feet[front].global_position
	var w := _walk_w
	var s := sin(_gait)
	var c := cos(_gait)
	var s_hold := signf(s) * pow(absf(s), 0.7)   # 발을 디딘 자세(다리 가장 벌어짐)에 조금 더 머문다 → 작은 화면에서 걸음이 읽힌다

	# ── 5) 자세: 걷기를 기본으로, 밀려남·점멸은 섞고, 시전은 위에 더한다
	var leg_a := LEG_SWING * s_hold * w                   # +X 다리 (음수 = 앞)
	var leg_b := -leg_a
	var lift_a := maxf(0.0, -c) * FOOT_LIFT * w           # 앞으로 옮기는 발만 든다
	var lift_b := maxf(0.0, c) * FOOT_LIFT * w
	if backwards:
		var tmp := lift_a
		lift_a = lift_b
		lift_b = tmp
	var arm_keep := 1.0 - 0.8 * cw                        # 시전 중엔 팔 흔들기를 줄인다
	var arm_staff := -leg_a * ARM_SWING * 0.4 * arm_keep  # 팔은 같은 쪽 다리와 반대로
	var arm_free := -leg_b * ARM_SWING * arm_keep
	var flare_staff := ARM_FLARE * 0.5 * maxf(0.0, s) * w * arm_keep   # 앞으로 갈 때 옆으로 벌어짐
	var flare_free := ARM_FLARE * maxf(0.0, -s) * w * arm_keep
	var arm_spread := 0.13
	var staff_angle := 0.0                                # 지팡이 각도 (몸 기준. 0 = 똑바로 세움)
	var hip_yaw := leg_a * 0.3
	var hip_roll := -HIP_ROLL * c * w                     # 디딘 발 쪽으로 골반이 기운다 (로브 자락이 좌우로)
	var torso_yaw := -leg_a * 0.22
	var torso_pitch := 0.0
	var sway := 0.015 * c * w
	var bob := BOB * w * cos(2.0 * _gait)                 # 디딜 때 가장 낮고 다리가 지나갈 때 가장 높다
	var staff_bounce := 0.025 * cos(2.0 * _gait + 0.6) * w   # 지팡이 손이 걸음보다 살짝 늦게 통통
	# 다리 말고 몸·팔 흔들림을 motion 배율로 (모바일은 크게 확대돼서 줄인다. 다리는 그대로 = 발이 미끄러지지 않게)
	arm_staff *= motion
	arm_free *= motion
	flare_staff *= motion
	flare_free *= motion
	hip_yaw *= motion
	hip_roll *= motion
	torso_yaw *= motion
	sway *= motion
	bob *= motion
	staff_bounce *= motion

	# 숨쉬기 (서 있을 때)
	_idle_t += dt
	var idle := 1.0 - w
	var breath := sin(_idle_t * 2.4)
	arm_free += 0.05 * breath * idle
	arm_staff += 0.03 * sin(_idle_t * 2.4 + 1.0) * idle
	bob += 0.006 * breath * idle

	# 밀려남: 다리를 앞뒤로 벌려 버티고 팔을 허우적
	if kw > 0.01:
		var flail := sin(_idle_t * 17.0) * 0.25
		leg_a = lerpf(leg_a, -0.45, kw)
		leg_b = lerpf(leg_b, 0.4, kw)
		lift_a *= 1.0 - minf(kw, 1.0)
		lift_b *= 1.0 - minf(kw, 1.0)
		arm_staff = lerpf(arm_staff, -0.9 + flail, kw)
		arm_free = lerpf(arm_free, -1.3 - flail, kw)
		arm_spread = lerpf(arm_spread, 0.7, kw)
		staff_angle = lerpf(staff_angle, 0.6, kw)

	# 점멸: 몸을 앞으로 던지고 팔은 뒤로, 다리는 크게 벌림
	if dw > 0.01:
		leg_a = lerpf(leg_a, -0.7, dw)
		leg_b = lerpf(leg_b, 0.6, dw)
		arm_staff = lerpf(arm_staff, 0.6, dw)
		arm_free = lerpf(arm_free, 0.9, dw)
		staff_angle = lerpf(staff_angle, -0.4, dw)

	# 시전: 키프레임 값을 더한다 (처음·끝이 0 → 자세가 튀지 않음)
	arm_staff = maxf(arm_staff + key[0], -1.6)
	staff_angle += key[1]
	arm_free += key[2]
	torso_yaw += key[3]
	torso_pitch += key[4]
	var key_squash := key[5]

	# ── 6) 기울기 스프링: 걸을 때 앞으로 + 멈출 때 앞으로 쏠렸다 돌아옴 + 돌 때 안쪽으로 + 넉백 + 점멸
	var accel_fwd := _accel.dot(forward)
	var pitch_target := LEAN * w + clampf(-accel_fwd * 0.005, 0.0, 0.14) * (1.0 - minf(kw, 1.0)) + 0.25 * dw - (0.08 if dash_windup else 0.0)
	var roll_target := clampf(-_yaw_vel * 0.035 * w, -0.14, 0.14)
	if kw > 0.01:
		# 밀리는 방향으로 윗몸이 젖혀진다 (빠를수록 크게)
		var push := to_local * (_vel.normalized() * clampf(speed / 5.0, 0.0, 1.0) * 0.3 * kw)
		pitch_target += push.z
		roll_target -= push.x
	_pitch = _spring(_pitch, pitch_target, 14.0, 0.5, dt)
	_roll = _spring(_roll, roll_target, 14.0, 0.5, dt)
	_hit_pitch = _spring(_hit_pitch, 0.0, 22.0, 0.35, dt)   # 피격 반동: 1~2번 출렁이고 멈춤
	_hit_roll = _spring(_hit_roll, 0.0, 22.0, 0.35, dt)
	_squash = _spring(_squash, 0.0, 22.0, 0.35, dt)
	# 2차 동작: 모자 끝·로브 자락이 몸보다 늦게 따라온다
	var accel_local := to_local * _accel
	_hat_x = _spring(_hat_x, -float(style["hat_bend"]) - _pitch.x * 0.9 - accel_local.z * 0.012 + 0.12 * motion * w * cos(2.0 * _gait - 0.8), 16.0, 0.3, dt)
	_hat_z = _spring(_hat_z, -_roll.x * 0.9 - hip_roll * 0.5 + accel_local.x * 0.012, 16.0, 0.3, dt)
	_skirt_x = _spring(_skirt_x, 0.14 * w * (1.0 if not backwards else -1.0) + clampf(accel_local.z * 0.006, -0.12, 0.12) + 0.15 * dw, 18.0, 0.45, dt)

	# ── 7) 적용
	_body.position = Vector3(sway, bob - (0.12 if in_lava else 0.0), 0.0)
	_body.rotation = Vector3(_pitch.x + _hit_pitch.x, 0.0, _roll.x + _hit_roll.x)
	var sq := _squash.x + key_squash
	var stretch := 0.14 * dw    # 점멸: 진행 방향으로 늘어남 (가늘고 길게 = 휙)
	_body.scale = Vector3(1.0 + sq * 0.5 - stretch * 0.3, 1.0 - sq - stretch * 0.2, 1.0 + sq * 0.5 + stretch)
	_hips.rotation = Vector3(0.0, hip_yaw, hip_roll)
	_legs[0].rotation.x = leg_a
	_legs[1].rotation.x = leg_b
	_legs[0].position.y = lift_a
	_legs[1].position.y = lift_b
	var stride_open := absf(s) * w
	_skirt.rotation = Vector3(_skirt_x.x, 0.0, 0.0)
	_skirt.scale = Vector3(1.0 + 0.08 * stride_open, 1.0 - 0.12 * stride_open, 1.0 + 0.08 * stride_open)   # 다리를 벌리면 자락이 퍼지며 들린다
	_torso.rotation = Vector3(torso_pitch, torso_yaw, -hip_roll * 0.6)
	_torso.scale.y = 1.0 + 0.015 * breath * idle
	# 머리: 걸음에 살짝 늦게 끄덕 + 카메라 쪽을 조금 돌아봄 (얼굴이 보이게, 시전 중엔 정면)
	var cam_local := to_local * Vector3(0, 0, 1)
	# 카메라를 등지면(각도 ±180° 근처) 돌아볼 방향이 왼쪽↔오른쪽으로 뒤집힌다 → 위로 걸을 때 머리가 좌우로 휙휙 떨렸다.
	# 등질수록 돌아보기를 0으로 줄여서 끊김 없이 이어지게 한다
	var cam_angle := atan2(cam_local.x, cam_local.z)
	var behind_fade := clampf((PI - absf(cam_angle)) / 1.2, 0.0, 1.0)
	var look_cam := clampf(cam_angle * 0.4, -0.6, 0.6) * behind_fade * (1.0 - cw) * (1.0 - minf(kw, 1.0))
	_head.rotation = Vector3(-0.08 + 0.05 * motion * w * sin(2.0 * _gait - 0.6) - torso_pitch * 0.4, look_cam - torso_yaw * 0.6, hip_roll * 0.3)
	_hat.rotation.x = -0.34 - 0.08 * w
	_arms[0].rotation = Vector3(arm_staff, 0.0, arm_spread + flare_staff)
	_arms[1].rotation = Vector3(arm_free, 0.0, -arm_spread - flare_free)
	_arms[0].position.y = 0.18 + staff_bounce
	# 지팡이: 팔이 흔들려도 거의 똑바로. 빠르게 휘두르는 순간엔 휘두르는 방향으로 납작하게 늘려 "번짐"(1~2프레임)
	var staff_speed := absf(staff_angle - _staff_prev) / dt
	_staff_prev = staff_angle
	var striking := _cast_t > 0.05 and _cast_t < 0.2   # 번짐은 시전 타격 순간에만
	var smear := clampf((staff_speed - 10.0) / 25.0, 0.0, 1.0) if striking else 0.0
	_staff.rotation = Vector3(staff_angle - arm_staff, 0.0, -arm_spread - flare_staff)
	_staff.scale = Vector3(1.0, 1.0 + 0.15 * smear, 1.0 + 1.5 * smear)
	_orb_flare = maxf(0.0, _orb_flare - dt * 3.0)
	_orb.scale = Vector3.ONE * (1.0 + 0.08 * sin(_idle_t * 6.0) + _orb_flare)   # 구슬이 은은하게 맥박, 시전 때 확
	_hat_tip.rotation = Vector3(_hat_x.x, 0.0, _hat_z.x)

	# 눈 깜빡임
	_blink_timer -= dt
	if _blink_timer < -0.09:
		_blink_timer = randf_range(2.0, 4.5)
	for eye in _eyes:
		eye.scale.y = 0.25 if _blink_timer < 0.0 else 1.0

	# 번쩍임 / 용암 위 붉은 깜빡임
	_flash = maxf(0.0, _flash - delta * 6.0)
	_lava_tint = (0.35 + 0.25 * sin(Time.get_ticks_msec() / 60.0)) if in_lava else 0.0
	_set_flash()

	_shield.visible = (flags & PlayerState.FLAG_SHIELD) != 0
	if _shield.visible:
		_shield.scale = Vector3.ONE * (1.0 + sin(Time.get_ticks_msec() / 70.0) * 0.04)


func _set_flash() -> void:
	for m in _materials:
		m.set_shader_parameter("flash", _flash)
		m.set_shader_parameter("tint", Color(1.0, 0.25, 0.1, _lava_tint))


## 맞았다: 하얗게 번쩍 + 잠깐 멈칫(히트스톱) + 맞은 방향으로 젖혀짐 (dir = 월드 3D 방향)
func hit(dir: Vector3) -> void:
	_flash = 1.0
	_squash.x = -0.15
	_freeze = HIT_FREEZE
	# 멈칫이 끝나면 반동 스프링이 이 속도로 튕겨 나간다 → 맞은 방향으로 젖혀졌다 1~2번 출렁이며 돌아온다
	var local := Basis(Vector3.UP, _yaw).inverse() * dir.normalized()
	_hit_pitch.y += local.z * 7.0
	_hit_roll.y -= local.x * 7.0


func die(in_lava: bool, fall: bool = false) -> void:
	dying = DEATH_TIME
	_dying_in_lava = in_lava
	_dying_fall = fall
	_flash = 0.8


## 지팡이 끝 구슬의 월드 위치 (시전 섬광 위치)
func orb_position() -> Vector3:
	return _orb.global_position


## 머리 위치 (움직임 기록·디버그용)
func head_position() -> Vector3:
	return _head.to_global(Vector3(0, 0.18, 0))


## 시전 동작 시작 (cast 이벤트 또는 스냅샷 ct). 이미 막 시작했으면 다시 시작하지 않는다
func cast_pop() -> void:
	if _cast_t >= 0.0 and _cast_t < 0.12:
		return
	_cast_t = 0.0
	_squash.y += 1.2
	_orb_flare = 0.6


func _reset_motion(raw: Vector3, warp: int, yaw: float) -> void:
	_last_raw = raw
	_last_warp = warp
	_vel = Vector3.ZERO
	_accel = Vector3.ZERO
	_yaw = yaw
	_yaw_vel = 0.0
	_walk_w = 0.0
	_walk_s = Vector2.ZERO
	_knock_w = Vector2.ZERO
	_dash_w = Vector2.ZERO
	_cast_w = Vector2.ZERO
	_hit_pitch = Vector2.ZERO
	_hit_roll = Vector2.ZERO
	_dash_t = -1.0
	_dash_visual = Vector3.ZERO
	_pitch = Vector2.ZERO
	_roll = Vector2.ZERO
	_body.position.y = 0.0
	_body.rotation = Vector3.ZERO
	_body.scale = Vector3.ONE


func _start_dash(from: Vector3, to: Vector3) -> void:
	_dash_t = 0.0
	_squash.x = 0.08   # 예비동작: 웅크림
	_dash_from = from - to
	_dash_visual = _dash_from
	_last_ghost = from
	_spawn_ghost(from)


## 잔상: 지금 자세 그대로 반투명 복사본을 남기고 서서히 사라진다
func _spawn_ghost(at: Vector3) -> void:
	var parent := get_parent() as Node3D
	if parent == null:
		return
	_last_ghost = at
	var ghost := _body.duplicate() as Node3D
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(color.lightened(0.45), 0.45)
	mat.disable_receive_shadows = true
	for n in ghost.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(ghost)
	var xf := _body.global_transform
	xf.origin += at - position
	ghost.global_transform = xf
	var tw := ghost.create_tween()
	tw.tween_property(mat, "albedo_color:a", 0.0, GHOST_LIFE).set_ease(Tween.EASE_IN)
	tw.tween_callback(ghost.queue_free)


## 시전 키프레임 보간 → [지팡이 팔, 지팡이 각도, 빈손 팔, 비틀기, 숙이기, 찌그러짐]
func _sample_cast(t: float) -> Array[float]:
	var i := 0
	while i < CAST_KEYS.size() - 2 and t > float(CAST_KEYS[i + 1][0]):
		i += 1
	var k0: Array = CAST_KEYS[maxi(i - 1, 0)]
	var k1: Array = CAST_KEYS[i]
	var k2: Array = CAST_KEYS[i + 1]
	var k3: Array = CAST_KEYS[mini(i + 2, CAST_KEYS.size() - 1)]
	var u := clampf((t - float(k1[0])) / (float(k2[0]) - float(k1[0])), 0.0, 1.0)
	var out: Array[float] = []
	for ch in range(1, 7):
		out.append(_catmull(float(k0[ch]), float(k1[ch]), float(k2[ch]), float(k3[ch]), u))
	return out


static func _catmull(p0: float, p1: float, p2: float, p3: float, u: float) -> float:
	var u2 := u * u
	return 0.5 * (2.0 * p1 + (p2 - p0) * u + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * u2 + (3.0 * p1 - p0 - 3.0 * p2 + p3) * u2 * u)


## 감쇠 스프링 한 걸음 (state.x = 값, state.y = 속도). 프레임이 길면 잘게 나눠 계산 (튀지 않게)
static func _spring(state: Vector2, target: float, omega: float, zeta: float, dt: float) -> Vector2:
	var steps := ceili(dt / (1.0 / 120.0))
	var h := dt / steps
	for i in steps:
		state.y += (omega * omega * (target - state.x) - 2.0 * zeta * omega * state.y) * h
		state.x += state.y * h
	return state


func _node(parent: Node3D, pos: Vector3) -> Node3D:
	var n := Node3D.new()
	n.position = pos
	parent.add_child(n)
	return n


## 내 캐릭터 강조: 외곽선을 노랗고 두껍게 (여럿이 섞여 있어도 한눈에)
var _highlighted := false


func set_highlight(on: bool) -> void:
	if on == _highlighted:
		return
	_highlighted = on
	for m in _materials:
		var o := m.next_pass as ShaderMaterial
		if o:
			o.set_shader_parameter("color", Color("#ffe14d") if on else Color(0.07, 0.05, 0.1, 1.0))
			o.set_shader_parameter("thickness", 0.055 if on else MeshKit.OUTLINE_THICKNESS)


func _part(parent: Node3D, mesh: Mesh, pos: Vector3, c: Color, outlined: bool = true) -> MeshInstance3D:
	var m := MeshKit.toon_material(c, outlined)
	_materials.append(m)
	return MeshKit.add(parent, mesh, pos, m)
