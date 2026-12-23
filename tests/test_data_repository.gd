# res://tests/test_data_repository.gd
# 运行：godot --headless --path . --script res://tests/test_data_repository.gd
# M1-1：DataRepository 测试 —— JSON 表读取、fixtures 表入口、未知表容错、
# 以及「数值不硬编码」验证（改配置字典 → 计算结果随之变化）。
extends SceneTree

var passed := 0
var failed := 0

func _initialize() -> void:
	for t: String in [
		"test_load_rules_table",
		"test_load_fixtures_table",
		"test_load_skeleton_tables",
		"test_unknown_table_returns_empty",
		"test_values_are_config_driven",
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

func test_load_rules_table() -> bool:
	var rules := DataRepository.load_table("rules")
	assert_eq(rules.is_empty(), false, "rules table loads")
	assert_eq(rules["damage"]["defense_k"], 100, "rules from JSON")
	return true

func test_load_fixtures_table() -> bool:
	var fx := DataRepository.load_table("fixtures")
	assert_eq(fx.is_empty(), false, "fixtures table loads")
	assert_eq(fx["attacker"]["atk"], 100, "fixture attacker atk")
	assert_eq(fx["defender"]["pDef"], 100, "fixture defender pDef")
	assert_eq(fx["cases"].has("clash"), true, "fixture clash case")
	return true

func test_load_skeleton_tables() -> bool:
	for key: String in ["heroes", "skills", "stages", "enemies", "balance"]:
		var table := DataRepository.load_table(key)
		assert_eq(table.is_empty(), false, "%s skeleton loads" % key)
	return true

func test_unknown_table_returns_empty() -> bool:
	var t := DataRepository.load_table("no_such_table")
	assert_eq(t, {}, "unknown table empty dict")
	return true

func test_values_are_config_driven() -> bool:
	# T2 验证：同一输入，仅改配置字典中的数值，结果必须随之变化（无硬编码）
	var fx := DataRepository.load_table("fixtures")
	var cfg_a := RulesConfig.load_from()
	var cfg_b := RulesConfig.load_from()
	cfg_b["damage"]["point_multiplier_greater"] = 3.0
	cfg_b["damage"]["defense_k"] = 300
	var rolls: Array = fx["cases"]["greater_hit_no_crit"]["rolls"]
	var ra: Dictionary = DamageCalculator.new(cfg_a).resolve_damage(
		100.0, 5, 2, "输出", "守护", "physical",
		fx["attacker"], fx["defender"], ScriptedRng.new(rolls))
	var rb: Dictionary = DamageCalculator.new(cfg_b).resolve_damage(
		100.0, 5, 2, "输出", "守护", "physical",
		fx["attacker"], fx["defender"], ScriptedRng.new(rolls))
	assert_eq(ra["point_multiplier"], 2.0, "T2 default M_d from config")
	assert_eq(rb["point_multiplier"], 3.0, "T2 modified M_d from config")
	# cfg_b: 100×3×1.5×(1-100/400)=337.5 → floor 337
	assert_eq(rb["final_damage"], 337, "T2 modified defense_k changes result")
	assert_eq(ra["final_damage"] != rb["final_damage"], true, "T2 results differ")
	return true
