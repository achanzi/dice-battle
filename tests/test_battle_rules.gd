# res://tests/test_battle_rules.gd
# 运行：godot --headless --path . --script res://tests/test_battle_rules.gd
# M1-1：规则测试 A1/A2（同点、点数倍率）、A3–A6（克制全表）、A7（乘算顺序）。
# 期望值来自 data/test_fixtures.json，概率分支用 ScriptedRng 确定性构造。
extends SceneTree

var passed := 0
var failed := 0
var cfg: Dictionary = {}
var fx: Dictionary = {}

func _initialize() -> void:
	cfg = RulesConfig.load_from()
	fx = DataRepository.load_table("fixtures")
	for t: String in [
		"test_fixtures_loaded",
		"test_clash_point_multiplier",
		"test_point_multipliers",
		"test_role_counter_table",
		"test_role_counter_full_16",
		"test_a1_clash_short_circuit",
		"test_a2_multipliers_in_resolve",
		"test_a3_a6_counter_in_resolve",
		"test_a7_multiply_order",
		"test_gap2_floor_rounding",
		"test_seeded_rng_reproducible",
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

## 从夹具构造一次结算：攻守属性可被 case 覆盖，随机源按 rolls 脚本化。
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

func test_fixtures_loaded() -> bool:
	assert_eq(fx.is_empty(), false, "fixtures not empty")
	assert_eq(fx["cases"].size() >= 14, true, "fixture cases present")
	return true

func test_clash_point_multiplier() -> bool:
	var calc := DamageCalculator.new(cfg)
	assert_eq(calc.point_multiplier(3, 3), 0.0, "A1 clash invalid")
	return true

func test_point_multipliers() -> bool:
	var calc := DamageCalculator.new(cfg)
	assert_eq(calc.point_multiplier(5, 2), 2.0, "A2 greater")
	assert_eq(calc.point_multiplier(2, 5), 0.5, "A2 less")
	return true

func test_role_counter_table() -> bool:
	var rc := RoleCounter.new(cfg)
	assert_eq(rc.multiplier("输出", "守护"), 1.5, "A3")
	assert_eq(rc.multiplier("守护", "先锋"), 1.5, "A4")
	assert_eq(rc.multiplier("先锋", "输出"), 1.5, "A5")
	assert_eq(rc.multiplier("输出", "先锋"), 0.5, "A6")
	assert_eq(rc.multiplier("辅助", "输出"), 1.0, "Q9 support neutral")
	return true

func test_role_counter_full_16() -> bool:
	# GDD §2.2 全 4×4 表逐格断言（期望值即 GDD 表，来源冻结于 rules_config）
	var rc := RoleCounter.new(cfg)
	var gdd_table := {
		"输出": {"输出": 1.0, "守护": 1.5, "辅助": 1.0, "先锋": 0.5},
		"守护": {"输出": 1.0, "守护": 1.0, "辅助": 1.0, "先锋": 1.5},
		"辅助": {"输出": 1.0, "守护": 1.0, "辅助": 1.0, "先锋": 1.0},
		"先锋": {"输出": 1.5, "守护": 1.0, "辅助": 1.0, "先锋": 1.0},
	}
	for a: String in gdd_table:
		for d: String in gdd_table[a]:
			assert_eq(rc.multiplier(a, d), gdd_table[a][d], "counter %s->%s" % [a, d])
	return true

func test_a1_clash_short_circuit() -> bool:
	var r := resolve_case("clash")
	assert_eq(r["clash"], true, "A1 clash flag")
	assert_eq(r["final_damage"], 0, "A1 zero damage")
	assert_eq(r["events"], ["CLASH"], "A1 CLASH event")
	# 同点最先短路：不消耗任何随机数（不判命中/暴击）
	assert_eq(r["rolls_used"], 0, "A1 no rng consumed")
	assert_eq(r["hit"], false, "A1 no hit roll")
	assert_eq(r["crit"], false, "A1 no crit roll")
	return true

func test_a2_multipliers_in_resolve() -> bool:
	var g := resolve_case("greater_hit_no_crit")
	assert_eq(g["point_multiplier"], 2.0, "A2 greater in resolve")
	var l := resolve_case("less_hit_crit")
	assert_eq(l["point_multiplier"], 0.5, "A2 less in resolve")
	return true

func test_a3_a6_counter_in_resolve() -> bool:
	var g := resolve_case("greater_hit_no_crit")  # 输出→守护
	assert_eq(g["counter_multiplier"], 1.5, "A3 in resolve")
	var v := resolve_case("counter_vanguard_to_output")  # 先锋→输出
	assert_eq(v["counter_multiplier"], 1.5, "A5 in resolve")
	assert_eq(v["final_damage"], expected("counter_vanguard_to_output", "final_damage"), "A5 damage")
	var o := resolve_case("counter_output_to_vanguard")  # 输出→先锋
	assert_eq(o["counter_multiplier"], 0.5, "A6 in resolve")
	assert_eq(o["final_damage"], expected("counter_output_to_vanguard", "final_damage"), "A6 damage")
	return true

func test_a7_multiply_order() -> bool:
	# 基础100 × M_d2.0 × M_c1.5 × 暴击1.0 × (1-0.5) = 150
	var r := resolve_case("greater_hit_no_crit")
	assert_eq(r["final_damage"], expected("greater_hit_no_crit", "final_damage"), "A7 no-crit chain")
	assert_eq(r["events"], [], "A7 no events")
	# 基础100 × M_d0.5 × M_c1.5 × 暴击1.5 × (1-0.5) = 56.25 → floor 56
	var c := resolve_case("less_hit_crit")
	assert_eq(c["final_damage"], expected("less_hit_crit", "final_damage"), "A7 crit chain")
	assert_eq(c["events"], ["CRIT"], "A7 CRIT event")
	return true

func test_gap2_floor_rounding() -> bool:
	# 100 × 0.5 × 1.5 × (1-0.75) = 18.75 → floor 18
	var r := resolve_case("floor_rounding")
	assert_eq(r["final_damage"], expected("floor_rounding", "final_damage"), "GAP-2 floor")
	return true

func test_seeded_rng_reproducible() -> bool:
	# 同一固定种子 + 同一输入 → 完全一致的结算结果（T3）
	var c: Dictionary = fx["cases"]["greater_hit_no_crit"]
	var calc := DamageCalculator.new(cfg)
	var seed_val: int = int(cfg["rng"]["seed"])
	var r1: Dictionary = calc.resolve_damage(100.0, 5, 2, "输出", "守护", "physical",
		fx["attacker"], fx["defender"], SeededRng.new(seed_val))
	var r2: Dictionary = calc.resolve_damage(100.0, 5, 2, "输出", "守护", "physical",
		fx["attacker"], fx["defender"], SeededRng.new(seed_val))
	assert_eq(r1, r2, "T3 same seed identical result")
	return true

# TODO-M1-2: A8 行动顺序与死亡跳过 / A9 目标死亡顺位（属 TurnManager/ActionResolver，本阶段不做）
