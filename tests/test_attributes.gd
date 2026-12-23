# res://tests/test_attributes.gd
# 运行：godot --headless --path . --script res://tests/test_attributes.gd
# M1-1：属性测试 A10（命中/闪避）、A11（暴击）、A12（双抗/真实伤害）。
# 每个概率分支用 ScriptedRng 确定性构造，含边界值（roll==概率）。
extends SceneTree

var passed := 0
var failed := 0
var cfg: Dictionary = {}
var fx: Dictionary = {}

func _initialize() -> void:
	cfg = RulesConfig.load_from()
	fx = DataRepository.load_table("fixtures")
	for t: String in [
		"test_attribute_config_frozen",
		"test_a10_hit_formula",
		"test_a10_miss_event",
		"test_a10_boundaries",
		"test_a10_clamp_zero_and_one",
		"test_a11_crit_formula_and_event",
		"test_a11_crit_boundary",
		"test_a12_physical_defense",
		"test_a12_magic_defense",
		"test_a12_true_ignores_defense",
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

func assert_near(actual: float, expected: float, label: String) -> void:
	if absf(actual - expected) < 0.0001:
		passed += 1
	else:
		failed += 1
		push_error("FAIL %s: expected %f, got %f" % [label, expected, actual])

func resolve_case(case_name: String) -> Dictionary:
	var c: Dictionary = fx["cases"][case_name]
	var attacker: Dictionary = fx["attacker"].duplicate()
	var defender: Dictionary = fx["defender"].duplicate()
	attacker.merge(c.get("attacker_override", {}), true)
	defender.merge(c.get("defender_override", {}), true)
	if c.has("attacker_role"):
		attacker["role"] = c["attacker_role"]
	if c.has("defender_role"):
		defender["role"] = c["defender_role"]
	var calc := DamageCalculator.new(cfg)
	var rng := ScriptedRng.new(c.get("rolls", []))
	return calc.resolve_damage(
		float(attacker["atk"]),
		int(c["actor_die"]), int(c["target_die"]),
		attacker["role"], defender["role"],
		c["skill_type"], attacker, defender, rng)

func expected(case_name: String, key: String):
	return fx["cases"][case_name]["expected"][key]

func test_attribute_config_frozen() -> bool:
	assert_eq(cfg["hit"]["apply_to"], "damage_only", "Q8 hit damage only")
	assert_eq(cfg["damage"]["crit_multiplier_default"], 1.5, "A11 crit x1.5")
	assert_eq(cfg["damage"]["defense_formula"], "def_over_def_plus_k", "A12 formula")
	assert_eq(cfg["energy"]["per_turn"], 1, "A13 +1 per turn")
	assert_eq(cfg["energy"]["kill_bonus"], 1, "A13 kill +1")
	return true

func test_a10_hit_formula() -> bool:
	# P_hit = clamp(0.9 - 0.2, 0, 1) = 0.7；roll 0.5 < 0.7 → 命中
	var r := resolve_case("greater_hit_no_crit")
	assert_eq(r["hit"], true, "A10 hit when roll < P_hit")
	assert_near(r["hit_chance"], 0.7, "A10 P_hit exposed")
	return true

func test_a10_miss_event() -> bool:
	# roll 0.8 >= 0.7 → MISS，行动无效，且不消耗暴击 roll
	var r := resolve_case("miss")
	assert_eq(r["hit"], false, "A10 miss flag")
	assert_eq(r["final_damage"], 0, "A10 miss zero damage")
	assert_eq(r["events"], ["MISS"], "A10 MISS event")
	assert_eq(r["rolls_used"], 1, "A10 miss stops before crit")
	return true

func test_a10_boundaries() -> bool:
	# roll 略低于 P_hit → 命中（roll < P_hit 语义；精确相等受浮点表示误差影响，
	# 0.9-0.2 的 double 值略大于 0.7，无法用十进制字面量构造精确相等，取两侧近邻）
	var eq_case := resolve_case("hit_boundary_equal")
	assert_eq(eq_case["hit"], true, "A10 roll just below P_hit hits")
	# roll 略高于 P_hit → MISS
	var above := resolve_case("miss_boundary_above")
	assert_eq(above["hit"], false, "A10 roll>P_hit misses")
	assert_eq(above["events"], ["MISS"], "A10 boundary MISS event")
	return true

func test_a10_clamp_zero_and_one() -> bool:
	# hitRate=0 → P_hit=0，roll=0.0 也不命中
	var z := resolve_case("zero_hit_rate_never_hits")
	assert_near(z["hit_chance"], 0.0, "A10 clamp lower 0")
	assert_eq(z["hit"], false, "A10 P_hit=0 never hits")
	# hitRate=1, dodge=0 → P_hit=1，roll≈1 仍命中
	var o := resolve_case("full_hit_always_hits")
	assert_near(o["hit_chance"], 1.0, "A10 clamp upper 1")
	assert_eq(o["hit"], true, "A10 P_hit=1 always hits")
	return true

func test_a11_crit_formula_and_event() -> bool:
	# roll 0.1 < critRate 0.5 → 暴击，K_crit=1.5，日志 CRIT
	var r := resolve_case("less_hit_crit")
	assert_eq(r["crit"], true, "A11 crit flag")
	assert_eq(r["crit_multiplier"], 1.5, "A11 default x1.5")
	assert_eq(r["events"], ["CRIT"], "A11 CRIT event")
	assert_eq(r["final_damage"], expected("less_hit_crit", "final_damage"), "A11 crit damage")
	# roll 0.9 >= 0.5 → 不暴击，K_crit=1.0
	var n := resolve_case("greater_hit_no_crit")
	assert_eq(n["crit"], false, "A11 no crit")
	assert_eq(n["crit_multiplier"], 1.0, "A11 no-crit x1.0")
	return true

func test_a11_crit_boundary() -> bool:
	# roll == critRate(0.5) → 不暴击
	var r := resolve_case("crit_boundary_equal")
	assert_eq(r["crit"], false, "A11 roll==critRate no crit")
	assert_eq(r["events"], [], "A11 boundary no event")
	return true

func test_a12_physical_defense() -> bool:
	# pDef=100 → R_def = 100/200 = 0.5
	var r := resolve_case("greater_hit_no_crit")
	assert_near(r["defense_reduction"], 0.5, "A12 pDef reduction")
	assert_eq(r["final_damage"], expected("greater_hit_no_crit", "final_damage"), "A12 physical damage")
	return true

func test_a12_magic_defense() -> bool:
	# mDef=300 → R_def = 300/400 = 0.75，用魔防不用物防
	var r := resolve_case("magic_defense")
	assert_near(r["defense_reduction"], 0.75, "A12 mDef reduction")
	assert_eq(r["final_damage"], expected("magic_defense", "final_damage"), "A12 magic damage")
	return true

func test_a12_true_ignores_defense() -> bool:
	# true 伤害无视双抗：R_def=0，100×2×1.5=300
	var r := resolve_case("true_damage_ignores_defense")
	assert_near(r["defense_reduction"], 0.0, "A12 true no reduction")
	assert_eq(r["final_damage"], expected("true_damage_ignores_defense", "final_damage"), "A12 true damage")
	return true

# TODO-M1-2: A13 能量增减与技能消耗（属 BattleState/TurnManager，本阶段不做）
