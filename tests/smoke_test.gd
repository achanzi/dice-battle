# res://tests/smoke_test.gd
# 运行：godot --headless --path . --script res://tests/smoke_test.gd
# Phase 0 最小冒烟测试：验证 core/ 纯逻辑、JSON 配置读取、固定种子可复现、
# 关键冻结默认值与空场景可加载。
extends SceneTree

var passed := 0
var failed := 0
var cfg: Dictionary = {}

func _initialize() -> void:
	cfg = RulesConfig.load_from()
	for t: String in [
		"test_config_loaded",
		"test_core_pure_logic",
		"test_fixed_seed_reproducible",
		"test_frozen_defaults",
		"test_main_scene_loads",
	]:
		if call(t) != true:
			failed += 1
			push_error("FAIL %s: did not finish (runtime error?)" % t)
	print("Results: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)

func assert_eq(actual, expected, label: String) -> void:
	if actual == expected:
		passed += 1
	else:
		failed += 1
		push_error("FAIL %s: expected %s, got %s" % [label, expected, actual])

func test_config_loaded() -> bool:
	assert_eq(cfg.is_empty(), false, "config not empty")
	assert_eq(cfg.get("version", ""), "0.1-phase0", "config version")
	return true

func test_core_pure_logic() -> bool:
	var rc = RulesConfig.new()
	var rng = SeededRng.new(1)
	assert_eq(rc is Node, false, "RulesConfig not Node")
	assert_eq(rng is Node, false, "SeededRng not Node")
	assert_eq(rc is RefCounted, true, "RulesConfig is RefCounted")
	assert_eq(rng is RefCounted, true, "SeededRng is RefCounted")
	return true

func test_fixed_seed_reproducible() -> bool:
	var seed_val: int = cfg["rng"]["seed"]
	var a := SeededRng.new(seed_val)
	var b := SeededRng.new(seed_val)
	var seq_a: Array[int] = []
	var seq_b: Array[int] = []
	for i in range(8):
		seq_a.append(a.next_int(1, 6))
		seq_b.append(b.next_int(1, 6))
	assert_eq(seq_a, seq_b, "fixed seed identical sequences")
	assert_eq(cfg["rng"]["mode"], "fixed", "fixed rng mode")
	return true

func test_frozen_defaults() -> bool:
	assert_eq(cfg["turn"]["order_slots"].size(), 12, "12 actors")
	assert_eq(cfg["turn"]["global_order"], "interleave_by_slot", "Q2 order")
	# JSON.parse_string 将数字解析为 float，故按浮点比较（数值等价）
	assert_eq(cfg["dice"]["pool"], [1.0, 2.0, 3.0, 4.0, 5.0, 6.0], "Q1 dice pool")
	assert_eq(cfg["dice"]["allow_idle"], false, "Q1 no idle dice")
	assert_eq(cfg["damage"]["point_multiplier_greater"], 2.0, "A2 greater")
	assert_eq(cfg["damage"]["point_multiplier_less"], 0.5, "A2 less")
	assert_eq(cfg["role_counter"]["输出"]["守护"], 1.5, "A3 output->guard")
	assert_eq(cfg["role_counter"]["守护"]["先锋"], 1.5, "A4 guard->vanguard")
	assert_eq(cfg["role_counter"]["先锋"]["输出"], 1.5, "A5 vanguard->output")
	assert_eq(cfg["role_counter"]["输出"]["先锋"], 0.5, "A6 output->vanguard")
	assert_eq(cfg["damage"]["defense_k"], 100, "Q7 defense k")
	assert_eq(cfg["energy"]["scope"], "per_hero", "Q5 energy scope")
	assert_eq(cfg["battle"]["max_rounds"], 30, "round cap")
	assert_eq(cfg["damage"]["rounding"], "floor", "GAP-2 rounding")
	assert_eq(cfg["target"]["retarget_wrap"], false, "GAP-1 no wrap")
	return true

func test_main_scene_loads() -> bool:
	var packed = load("res://scenes/main.tscn")
	assert_eq(packed != null, true, "main.tscn loads")
	return true
