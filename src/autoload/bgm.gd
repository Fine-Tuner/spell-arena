extends Node
## 배경음악 (autoload: Bgm). 곡은 tools/gen_bgm.py가 코드로 만든 칩튠 (assets/bgm).
## 곡이 바뀌면 두 재생기를 엇갈려 0.8초 동안 겹쳐 바꾼다 (뚝 끊기지 않게).
## 긴박할 때(결투, 아레나가 거의 다 줄었을 때)는 살짝 빠르고 높게 → 심장이 뛰는 느낌.

const TRACKS := {
	"shop": preload("res://assets/bgm/shop.ogg"),
	"normal": preload("res://assets/bgm/normal.ogg"),
	"ice": preload("res://assets/bgm/ice.ogg"),
	"abyss": preload("res://assets/bgm/abyss.ogg"),
	"slime": preload("res://assets/bgm/slime.ogg"),
	"redlight": preload("res://assets/bgm/redlight.ogg"),
}
## 맵(Tuning.Arena 순서) → 곡
const ARENA_TRACKS := ["normal", "ice", "abyss", "slime", "redlight", "shop", "redlight", "abyss", "normal", "ice", "abyss"]
const BASE_DB := -9.0          ## 효과음보다 작게
const FADE := 0.8

var _players: Array[AudioStreamPlayer] = []
var _active := 0
var _current := ""
var _pitch := 1.0
var _target_pitch := 1.0
var _duck := 0.0               ## 잠깐 줄이기 (술래가 돌아볼 때 정적) 0~1


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for i in 2:
		var p := AudioStreamPlayer.new()
		p.volume_db = -80.0
		add_child(p)
		_players.append(p)
	for s: AudioStream in TRACKS.values():
		(s as AudioStreamOggVorbis).loop = true


## 종료할 때 재생 중인 곡을 정리 (안 하면 종료 로그에 "리소스 누수" 경고)
func _exit_tree() -> void:
	for p in _players:
		p.stop()
		p.stream = null


func play(track: String) -> void:
	# 헤드리스(자동 테스트)에서는 틀지 않는다: 소리도 안 나고, 종료할 때 재생 객체가 남았다는 경고만 생긴다
	if track == _current or not TRACKS.has(track) or _players.is_empty() or DisplayServer.get_name() == "headless":
		return
	_current = track
	_active = 1 - _active
	var p := _players[_active]
	p.stream = TRACKS[track]
	p.volume_db = -40.0
	p.play()
	_target_pitch = 1.0


func stop() -> void:
	_current = ""
	_active = 1 - _active   # 둘 다 꺼지게 (활성 재생기가 빈 채로 남는다)
	_players[_active].stop()


func play_arena(kind: int) -> void:
	play(ARENA_TRACKS[clampi(kind, 0, ARENA_TRACKS.size() - 1)])


## 긴박함: 0 보통 ~ 1 최고 (속도·음높이 최대 +8%)
func set_tension(k: float) -> void:
	_target_pitch = 1.0 + 0.08 * clampf(k, 0.0, 1.0)


## 술래가 지켜보는 동안 음악을 확 줄인다 (정적 → 긴장)
func set_duck(k: float) -> void:
	_duck = clampf(k, 0.0, 1.0)


func _process(delta: float) -> void:
	var music := Settings.music
	var target_db := BASE_DB + linear_to_db(maxf(music * (1.0 - 0.8 * _duck), 0.0001))
	for i in _players.size():
		var p := _players[i]
		if not p.playing:
			continue
		var goal := target_db if i == _active and _current != "" else -60.0
		p.volume_db = move_toward(p.volume_db, goal, delta * 60.0 / FADE)
		if i != _active and p.volume_db <= -59.0:
			p.stop()
	_pitch = move_toward(_pitch, _target_pitch, delta * 0.1)
	_players[_active].pitch_scale = _pitch
