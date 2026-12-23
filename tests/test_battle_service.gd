# res://tests/test_battle_service.gd
# 运行：godot --headless --path . --script res://tests/test_battle_service.gd
# M2-1：BattleService/BattleSession 门面测试。
# UI/AI 只能通过门面操作；公开状态为深拷贝；方案非法必须拒绝并报具体原因；
# 结算覆盖 A8（顺序/死亡跳过）、A9（顺位重比较）、A13（能量）、技能效果与胜负。
extends SceneTree

var passed := 0
var failed := 0
var svc: BattleService

func _initialize() -> void:
	svc = BattleService.new()
	for t: String in [
		"test_start_stage",
		"test_start_unknown_stage",
		"test_public_state_isolated",
		"test_submit_and_lock_basic_round",
		"test_invalid_plan_rejected",
		"test_a8_order_and_skip_dead",
		"test_a9_retarget_recompare",
		"test_a13_energy_gain_and_cost",
		"test_skill_heal_ally",
		"test_skill_shield_absorbs",
		"test_clash_voids_skill",
		"test_victory_and_event_stream",
		"test_seed_reproducible_full_battle",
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

## 构造方案：6 英雄按槽位 1..6 分配骰子 dice[i]，全部普攻目标敌方槽位 targets[i]。
## 可选 overrides: {slot: {"skill": "active"|"basic", "target": int}}
## 死亡英雄自动从方案剔除（门面要求死亡英雄不得提交行动）。
func make_plan(dice: Array, targets: Array, overrides: Dictionary = {},
		session: BattleSession = null, side: String = "") -> Dictionary:
	var actions := {}
	var dead := {}
	if session != null:
		for u: Dictionary in session.get_public_state()["teams"][side]:
			if u["hp"] <= 0:
				dead[u["slot"]] = true
	for i in range(6):
		var slot := i + 1
		if dead.has(slot):
			continue
		var a := {"die": dice[i], "skill": "basic", "target": targets[i]}
		a.merge(overrides.get(slot, {}), true)
		actions[slot] = a
	return {"actions": actions}

## 便捷：双方按固定骰序提交并结算一回合。死亡英雄自动剔除、死亡目标自动改指
## 敌方最低槽位存活者（模拟合法 UI/AI 行为）。返回 lock_and_resolve 结果。
func play_round(s: BattleSession, r_dice: Array, l_dice: Array,
		r_target: int = 1, l_target: int = 1,
		r_overrides: Dictionary = {}, l_overrides: Dictionary = {}) -> Dictionary:
	var st := s.get_public_state()
	var r_low := 0
	var l_low := 0
	for u: Dictionary in st["teams"]["L"]:
		if u["hp"] > 0 and (l_low == 0 or u["slot"] < l_low):
			l_low = u["slot"]
	for u: Dictionary in st["teams"]["R"]:
		if u["hp"] > 0 and (r_low == 0 or u["slot"] < r_low):
			r_low = u["slot"]
	var rt := r_target if _slot_alive(st, "L", r_target) else l_low
	var lt := l_target if _slot_alive(st, "R", l_target) else r_low
	var pr := make_plan(r_dice, [rt, rt, rt, rt, rt, rt], r_overrides, s, "R")
	var pe := make_plan(l_dice, [lt, lt, lt, lt, lt, lt], l_overrides, s, "L")
	var sr := s.submit_plan("R", pr)
	if not sr["ok"]:
		return sr
	var se := s.submit_plan("L", pe)
	if not se["ok"]:
		return se
	return s.lock_and_resolve()

func _slot_alive(st: Dictionary, side: String, slot: int) -> bool:
	return st["teams"][side][slot - 1]["hp"] > 0

func all_targets(t: int) -> Array:
	return [t, t, t, t, t, t]

func start(seed_val: int = 20261223) -> BattleSession:
	var r: Dictionary = svc.start_stage("stage_01", seed_val)
	assert_eq(r["ok"], true, "start_stage ok")
	return r["session"]

func test_start_stage() -> bool:
	var s := start()
	var st := s.get_public_state()
	assert_eq(st["stage_id"], "stage_01", "stage id")
	assert_eq(st["round"], 1, "round 1 after start")
	assert_eq(st["phase"], "prepare", "phase prepare")
	assert_eq(st["teams"]["R"].size(), 6, "6 heroes R")
	assert_eq(st["teams"]["L"].size(), 6, "6 enemies L")
	assert_eq(st["teams"]["R"][0]["energy"], 1, "A13 round-start +1 energy")
	assert_eq(st["teams"]["R"][0]["hp"], st["teams"]["R"][0]["hp_max"], "full hp")
	return true

func test_start_unknown_stage() -> bool:
	var r: Dictionary = svc.start_stage("stage_99", 1)
	assert_eq(r["ok"], false, "unknown stage rejected")
	assert_eq(String(r["errors"][0]["id"]), "stage_99", "unknown stage reports id")
	return true

func test_public_state_isolated() -> bool:
	var s := start()
	var st := s.get_public_state()
	st["teams"]["R"][0]["hp"] = -999
	st["round"] = 99
	var st2 := s.get_public_state()
	assert_eq(st2["teams"]["R"][0]["hp"] > 0, true, "public state deep-copied (hp)")
	assert_eq(st2["round"], 1, "public state deep-copied (round)")
	return true

func test_submit_and_lock_basic_round() -> bool:
	var s := start()
	var pr := make_plan([1, 2, 3, 4, 5, 6], all_targets(1))
	var pe := make_plan([6, 5, 4, 3, 2, 1], all_targets(1))
	assert_eq(s.submit_plan("R", pr)["ok"], true, "R plan accepted")
	assert_eq(s.submit_plan("L", pe)["ok"], true, "L plan accepted")
	var r: Dictionary = s.lock_and_resolve()
	assert_eq(r["ok"], true, "resolve ok")
	assert_eq(r["events"].size() > 0, true, "event stream non-empty")
	var st := s.get_public_state()
	assert_eq(st["round"], 2, "round advanced")
	# R 槽1 die1 vs L 槽1 die6 → M_d=0.5；L 槽1 die6 vs R 槽1 die1 → 2.0，双方都动过
	var acted := false
	for e: Dictionary in r["events"]:
		if e["event"] == &"ACTION":
			acted = true
	assert_eq(acted, true, "ACTION events present")
	return true

func test_invalid_plan_rejected() -> bool:
	var s := start()
	# 骰子重复
	var bad_dup := make_plan([1, 1, 3, 4, 5, 6], all_targets(1))
	var r1: Dictionary = s.submit_plan("R", bad_dup)
	assert_eq(r1["ok"], false, "duplicate dice rejected")
	assert_eq(String(r1["errors"][0]["reason"]).contains("骰"), true, "dup dice reason mentions dice")
	# 目标越界
	var bad_target := make_plan([1, 2, 3, 4, 5, 6], [1, 2, 3, 4, 5, 7])
	assert_eq(s.submit_plan("R", bad_target)["ok"], false, "target slot 7 rejected")
	# 能量不足放技能（回合1能量1 < cost3）
	var bad_energy := make_plan([1, 2, 3, 4, 5, 6], all_targets(1), {1: {"skill": "active"}})
	var r3: Dictionary = s.submit_plan("R", bad_energy)
	assert_eq(r3["ok"], false, "insufficient energy rejected")
	assert_eq(String(r3["errors"][0]["id"]).contains("hero_archer"), true, "energy error reports hero id")
	# 缺英雄行动
	var missing := make_plan([1, 2, 3, 4, 5, 6], all_targets(1))
	missing["actions"].erase(6)
	assert_eq(s.submit_plan("R", missing)["ok"], false, "missing action rejected")
	# 未提交双方就锁定
	var s2 := start()
	assert_eq(s2.lock_and_resolve()["ok"], false, "lock without both plans rejected")
	return true

func test_a8_order_and_skip_dead() -> bool:
	var s := start()
	# 用高伤快速击杀：R 全部 active 不可行（能量），改为多回合打到 L 槽1 死亡，
	# 验证后续回合事件流中 L 槽1 出现 SKIP_DEAD 且顺序按 R1,L1,R2,L2...
	s = start(777)
	var skip_found := false
	var order_ok := true
	for round_i in range(12):
		var r: Dictionary = play_round(s, [6, 5, 4, 3, 2, 1], [1, 2, 3, 4, 5, 6])
		assert_eq(r["ok"], true, "A8 resolve")
		if not r["ok"]:
			return true
		var seq: Array = []
		for e: Dictionary in r["events"]:
			if e["event"] == &"ACTION" or e["event"] == &"SKIP_DEAD" or e["event"] == &"CLASH" or e["event"] == &"MISS":
				seq.append(e.get("order_index", 0))
				if e["event"] == &"SKIP_DEAD" and e.get("side", "") == "L" and e.get("slot", 0) == 1:
					skip_found = true
		for i in range(1, seq.size()):
			if seq[i] <= seq[i - 1]:
				order_ok = false
		if s.get_public_state()["phase"] == "end":
			break
	assert_eq(order_ok, true, "A8 order_index strictly increasing")
	assert_eq(skip_found, true, "A8 dead actor skipped with SKIP_DEAD")
	return true

func test_a9_retarget_recompare() -> bool:
	# 构造：L 槽1 濒死。R 槽1（先手）击杀 L 槽1；R 槽2 也瞄准 L 槽1 → 必须 RETARGET
	# 到新目标并用新目标骰点重比较。用固定种子多回合打到出现 RETARGET。
	var s := start(4242)
	var retarget_found := false
	var recompare_ok := true
	for round_i in range(12):
		# L 合法骰序但槽1 固定 die3：R 前排大骰击杀 L 槽1 后，后排触发顺位
		var r: Dictionary = play_round(s, [6, 5, 4, 3, 2, 1], [3, 1, 2, 4, 5, 6])
		assert_eq(r["ok"], true, "A9 resolve")
		if not r["ok"]:
			return true
		for e: Dictionary in r["events"]:
			if e["event"] == &"RETARGET":
				retarget_found = true
				if not (e.has("from_slot") and e.has("to_slot") and e.has("new_target_die")):
					recompare_ok = false
		if s.get_public_state()["phase"] == "end":
			break
	assert_eq(retarget_found, true, "A9 RETARGET emitted")
	assert_eq(recompare_ok, true, "A9 retarget carries new target die")
	return true

func test_a13_energy_gain_and_cost() -> bool:
	var s := start()
	# 回合1能量1；普攻不耗能。打到回合3（能量3）R 槽1 放 active（cost3）→ 能量归0
	for round_i in range(2):
		play_round(s, [1, 2, 3, 4, 5, 6], [1, 2, 3, 4, 5, 6], 4, 4)
	var st := s.get_public_state()
	assert_eq(st["teams"]["R"][0]["energy"], 3, "A13 energy 3 at round 3")
	var r: Dictionary = play_round(s, [1, 2, 3, 4, 5, 6], [1, 2, 3, 4, 5, 6], 4, 4,
		{1: {"skill": "active"}})
	assert_eq(r["ok"], true, "A13 resolve with skill")
	if not r["ok"]:
		return true
	var st2 := s.get_public_state()
	# 回合3结算后进入回合4：0 + 回合开始1 = 1（若击杀则再+1，此处目标槽4肉盾不易死）
	assert_eq(st2["teams"]["R"][0]["energy"] <= 2, true, "A13 skill cost deducted")
	var cost_event := false
	for e: Dictionary in r["events"]:
		if e["event"] == &"ENERGY" and e.get("reason", "") == "skill_cost":
			cost_event = true
	assert_eq(cost_event, true, "A13 ENERGY skill_cost event")
	return true

func test_skill_heal_ally() -> bool:
	var s := start(99)
	# L 集中打 R 槽3（tank 1400hp），两轮后受伤未死；R 分散输出避免过早击杀
	for round_i in range(2):
		play_round(s, [1, 2, 3, 4, 5, 6], [6, 5, 4, 3, 2, 1], 1, 3)
	var st := s.get_public_state()
	var hp_before: int = st["teams"]["R"][2]["hp"]
	assert_eq(hp_before < st["teams"]["R"][2]["hp_max"], true, "heal target damaged first")
	assert_eq(hp_before > 0, true, "heal target alive")
	# healer（槽5）die6 vs 友方 R槽3 die3 → M_d=2.0，heal 300×2=600
	var r: Dictionary = play_round(s, [1, 2, 3, 4, 6, 5], [3, 1, 2, 4, 5, 6], 1, 3,
		{5: {"skill": "active", "target": 3}})
	assert_eq(r["ok"], true, "heal resolve ok")
	if not r["ok"]:
		return true
	var heal_event := false
	for e: Dictionary in r["events"]:
		# HEAL 事件：actor=槽5（healer），target=槽3
		if e["event"] == &"HEAL" and e.get("slot", 0) == 5 and e.get("target_slot", 0) == 3:
			heal_event = true
			assert_eq(e["amount"] > 0, true, "heal amount positive")
	assert_eq(heal_event, true, "HEAL event on ally")
	return true

func test_skill_shield_absorbs() -> bool:
	var s := start(55)
	# 回合3 tank（R槽3）能量3 放护盾给 R 槽1（die 对比 6>1 → 250×2=500）
	for round_i in range(2):
		play_round(s, [1, 2, 3, 4, 5, 6], [1, 2, 3, 4, 5, 6], 4, 4)
	var r: Dictionary = play_round(s, [1, 2, 6, 4, 5, 3], [1, 2, 3, 4, 5, 6], 4, 4,
		{3: {"skill": "active", "target": 1}})
	assert_eq(r["ok"], true, "shield resolve ok")
	if not r["ok"]:
		return true
	var shield_event := false
	for e: Dictionary in r["events"]:
		# SHIELD 事件：actor=槽3（tank），target=槽1
		if e["event"] == &"SHIELD" and e.get("slot", 0) == 3 and e.get("target_slot", 0) == 1:
			shield_event = true
			assert_eq(e["amount"] > 0, true, "shield amount positive")
	assert_eq(shield_event, true, "SHIELD event on ally")
	var st := s.get_public_state()
	assert_eq(st["teams"]["R"][0]["shield"] > 0, true, "shield persisted in state")
	return true

func test_clash_voids_skill() -> bool:
	var s := start(31)
	# 前两轮 R 打 L槽1（不集火 L槽4），保证 L槽4 存活以构造同点
	for round_i in range(2):
		play_round(s, [1, 2, 3, 4, 5, 6], [1, 2, 3, 4, 5, 6], 1, 4)
	# 同队骰子唯一 → 友方目标不可能同点；用主动技能对敌同点：
	# vanguard（R槽6）die4 vs L槽4 die4 → CLASH，技能效果无效。
	# 第3轮其余 R 槽位默认打 L槽1，仅 R槽6 指定打 L槽4，避免提前击杀靶子。
	var r: Dictionary = play_round(s, [1, 2, 3, 5, 6, 4], [1, 2, 3, 4, 5, 6], 1, 4,
		{6: {"skill": "active", "target": 4}})
	assert_eq(r["ok"], true, "debuff resolve ok")
	if not r["ok"]:
		return true
	var clash_on_skill := false
	var debuff_applied := false
	for e: Dictionary in r["events"]:
		if e["event"] == &"CLASH" and e.get("side", "") == "R" and e.get("slot", 0) == 6:
			clash_on_skill = true
		if e["event"] == &"DEBUFF" and e.get("slot", 0) == 6:
			debuff_applied = true
	assert_eq(clash_on_skill, true, "Q4 clash voids skill effect")
	assert_eq(debuff_applied, false, "Q4 no DEBUFF after clash")
	return true

func test_victory_and_event_stream() -> bool:
	var s := start(2026)
	var ended := false
	for round_i in range(30):
		var r: Dictionary = play_round(s, [6, 5, 4, 3, 2, 1], [1, 2, 3, 4, 5, 6])
		assert_eq(r["ok"], true, "battle resolve ok")
		if not r["ok"]:
			return true
		var st := s.get_public_state()
		if st["phase"] == "end":
			ended = true
			assert_eq(["R", "L", "DRAW"].has(st["winner"]), true, "winner valid")
			var end_event := false
			for e: Dictionary in r["events"]:
				if e["event"] == &"BATTLE_END":
					end_event = true
			assert_eq(end_event, true, "BATTLE_END event")
			break
	assert_eq(ended, true, "battle ends within 30 rounds")
	# 结束后不能再提交
	assert_eq(s.submit_plan("R", make_plan([1, 2, 3, 4, 5, 6], all_targets(1)))["ok"], false, "no submit after end")
	return true

func test_seed_reproducible_full_battle() -> bool:
	var logs: Array = []
	for run in range(2):
		var s := start(8888)
		var all_events: Array = []
		for round_i in range(30):
			var r: Dictionary = play_round(s, [6, 5, 4, 3, 2, 1], [1, 2, 3, 4, 5, 6])
			assert_eq(r["ok"], true, "repro resolve ok")
			if not r["ok"]:
				return true
			all_events.append_array(r["events"])
			if s.get_public_state()["phase"] == "end":
				break
		logs.append(all_events)
	assert_eq(logs[0], logs[1], "T3 identical event streams with same seed")
	return true
