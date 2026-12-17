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
	"card": preload("res://assets/sfx/card.wav"),
	"prism": preload("res://assets/sfx/prism.wav"),
	"gunshot": preload("res://assets/sfx/gunshot.wav"),
	"croak": preload("res://assets/sfx/croak.wav"),
	"spit": preload("res://assets/sfx/spit.wav"),
	"wind": preload("res://assets/sfx/wind.wav"),
	"fanfare": preload("res://assets/sfx/fanfare.wav"),
	"nova": preload("res://assets/sfx/nova.wav"),
	"bomb": preload("res://assets/sfx/bomb.wav"),
	"pickup": preload("res://assets/sfx/pickup.wav"),
	"dud": preload("res://assets/sfx/dud.wav"),
	"tick": preload("res://assets/sfx/tick.wav"),
	"phoenix": preload("res://assets/sfx/phoenix.wav"),
	"poof": preload("res://assets/sfx/poof.wav"),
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
	# (버튼을 다른 부모로 옮기면 node_added가 다시 와서, 이미 연결됐으면 건너뛴다)
	get_tree().node_added.connect(func(node: Node) -> void:
		if node is BaseButton and not (node as BaseButton).pressed.is_connected(_click):
			(node as BaseButton).pressed.connect(_click))


## 종료할 때 재생 중인 소리를 정리 (안 하면 종료 로그에 "리소스 누수" 경고가 뜬다)
func _exit_tree() -> void:
	for p in _players:
		p.stop()
		p.stream = null


func _click() -> void:
	play("click", -4.0, 1.0)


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
		"wall_break":
			play("shrink", -4.0, 1.4)
		"jail_out":
			play("go", -4.0, 1.2)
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
				if int(ev.get("tier", 0)) == 2:
					play("prism", -1.0)
		"reroll":
			if mine:
				play("card", -2.0)
		"nova":
			play("nova", vol)
		"bomb":
			play("bomb", 0.0)
		"bomb_pass":
			play("pickup", -4.0, 0.7)
		"pickup":
			var dud := int(ev.get("kind", 0)) == Tuning.Buff.DUD
			play("dud" if dud else "pickup", 0.0 if mine else OTHERS_DB)
		"clone_pop":
			play("poof", -4.0)
		"phoenix":
			play("phoenix", 0.0)
		"meteor":
			play("clash", -2.0, 0.7)
		"frog_charge":
			play("croak", -3.0)
		"frog_spit":
			play("spit", -2.0)
		"wind_warn":
			play("wind", -4.0, 0.8)
		"wind":
			play("wind", 0.0)
		"rl_turn":
			play("beep", -2.0, 0.6)
		"confetti":
			play("fanfare", -2.0, 1.2)
		"fart":
			play("dud", 0.0, 0.6)
		"swap":
			play("blink", 0.0, 0.8)
		"freeze":
			play("reflect", 0.0, 0.6)
		"rocket":
			play("fireball", vol, 0.7)
		"boing":
			play("pickup", -3.0, 0.7)
		"wake", "slip", "hex":
			play("beep", -4.0, 1.4)
		"revenge":
			play("crit", -2.0, 0.8)
		"trampoline":
			play("pickup", -1.0, 0.6)
		"sneeze":
			play("nova", 0.0, 1.3)
		"tornado_fling":
			play("wind", -4.0, 1.4)
		"santa", "doppel":
			play("prism", -4.0)
		"ult":
			play("crit", 1.0, 0.7)
			play("bomb", -2.0, 1.3)
		"charge":
			play("blink", 0.0, 0.6)
		"bomb_land", "mine", "last_will":
			play("bomb", -1.0)
		"thunder", "storm_strike":
			play("lightning", -1.0, 0.8)
		"vortex":
			play("wind", -3.0, 0.6)
		"bounce":
			play("pickup", -3.0, 0.8)
		"rewind":
			play("phoenix", -2.0, 1.3)
		"quake":
			play("shrink", 0.0, 0.7)
		"rl_shot":
			play("gunshot", 0.0 if mine else -3.0)
