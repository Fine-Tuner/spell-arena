class_name Tutorial
extends Node
## 첫 판 따라 하기 (혼자, 오프라인). 메뉴의 "처음이라면: 따라 하기" 또는 --tutorial
##
##   1) 움직여 보기  → 조금 걸으면 통과
##   2) 화염구 쏘기  → 한 번 쏘면 통과, 허수아비 등장
##   3) 허수아비를 밀어서 용암에 빠뜨리기 → 진짜 라운드. 허수아비가 빠지면 완료 (내가 빠지면 다음 라운드에서 다시)
##   끝나면 Settings.tutorial_done = true, 몇 초 뒤 메뉴로
##
## "때려서 죽이는 게 아니라 밀어서 빠뜨린다"는 게임의 핵심을 첫 판에 직접 해 보게 하는 게 목적.

enum Step { MOVE, FIRE, PUSH, DONE }

const MOVE_DISTANCE := 60.0
const BACK_TO_MENU_AFTER := 4.0

var game: Node                   ## game.gd
var step := Step.MOVE
var _start_pos := Vector2.INF
var _dummy_id := 0
var _done_timer := 0.0
var _mobile := false


func _ready() -> void:
	_mobile = Net.platform == Tuning.Platform.MOBILE
	_log("start")
	_show()


func _process(delta: float) -> void:
	var sim: Sim = game._sim
	var me: PlayerState = sim.players.get(multiplayer.get_unique_id())
	if me == null:
		return
	match step:
		Step.MOVE:
			if _start_pos == Vector2.INF:
				_start_pos = me.position
			if me.position.distance_to(_start_pos) > MOVE_DISTANCE:
				_next(Step.FIRE, "좋아요!")
		Step.FIRE:
			if DevArgs.has("bot") and float(me.cooldowns.get(Tuning.Spell.FIREBALL, 0.0)) <= 0.0:
				(game.get("_input") as LocalInput).cast(Tuning.Spell.FIREBALL, me.position + Vector2(50, 0))   # 테스트(--bot): 적이 없어 AI가 안 쏘니 대신 한 번
			if float(me.cooldowns.get(Tuning.Spell.FIREBALL, 0.0)) > 0.0:
				_dummy_id = game._add_dummy()
				_next(Step.PUSH, "허수아비 등장!")
				get_tree().create_timer(1.2).timeout.connect(func() -> void: sim.start_match())
		Step.PUSH:
			var dummy: PlayerState = sim.players.get(_dummy_id)
			if sim.phase == Tuning.Phase.ROUND_END and dummy != null and not dummy.alive and me.alive:
				Settings.set_tutorial_done()
				_next(Step.DONE, "성공!")
		Step.DONE:
			_done_timer += delta
			if _done_timer > BACK_TO_MENU_AFTER:
				set_process(false)
				game._leave_tutorial()


func _next(to: int, praise: String) -> void:
	step = to
	_log("step %s" % Step.keys()[to])
	game._hud.announce(praise)
	_show()


func _show() -> void:
	game._hud.set_tutorial(text())


## 지금 단계 안내 (PC/모바일 조작이 다르다)
func text() -> String:
	match step:
		Step.MOVE:
			return "1/3 · 움직여 보세요  ·  " + ("왼쪽 조이스틱을 끌어요" if _mobile else "WASD 또는 마우스 우클릭")
		Step.FIRE:
			return "2/3 · 화염구를 쏴 보세요  ·  " + ("오른쪽 큰 버튼을 누른 채 끌어서 조준, 떼면 발사" if _mobile else "Q를 누르면 마우스 방향으로 발사")
		Step.PUSH:
			return "3/3 · 허수아비를 밀어서 용암에 빠뜨리세요!  ·  때리는 것보다 '밀어내기'가 중요해요"
		Step.DONE:
			return "완료! 이제 빠른 시작으로 진짜 상대와 붙어 보세요"
	return ""


func _log(text_: String) -> void:
	print("[TUTORIAL] " + text_)
