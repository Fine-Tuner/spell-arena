extends Node
## 효과음 재생 (autoload: Sfx).
## 소리 파일은 tools/gen_sfx.py가 코드로 만든 8비트 효과음 (assets/sfx).
## 같은 소리가 겹쳐도 되도록 재생기 여러 개를 돌려 쓰고, 같은 소리 연타는 살짝 막는다.

const SOUNDS := {
	"fireball": preload("res://assets/sfx/fireball.wav"),
	"lightning": preload("res://assets/sfx/lightning.wav"),
	"homing": preload("res://assets/sfx/homing.wav"),
	"reflect": preload("res://assets/sfx/reflect.wav"),
	"blink": preload("res://assets/sfx/blink.wav"),
	"hit": preload("res://assets/sfx/hit.wav"),
	"crit": preload("res://assets/sfx/crit.wav"),
	"clash": preload("res://assets/sfx/clash.wav"),
	"death": preload("res://assets/sfx/death.wav"),
	"shrink": preload("res://assets/sfx/shrink.wav"),
	"beep": preload("res://assets/sfx/beep.wav"),
	"go": preload("res://assets/sfx/go.wav"),
	"win": preload("res://assets/sfx/win.wav"),
	"lose": preload("res://assets/sfx/lose.wav"),
	"coin": preload("res://assets/sfx/coin.wav"),
	"click": preload("res://assets/sfx/click.wav"),
}

const VOICES := 12
const MIN_REPEAT_MS := 35      ## 같은 소리가 이보다 빨리 반복되면 무시 (소리 뭉개짐 방지)
const OTHERS_DB := -6.0        ## 남의 소리는 조금 작게

var _players: Array[AudioStreamPlayer] = []
var _next := 0
var _last_played := {}


func _ready() -> void:
	for i in VOICES:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_players.append(p)
	# 모든 버튼에 클릭 소리를 자동으로 붙인다
	get_tree().node_added.connect(func(node: Node) -> void:
		if node is BaseButton:
			(node as BaseButton).pressed.connect(play.bind("click", -4.0, 1.0)))


## 종료할 때 재생 중인 소리를 정리 (안 하면 종료 로그에 "리소스 누수" 경고가 뜬다)
func _exit_tree() -> void:
	for p in _players:
		p.stop()
		p.stream = null


func play(sound: String, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	if not SOUNDS.has(sound):
		return
	var now := Time.get_ticks_msec()
	if now - int(_last_played.get(sound, -10000)) < MIN_REPEAT_MS:
		return
	_last_played[sound] = now
	var p := _players[_next]
	_next = (_next + 1) % VOICES
	p.stream = SOUNDS[sound]
	p.volume_db = volume_db
	p.pitch_scale = pitch * randf_range(0.94, 1.06)  # 같은 소리도 매번 살짝 다르게
	p.play()


## 게임 이벤트 → 효과음. me = 내 플레이어 id (내 것이면 크게)
func on_event(ev: Dictionary, me: int) -> void:
	var mine := int(ev.get("id", 0)) == me
	var vol := 0.0 if mine else OTHERS_DB
	match ev["type"]:
		"cast":
			match int(ev["spell"]):
				Tuning.Spell.FIREBALL:
					play("fireball", vol)
				Tuning.Spell.HOMING:
					play("homing", vol)
				Tuning.Spell.REFLECT:
					play("reflect", vol)
		"lightning":
			play("lightning", vol)
		"blink":
			play("blink", vol)
		"hit":
			var involved := mine or int(ev.get("by", 0)) == me
			if ev.get("crit", false):  # 치명타: 쾅-칭! (일반 피격 소리 대신, 내가 관련되면 더 크게)
				play("crit", 1.0 if involved else -2.0)
			else:
				play("hit", 0.0 if involved else -3.0, 1.15 if mine else 1.0)
		"clash":
			play("clash", -2.0)
		"reflect":
			play("reflect", vol, 1.3)
		"death":
			play("death", 0.0 if mine else -3.0)
			if mine:
				play("lose", -2.0)
		"shrink":
			play("shrink", -3.0)
		"fight":
			play("go", -2.0)
		"round_end":
			if int(ev.get("winner", 0)) == me:
				play("win", -1.0)
		"match_end":
			play("win" if int(ev.get("winner", 0)) == me else "lose", 0.0)
		"buy":
			if mine:
				play("coin", -2.0)
