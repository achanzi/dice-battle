# res://tests/test_shields.gd
# 运行：godot --headless --path . --script res://tests/test_shields.gd
# D-NUM-01修订/D-NUM-02：护盾分类测试（docs/数值.md §6、MVP_RULES §2.6）。
# 覆盖：真伤跳过普通盾 / 真实盾吸收真伤 / 物理法术先耗普通盾再溢出真实盾 /
#       真实盾施加值×0.6 / 双盾独立到期清理 / shieldType 与 shield 配置校验。
# 概率分支用 ScriptedRng 确定性构造（rolls=[0.0, 1.0] → 必命中、不暴击）。
extends SceneTree

var passed := 0
var failed := 0
var cfg: Dictionary = {}

func _initialize() -> void:
	cfg = RulesConfig.load_from()
	for t: String in [
		"test_shield_config_frozen",
		"test_true_damage_skips_normal_shield",
		"test_true_shield_absorbs_true_damage",
		"test_true_damage_only_true_shield_when_both",
		"test_physical_normal_then_true_overflow",
		"test_true_shield_grant_discount",
		"test_normal_shield_grant_unchanged",
		"test_dual_shield_expiry_independent",
		"test_validation_shield_type_and_config",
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

## 构造最小战斗：R1 攻击者（输出），L1 目标（输出，hp1000 双抗0 必中不闪）。
## 其余槽位填充但不行动（order 只含 R1），骰点互异避免 CLASH。
func make_state() -> BattleState:
	var state := BattleState.new(cfg)
	var atk := unit_def("t_atk", "输出", 1000, 100)
	var def := unit_def("t_def", "输出", 1000, 100)
	state.init_battle("test_shields", [atk, filler(2, "R"), filler(3, "R"), filler(4, "R"), filler(5, "R"), filler(6, "R")],
		[def, filler(2, "L"), filler(3, "L"), filler(4, "L"), filler(5, "L"), filler(6, "L")], {})
	state.unit("R", 1)["die"] = 6
	state.unit("L", 1)["die"] = 3
	# 填充槽骰点仅为占位（不行动）：R 侧 1..5，L 侧避开 3 用 [1,2,4,5,6]
	var l_fill := [1, 2, 4, 5, 6]
	for slot in range(2, 7):
		state.unit("R", slot)["die"] = slot - 1
		state.unit("L", slot)["die"] = l_fill[slot - 2]
	state.plans = {"R": {1: {"die": 6, "skill": "basic", "target": 1}}, "L": {}}
	return state

func unit_def(id: String, role: String, hp: int, atk: int) -> Dictionary:
	return {"id": id, "name": id, "role": role, "hp": hp, "atk": atk,
		"pDef": 0, "mDef": 0, "critRate": 0.0, "critDamage": 1.5,
		"hitRate": 1.0, "dodgeRate": 0.0, "energyMax": 10,
		"basicSkillId": "basic_" + id, "skillId": "skill_" + id}

func filler(slot: int, side: String) -> Dictionary:
	return unit_def("filler_%s%d" % [side, slot], "辅助", 1000, 50)

func damage_skill(dtype: String) -> Dictionary:
	return {"id": "basic_t_atk", "kind": "basic", "effectType": "damage",
		"basePower": 1.0, "damageType": dtype, "energyCost": 0,
		"targetRule": "any_enemy", "targetSide": "enemy", "duration": 0}

func shield_skill(stype: String, power: float) -> Dictionary:
	return {"id": "skill_t_atk", "kind": "active", "effectType": "shield",
		"basePower": power, "damageType": "none", "shieldType": stype, "energyCost": 0,
		"targetRule": "any_ally", "targetSide": "ally", "duration": 2}

## 结算 R1 的一次行动；rolls=[0.0, 1.0] → 命中、不暴击。M_d = 2.0（6>3）。
func resolve_once(state: BattleState, skill: Dictionary, target_slot: int = 1,
		target_side: String = "L") -> BattleLog:
	state.plans["R"][1]["skill"] = "active" if skill["kind"] == "active" else "basic"
	state.plans["R"][1]["target"] = target_slot
	# 两个槽位都注册本次技能，避免 basic/active 映射错位
	var skills := {"basic_t_atk": skill, "skill_t_atk": skill}
	var log := BattleLog.new()
	var resolver := ActionResolver.new(cfg)
	resolver.resolve_round(state, [{"side": "R", "slot": 1, "order_index": 1}],
		skills, ScriptedRng.new([0.0, 1.0]), log)
	return log

func test_shield_config_frozen() -> bool:
	assert_eq(cfg["shield"]["types"], ["normal", "true"], "D-NUM-02 shield types")
	assert_eq(cfg["shield"]["true_shield_power_scale"], 0.6, "D-NUM-02 scale 0.6")
	assert_eq(cfg["shield"]["normal_absorb_order"], "normal_then_true", "D-NUM-02 absorb order")
	assert_eq(cfg["damage"]["true_damage_ignores_normal_shield"], true, "D-NUM-01 rev flag")
	return true

func test_true_damage_skips_normal_shield() -> bool:
	# 真伤 100×1.0×2.0×1.0=200；普通盾 300 不吸收，HP 1000→800，普通盾不变
	var state := make_state()
	var target := state.unit("L", 1)
	target["shield"] = 300
	target["shield_turns"] = 2
	var log := resolve_once(state, damage_skill("true"))
	assert_eq(target["hp"], 800, "true dmg bypasses normal shield → hp 800")
	assert_eq(target["shield"], 300, "normal shield untouched")
	assert_eq(target["true_shield"], 0, "no true shield consumed")
	var ev: Dictionary = log.entries[0]
	assert_eq(ev["event"], &"ACTION", "ACTION event")
	assert_eq(ev["absorbed"], 0, "absorbed(normal)=0")
	assert_eq(ev["absorbed_true"], 0, "absorbed_true=0")
	return true

func test_true_shield_absorbs_true_damage() -> bool:
	# 真伤 200；真实盾 150 吸收 150，HP 1000→950，真实盾归零
	var state := make_state()
	var target := state.unit("L", 1)
	target["true_shield"] = 150
	target["true_shield_turns"] = 2
	var log := resolve_once(state, damage_skill("true"))
	assert_eq(target["hp"], 950, "true shield absorbs 150, hp -50")
	assert_eq(target["true_shield"], 0, "true shield depleted")
	assert_eq(log.entries[0]["absorbed_true"], 150, "absorbed_true=150")
	return true

func test_true_damage_only_true_shield_when_both() -> bool:
	# 双盾并存：真伤 200 只耗真实盾 100，普通盾 300 不变，HP 1000→900
	var state := make_state()
	var target := state.unit("L", 1)
	target["shield"] = 300
	target["shield_turns"] = 2
	target["true_shield"] = 100
	target["true_shield_turns"] = 2
	resolve_once(state, damage_skill("true"))
	assert_eq(target["shield"], 300, "normal shield untouched with both")
	assert_eq(target["true_shield"], 0, "true shield consumed first")
	assert_eq(target["hp"], 900, "hp -100 overflow")
	return true

func test_physical_normal_then_true_overflow() -> bool:
	# 物理 200：普通盾 100 先吸收，真实盾 300 再吸收 100，HP 无伤
	var state := make_state()
	var target := state.unit("L", 1)
	target["shield"] = 100
	target["shield_turns"] = 2
	target["true_shield"] = 300
	target["true_shield_turns"] = 2
	var log := resolve_once(state, damage_skill("physical"))
	assert_eq(target["shield"], 0, "normal shield drained first")
	assert_eq(target["true_shield"], 200, "overflow into true shield")
	assert_eq(target["hp"], 1000, "no hp loss")
	assert_eq(log.entries[0]["absorbed"], 100, "absorbed(normal)=100")
	assert_eq(log.entries[0]["absorbed_true"], 100, "absorbed_true=100")
	# 仅普通盾不足：物理 200，普通盾 50 → HP -150（无真实盾兜底）
	var s2 := make_state()
	var t2 := s2.unit("L", 1)
	t2["shield"] = 50
	t2["shield_turns"] = 2
	resolve_once(s2, damage_skill("physical"))
	assert_eq(t2["hp"], 850, "normal-only overflow to hp")
	return true

func test_true_shield_grant_discount() -> bool:
	# 真实盾 basePower=300，M_d=2.0（6>3）→ floor(300×2×0.6)=360
	var state := make_state()
	var target := state.unit("R", 2)  # 友方目标 die1，6>1 → M_d=2.0
	target["die"] = 1
	var log := resolve_once(state, shield_skill("true", 300.0), 2, "R")
	assert_eq(target["true_shield"], 360, "true shield 300×2×0.6=360")
	assert_eq(target["shield"], 0, "normal shield untouched by true grant")
	assert_eq(target["true_shield_turns"], 2, "true shield duration")
	var ev: Dictionary = log.entries[0]
	assert_eq(ev["event"], &"SHIELD", "SHIELD event")
	assert_eq(ev["shield_type"], "true", "event shield_type=true")
	assert_eq(ev["amount"], 360, "event amount=360")
	return true

func test_normal_shield_grant_unchanged() -> bool:
	# 缺省 shieldType（不声明）→ normal，300×2=600 不打折（向后兼容）
	var state := make_state()
	var target := state.unit("R", 2)
	target["die"] = 1
	var skill := shield_skill("normal", 300.0)
	skill.erase("shieldType")
	var log := resolve_once(state, skill, 2, "R")
	assert_eq(target["shield"], 600, "normal shield 300×2=600 no discount")
	assert_eq(target["true_shield"], 0, "true shield untouched by normal grant")
	assert_eq(log.entries[0]["shield_type"], "normal", "event shield_type=normal")
	return true

func test_dual_shield_expiry_independent() -> bool:
	# 双盾独立计时：普通盾 1 回合、真实盾 2 回合；tick 一次只清普通盾
	var state := make_state()
	var target := state.unit("L", 1)
	target["shield"] = 100
	target["shield_turns"] = 1
	target["true_shield"] = 200
	target["true_shield_turns"] = 2
	state.tick_end_of_round()
	assert_eq(target["shield"], 0, "normal shield expired")
	assert_eq(target["true_shield"], 200, "true shield survives round 1")
	assert_eq(target["true_shield_turns"], 1, "true shield turns decremented")
	state.tick_end_of_round()
	assert_eq(target["true_shield"], 0, "true shield expired round 2")
	return true

func test_validation_shield_type_and_config() -> bool:
	# 合法数据全量通过（含新 shield 配置节）
	var data := DataRepository.load_all()
	assert_eq(DataRepository.validate_all(data)["ok"], true, "current data valid with shield cfg")
	# 非法 shieldType 报错
	var bad := DataRepository.load_all()
	for s: Dictionary in bad["skills"]["skills"]:
		if s["effectType"] == "shield":
			s["shieldType"] = "magic"
			break
	var r1 := DataRepository.validate_all(bad)
	assert_eq(r1["ok"], false, "illegal shieldType rejected")
	var found := false
	for e: Dictionary in r1["errors"]:
		if String(e["reason"]).contains("shieldType"):
			found = true
	assert_eq(found, true, "error mentions shieldType")
	# 非 shield 技能声明 shieldType 报错
	var bad2 := DataRepository.load_all()
	bad2["skills"]["skills"][0]["shieldType"] = "normal"
	assert_eq(DataRepository.validate_all(bad2)["ok"], false, "shieldType on non-shield rejected")
	# 缺 shield 配置节报错
	var bad3 := DataRepository.load_all()
	bad3["rules"].erase("shield")
	var r3 := DataRepository.validate_all(bad3)
	assert_eq(r3["ok"], false, "missing shield cfg rejected")
	# 强度系数越界报错
	var bad4 := DataRepository.load_all()
	bad4["rules"]["shield"]["true_shield_power_scale"] = 1.5
	assert_eq(DataRepository.validate_all(bad4)["ok"], false, "scale >1 rejected")
	return true