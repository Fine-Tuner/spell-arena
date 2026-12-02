extends SceneTree
## 로직 테스트 러너.
## 실행: godot --headless --path . -s tests/run_tests.gd
##
## tests/test_*.gd 파일의 test_로 시작하는 함수를 전부 실행한다.
## 각 테스트는 t.check(조건, "설명")으로 검증한다. 하나라도 실패하면 종료 코드 1.

const SUITES := [
	"res://tests/test_sim.gd",
]

var _failures := 0
var _checks := 0
var _current := ""


func _initialize() -> void:
	for path: String in SUITES:
		var suite: Object = load(path).new()
		suite.set("t", self)
		for m in suite.get_method_list():
			var method_name: String = m["name"]
			if not method_name.begins_with("test_"):
				continue
			_current = "%s::%s" % [path.get_file().get_basename(), method_name]
			var before := _failures
			suite.call(method_name)
			print("%s %s" % ["ok  " if _failures == before else "FAIL", _current])
	print("\n%d checks, %d failures" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func check(cond: bool, message: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		printerr("    ✗ %s: %s" % [_current, message])
