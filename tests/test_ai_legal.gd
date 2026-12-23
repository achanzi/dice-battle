# res://tests/test_ai_legal.gd
# 运行：godot --headless --path . --script res://tests/test_ai_legal.gd
# M2-2：AI 合法性测试（A14：1~6 各用一次，每英雄恰好 1 枚）。
# 另覆盖：目标存活与侧向正确、技能能量合法、快照只读不污染真实战斗、同种子可复现、
# coordinate（坐标下降）与 exhaustive（完整 720 排列）两模式均产出合法方案。
extends SceneTree

var passed := 0
var failed := 0
var svc: BattleService
var skills_by_id := {}

func _initialize() -> void:
	svc = BattleService.new()
	for s: Dictionary in DataRepository.load_table("skills")["skills"]:
		skills_by_id[s["id"]] = s
	for t: String in [
		"test_ai_module_pure_logic",
		"test_first_round_plan_legal_both_sides",
		"test_plan_legal_across_battle",
		"test_partial_dead_team_plan_legal",
		"test_support_skills_target_allies",
		"test_plan_does_not_mutate_snapshot",
		"test_same_seed_reproducible",
		"test_exhaustive_mode_legal_and_optimal",
		"test_exhaustive_enumerates_720",
		"test_plan_accepted_by_session",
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

func start(stage_id: String = "stage_01", seed_val: int = 20261223) -> BattleSession:
	var r: Dictionary = svc.start_stage(stage_id, seed_val)
	assert_eq(r["ok"], true, "start_stage ok")
	return r["session"]

func new_ai(mode: String = "coordinate") -> AIController:
	var cfg := RulesConfig.load_from()
	cfg["ai"] = DataRepository.load_table("ai")["heuristic"]
	cfg["ai"]["search_mode"] = mode
	return AIController.new(cfg)

## 校验方案合法性（A14 + 目标/能量），逐条断言。label 用于定位。
func check_plan_legal(st: Dictionary, side: String, plan: Dictionary, label: String) -> void:
	var actions: Dictionary = plan.get("actions", {})
	var enemy_side := "L" if side == "R" else "R"
	# JSON 解析出的数字为 float，归一化为 int 再比较
	var pool: Array = []
	for d in RulesConfig.load_from()["dice"]["pool"]:
		pool.append(int(d))
	var seen_dice := {}
	var alive_slots: Array = []
	for u: Dictionary in st["teams"][side]:
		if u["hp"] > 0:
			alive_slots.append(u["slot"])
	assert_eq(actions.size(), alive_slots.size(), "%s: 每名存活英雄恰好 1 行动" % label)
	for slot: int in alive_slots:
		if not actions.has(slot):
			failed += 1
			push_error("FAIL %s: 槽位 %d 缺少行动" % [label, slot])
			continue
		var a: Dictionary = actions[slot]
		var u: Dictionary = st["teams"][side][slot - 1]
		var die: int = int(a["die"])
		assert_eq(pool.has(die), true, "%s: 槽位 %d 骰点在池内" % [label, slot])
		assert_eq(seen_dice.has(die), false, "%s: 骰子 %d 未重复" % [label, die])
		seen_dice[die] = true
		assert_eq(["basic", "active"].has(a["skill"]), true, "%s: 行动类型合法" % label)
		var skill_id: String = u["basicSkillId"] if a["skill"] == "basic" else u["skillId"]
		var skill: Dictionary = skills_by_id[skill_id]
		if a["skill"] == "active":
			assert_eq(int(u["energy"]) >= int(skill["energyCost"]), true,
				"%s: 槽位 %d 能量足够 (%d>=%d)" % [label, slot, u["energy"], skill["energyCost"]])
		var t_side := enemy_side if skill["targetSide"] == "enemy" else side
		var t_slot: int = int(a["target"])
		assert_eq(t_slot >= 1 and t_slot <= 6, true, "%s: 目标槽位范围" % label)
		assert_eq(st["teams"][t_side][t_slot - 1]["hp"] > 0, true,
			"%s: 槽位 %d 目标存活 (%s%d)" % [label, slot, t_side, t_slot])
	# 死亡英雄不得有行动
	for u: Dictionary in st["teams"][side]:
		if u["hp"] <= 0:
			assert_eq(actions.has(u["slot"]), false, "%s: 死亡英雄无行动" % label)
	# 存活英雄数 == 6 时，骰子必须 1~6 各一次（A14 核心）
	if alive_slots.size() == pool.size():
		for d: int in pool:
			assert_eq(seen_dice.has(d), true, "%s: 骰子 %d 已使用（不遗漏）" % [label, d])

func test_ai_module_pure_logic() -> bool:
	var ai = AIController.new(RulesConfig.load_from())
	assert_eq(ai is Node, false, "AIController not Node (T1)")
	assert_eq(ai is RefCounted, true, "AIController is RefCounted")
	return true

func test_first_round_plan_legal_both_sides() -> bool:
	var s := start()
	var st := s.get_public_state()
	# 快照必须是回合开始、全员能量 +1 之后的状态
	assert_eq(st["round"], 1, "round 1")
	assert_eq(st["teams"]["R"][0]["energy"], 1, "快照含回合开始 +1 能量")
	var ai := new_ai()
	for side: String in ["R", "L"]:
		check_plan_legal(st, side, ai.make_plan(st, side, SeededRng.new(7)), "首回合 %s" % side)
	return true

func test_plan_legal_across_battle() -> bool:
	## 打满一场：每回合双方方案都必须合法且被门面接受。
	for seed_val: int in [11, 22, 33]:
		var s := start("stage_02", seed_val)
		var ai_r := new_ai()
		var ai_l := new_ai()
		var rng_r := SeededRng.new(seed_val)
		var rng_l := SeededRng.new(seed_val + 1)
		var rounds := 0
		while true:
			var st := s.get_public_state()
			if st["phase"] == "end":
				break
			rounds += 1
			if rounds > 30:
				failed += 1
				push_error("FAIL 超过 30 回合未终局 seed=%d" % seed_val)
				break
			var pr: Dictionary = ai_r.make_plan(st, "R", rng_r)
			var pl: Dictionary = ai_l.make_plan(st, "L", rng_l)
			check_plan_legal(st, "R", pr, "seed%d r%d R" % [seed_val, rounds])
			check_plan_legal(st, "L", pl, "seed%d r%d L" % [seed_val, rounds])
			assert_eq(s.submit_plan("R", pr)["ok"], true, "门面接受 R 方案")
			assert_eq(s.submit_plan("L", pl)["ok"], true, "门面接受 L 方案")
			var res := s.lock_and_resolve()
			assert_eq(res["ok"], true, "结算成功")
		assert_eq(rounds <= 30, true, "回合数不超上限")
	return true

func test_partial_dead_team_plan_legal() -> bool:
	## 人为击伤/击杀若干英雄后，方案只覆盖存活英雄，骰子仍取自 1~6 且不重复。
	var s := start()
	var ai := new_ai()
	var rng := SeededRng.new(99)
	for round_i in range(12):
		var st := s.get_public_state()
		if st["phase"] == "end":
			break
		var pr: Dictionary = ai.make_plan(st, "R", rng)
		var pl: Dictionary = ai.make_plan(st, "L", rng)
		check_plan_legal(st, "R", pr, "残局 r%d R" % (round_i + 1))
		check_plan_legal(st, "L", pl, "残局 r%d L" % (round_i + 1))
		s.submit_plan("R", pr)
		s.submit_plan("L", pl)
		s.lock_and_resolve()
	return true

func test_support_skills_target_allies() -> bool:
	## 治疗/护盾技能必须指向存活的友方目标（GAP-4），不得指向敌方。
	var s := start()
	var ai := new_ai()
	var rng := SeededRng.new(5)
	var support_count := 0
	for round_i in range(20):
		var st := s.get_public_state()
		if st["phase"] == "end":
			break
		for side: String in ["R", "L"]:
			var plan: Dictionary = ai.make_plan(st, side, rng)
			var enemy_side := "L" if side == "R" else "R"
			for slot: int in plan["actions"]:
				var a: Dictionary = plan["actions"][slot]
				var u: Dictionary = st["teams"][side][slot - 1]
				var skill_id: String = u["basicSkillId"] if a["skill"] == "basic" else u["skillId"]
				var skill: Dictionary = skills_by_id[skill_id]
				if ["heal", "shield", "buff"].has(skill["effectType"]):
					support_count += 1
					assert_eq(skill["targetSide"], "ally", "支援技能目标侧为 ally")
					assert_eq(st["teams"][side][int(a["target"]) - 1]["hp"] > 0, true,
						"支援目标为存活友军")
				else:
					assert_eq(st["teams"][enemy_side][int(a["target"]) - 1]["hp"] > 0, true,
						"伤害目标为存活敌军")
		s.submit_plan("R", ai.make_plan(st, "R", rng))
		s.submit_plan("L", ai.make_plan(st, "L", rng))
		s.lock_and_resolve()
	assert_eq(support_count > 0, true, "对局中确实出现过治疗/护盾决策")
	return true

func test_plan_does_not_mutate_snapshot() -> bool:
	## AI 评分必须克隆/只读：传入快照与真实战斗状态都不得被改动。
	var s := start()
	var before := s.get_public_state()
	var copy_before := s.get_public_state()
	var ai := new_ai()
	ai.make_plan(before, "R", SeededRng.new(3))
	assert_eq(before, copy_before, "AI 未修改传入快照")
	assert_eq(s.get_public_state(), copy_before, "AI 未修改真实战斗状态")
	# exhaustive 模式同样不得污染
	ai = new_ai("exhaustive")
	ai.make_plan(before, "L", SeededRng.new(3))
	assert_eq(before, copy_before, "exhaustive 未修改传入快照")
	assert_eq(s.get_public_state(), copy_before, "exhaustive 未修改真实战斗状态")
	return true

func test_same_seed_reproducible() -> bool:
	for mode: String in ["coordinate", "exhaustive"]:
		var s1 := start()
		var s2 := start()
		var a1 := new_ai(mode)
		var a2 := new_ai(mode)
		var r1 := SeededRng.new(4242)
		var r2 := SeededRng.new(4242)
		for round_i in range(6):
			var st1 := s1.get_public_state()
			var st2 := s2.get_public_state()
			if st1["phase"] == "end":
				break
			var p1: Dictionary = a1.make_plan(st1, "R", r1)
			var p2: Dictionary = a2.make_plan(st2, "R", r2)
			assert_eq(p1, p2, "%s 同种子第 %d 回合方案一致" % [mode, round_i + 1])
			var q1: Dictionary = a1.make_plan(st1, "L", r1)
			var q2: Dictionary = a2.make_plan(st2, "L", r2)
			assert_eq(q1, q2, "%s 同种子第 %d 回合 L 方案一致" % [mode, round_i + 1])
			s1.submit_plan("R", p1)
			s1.submit_plan("L", q1)
			s2.submit_plan("R", p2)
			s2.submit_plan("L", q2)
			assert_eq(s1.lock_and_resolve()["events"], s2.lock_and_resolve()["events"],
				"%s 同种子第 %d 回合事件流一致" % [mode, round_i + 1])
	return true

func test_exhaustive_mode_legal_and_optimal() -> bool:
	## exhaustive 必须枚举全部 720 排列，且得分不低于 coordinate（同为合法方案）。
	var s := start()
	var st := s.get_public_state()
	var ex := new_ai("exhaustive")
	var co := new_ai("coordinate")
	var p_ex: Dictionary = ex.make_plan(st, "R", SeededRng.new(17))
	var p_co: Dictionary = co.make_plan(st, "R", SeededRng.new(17))
	check_plan_legal(st, "R", p_ex, "exhaustive 首回合")
	check_plan_legal(st, "R", p_co, "coordinate 首回合")
	var score_ex: float = ex.score_plan(st, "R", p_ex)
	var score_co: float = ex.score_plan(st, "R", p_co)
	assert_eq(score_ex >= score_co, true,
		"完整枚举得分不低于坐标下降 (%s >= %s)" % [score_ex, score_co])
	return true

func test_exhaustive_enumerates_720() -> bool:
	var s := start()
	var st := s.get_public_state()
	var ex := new_ai("exhaustive")
	ex.make_plan(st, "R", SeededRng.new(17))
	assert_eq(ex.last_stats["permutations_evaluated"], 720, "枚举 720 种骰子排列")
	var co := new_ai("coordinate")
	co.make_plan(st, "R", SeededRng.new(17))
	assert_eq(co.last_stats["permutations_evaluated"] < 720, true, "坐标下降评估数远小于 720")
	assert_eq(co.last_stats["permutations_evaluated"] > 0, true, "坐标下降确实进行了评估")
	return true

func test_plan_accepted_by_session() -> bool:
	## 三个关卡首回合，双方案均被门面接受（端到端合法性）。
	for stage_id: String in ["stage_01", "stage_02", "stage_03"]:
		var s := start(stage_id, 2026)
		var st := s.get_public_state()
		var ai := new_ai()
		var rng := SeededRng.new(8)
		var pr: Dictionary = ai.make_plan(st, "R", rng)
		var pl: Dictionary = ai.make_plan(st, "L", rng)
		check_plan_legal(st, "R", pr, "%s R" % stage_id)
		check_plan_legal(st, "L", pl, "%s L" % stage_id)
		assert_eq(s.submit_plan("R", pr)["ok"], true, "%s 门面接受 R" % stage_id)
		assert_eq(s.submit_plan("L", pl)["ok"], true, "%s 门面接受 L" % stage_id)
	return true
