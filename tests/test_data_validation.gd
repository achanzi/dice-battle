# res://tests/test_data_validation.gd
# 运行：godot --headless --path . --script res://tests/test_data_validation.gd
# M2-1：DataRepository 校验测试。合法数据全通过；每类非法数据必须报出具体 ID 与原因。
# 非法样本由合法数据深拷贝后定点破坏构造（不依赖额外夹具文件）。
extends SceneTree

var passed := 0
var failed := 0
var data: Dictionary = {}

func _initialize() -> void:
	data = DataRepository.load_all()
	for t: String in [
		"test_valid_data_passes",
		"test_duplicate_hero_id",
		"test_duplicate_skill_id",
		"test_hero_enemy_id_collision",
		"test_missing_skill_reference",
		"test_missing_enemy_reference",
		"test_basic_skill_kind_mismatch",
		"test_wrong_lineup_size",
		"test_bad_numeric_range",
		"test_bad_enum",
		"test_heal_must_target_ally",
		"test_basic_energy_cost_nonzero",
		"test_energy_cost_over_max",
		"test_incomplete_rules_config",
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

## 校验结果中存在指定 id 的错误条目
func has_error_for(result: Dictionary, id: String) -> bool:
	for e: Dictionary in result.get("errors", []):
		if e.get("id", "") == id and String(e.get("reason", "")) != "":
			return true
	return false

func mutated() -> Dictionary:
	return data.duplicate(true)

func test_valid_data_passes() -> bool:
	var r: Dictionary = DataRepository.validate_all(data)
	assert_eq(r["ok"], true, "valid data ok")
	assert_eq(r["errors"], [], "valid data no errors")
	return true

func test_duplicate_hero_id() -> bool:
	var d := mutated()
	d["heroes"]["heroes"].append(d["heroes"]["heroes"][0].duplicate(true))
	var r: Dictionary = DataRepository.validate_all(d)
	assert_eq(r["ok"], false, "dup hero rejected")
	assert_eq(has_error_for(r, "hero_archer"), true, "dup hero reports id")
	return true

func test_duplicate_skill_id() -> bool:
	var d := mutated()
	d["skills"]["skills"].append(d["skills"]["skills"][0].duplicate(true))
	var r: Dictionary = DataRepository.validate_all(d)
	assert_eq(r["ok"], false, "dup skill rejected")
	assert_eq(has_error_for(r, "basic_archer"), true, "dup skill reports id")
	return true

func test_hero_enemy_id_collision() -> bool:
	var d := mutated()
	d["enemies"]["enemies"][0]["id"] = "hero_archer"
	var r: Dictionary = DataRepository.validate_all(d)
	assert_eq(r["ok"], false, "id collision rejected")
	assert_eq(has_error_for(r, "hero_archer"), true, "collision reports id")
	return true

func test_missing_skill_reference() -> bool:
	var d := mutated()
	d["heroes"]["heroes"][0]["skillId"] = "skill_not_exist"
	var r: Dictionary = DataRepository.validate_all(d)
	assert_eq(r["ok"], false, "missing skill ref rejected")
	assert_eq(has_error_for(r, "hero_archer"), true, "missing ref reports hero id")
	return true

func test_missing_enemy_reference() -> bool:
	var d := mutated()
	d["stages"]["stages"][0]["enemyLineup"][0] = "e_not_exist"
	var r: Dictionary = DataRepository.validate_all(d)
	assert_eq(r["ok"], false, "missing enemy ref rejected")
	assert_eq(has_error_for(r, "stage_01"), true, "missing enemy reports stage id")
	return true

func test_basic_skill_kind_mismatch() -> bool:
	# basicSkillId 指向 active 技能 → 必须报「非普攻」
	var d := mutated()
	d["heroes"]["heroes"][0]["basicSkillId"] = "skill_archer"
	var r: Dictionary = DataRepository.validate_all(d)
	assert_eq(r["ok"], false, "basic kind mismatch rejected")
	assert_eq(has_error_for(r, "hero_archer"), true, "kind mismatch reports hero id")
	return true

func test_wrong_lineup_size() -> bool:
	var d := mutated()
	d["stages"]["stages"][1]["enemyLineup"].pop_back()
	var r: Dictionary = DataRepository.validate_all(d)
	assert_eq(r["ok"], false, "lineup size rejected")
	assert_eq(has_error_for(r, "stage_02"), true, "lineup size reports stage id")
	return true

func test_bad_numeric_range() -> bool:
	var d := mutated()
	d["heroes"]["heroes"][1]["hp"] = -5
	d["heroes"]["heroes"][2]["critRate"] = 1.5
	var r: Dictionary = DataRepository.validate_all(d)
	assert_eq(r["ok"], false, "bad range rejected")
	assert_eq(has_error_for(r, "hero_mage"), true, "hp range reports id")
	assert_eq(has_error_for(r, "hero_tank"), true, "critRate range reports id")
	return true

func test_bad_enum() -> bool:
	var d := mutated()
	d["heroes"]["heroes"][0]["role"] = "刺客"  # subRole 值误入 role
	var r: Dictionary = DataRepository.validate_all(d)
	assert_eq(r["ok"], false, "bad role rejected")
	assert_eq(has_error_for(r, "hero_archer"), true, "bad role reports id")
	return true

func test_heal_must_target_ally() -> bool:
	var d := mutated()
	for s: Dictionary in d["skills"]["skills"]:
		if s["id"] == "skill_healer":
			s["targetSide"] = "enemy"
	var r: Dictionary = DataRepository.validate_all(d)
	assert_eq(r["ok"], false, "heal->enemy rejected")
	assert_eq(has_error_for(r, "skill_healer"), true, "heal side reports skill id")
	return true

func test_basic_energy_cost_nonzero() -> bool:
	var d := mutated()
	for s: Dictionary in d["skills"]["skills"]:
		if s["id"] == "basic_archer":
			s["energyCost"] = 1
	var r: Dictionary = DataRepository.validate_all(d)
	assert_eq(r["ok"], false, "basic cost rejected")
	assert_eq(has_error_for(r, "basic_archer"), true, "basic cost reports skill id")
	return true

func test_energy_cost_over_max() -> bool:
	var d := mutated()
	for s: Dictionary in d["skills"]["skills"]:
		if s["id"] == "skill_mage":
			s["energyCost"] = 99
	var r: Dictionary = DataRepository.validate_all(d)
	assert_eq(r["ok"], false, "cost over max rejected")
	assert_eq(has_error_for(r, "skill_mage"), true, "cost over max reports id")
	return true

func test_incomplete_rules_config() -> bool:
	var d := mutated()
	d["rules"]["energy"].erase("kill_bonus")
	d["rules"]["role_counter"].erase("辅助")
	var r: Dictionary = DataRepository.validate_all(d)
	assert_eq(r["ok"], false, "incomplete config rejected")
	assert_eq(has_error_for(r, "rules_config"), true, "config error reports rules_config")
	return true
