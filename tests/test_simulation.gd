# res://tests/test_simulation.gd
# 运行：godot --headless --path . --script res://tests/test_simulation.gd
# M2-2：1000 场无头模拟（A15：无异常、无死循环、无非法状态）。
# 主基准：stage_01 AI 自对弈 1000 场，双方同一启发式 AI，exhaustive 完整枚举 720 排列。
# 对照：coordinate（坐标下降）1000 场；镜像阵容 200 场供 Q2 先手差参考。
# 统计：R/L/DRAW 胜率、平均回合数、异常数、非法方案数。
extends SceneTree

const BATTLES := 1000
const BASE_SEED := 20261223
const MIRROR_BATTLES := 200

var passed := 0
var failed := 0
var svc: BattleService
var _skills_cache := {}

func _initialize() -> void:
	svc = BattleService.new()
	for sk: Dictionary in DataRepository.load_table("skills")["skills"]:
		_skills_cache[sk["id"]] = sk
	for t: String in [
		"test_simulation_preconditions",
		"test_1000_ai_selfplay_exhaustive",
		"test_1000_ai_selfplay_coordinate",
		"test_mirror_lineup_first_mover",
		"test_seed_reproducible_battle",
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

func new_ai(mode: String) -> AIController:
	var cfg := RulesConfig.load_from()
	cfg["ai"] = DataRepository.load_table("ai")["heuristic"]
	cfg["ai"]["search_mode"] = mode
	return AIController.new(cfg)

func test_simulation_preconditions() -> bool:
	var rng := SeededRng.new(BASE_SEED)
	assert_eq(rng.next_int(1, 6) >= 1, true, "rng lower bound")
	assert_eq(BattleState.new() is RefCounted, true, "BattleState instantiable")
	var r: Dictionary = svc.start_stage("stage_01", BASE_SEED)
	assert_eq(r["ok"], true, "stage_01 可开局")
	return true

## 镜像对局：敌方使用与玩家完全相同的 6 英雄阵容、难度乘数 1.0，
## 用于隔离「阵容强度差」，单独观察 GDD Q2 行动顺序（R1→L1→R2…）的先手影响。
## 走公开门面 BattleSession（不触碰 BattleState），仅供模拟统计。
func start_mirror(seed_val: int) -> BattleSession:
	var heroes: Array = DataRepository.load_table("heroes")["heroes"]
	var skills := {}
	for sk: Dictionary in DataRepository.load_table("skills")["skills"]:
		skills[sk["id"]] = sk
	return BattleSession.new(RulesConfig.load_from(), skills, "stage_01",
		heroes, heroes.duplicate(true), {"hp_mult": 1.0, "atk_mult": 1.0}, seed_val)

## 跑一场，返回统计与违规明细。mode: coordinate / exhaustive；mirror=true 用镜像阵容。
func run_battle(seed_val: int, mode: String, mirror: bool = false) -> Dictionary:
	var out := {"ok": true, "winner": "", "rounds": 0, "illegal": 0, "errors": []}
	var s: BattleSession
	if mirror:
		s = start_mirror(seed_val)
	else:
		var r: Dictionary = svc.start_stage("stage_01", seed_val)
		if not r["ok"]:
			out["ok"] = false
			out["errors"].append("start_stage 失败")
			return out
		s = r["session"]
	var ai := new_ai(mode)
	var rng_r := SeededRng.new(seed_val * 2 + 1)
	var rng_l := SeededRng.new(seed_val * 2 + 2)
	var max_rounds: int = int(RulesConfig.load_from()["battle"]["max_rounds"])
	var rounds := 0
	while true:
		var st := s.get_public_state()
		if st["phase"] == "end":
			break
		rounds += 1
		if rounds > max_rounds:
			out["ok"] = false
			out["errors"].append("超过 %d 回合未终局（死循环）" % max_rounds)
			break
		var plans := {}
		for side: String in ["R", "L"]:
			var rng := rng_r if side == "R" else rng_l
			var plan: Dictionary = ai.make_plan(st, side, rng)
			var illegal := count_illegal(st, side, plan)
			out["illegal"] += illegal
			if illegal > 0:
				out["ok"] = false
				out["errors"].append("r%d %s 非法方案 %d 项" % [rounds, side, illegal])
			plans[side] = plan
		for side: String in ["R", "L"]:
			var sub := s.submit_plan(side, plans[side])
			if not sub["ok"]:
				out["ok"] = false
				out["errors"].append("r%d %s 门面拒绝: %s" % [rounds, side, str(sub["errors"])])
		if not out["ok"]:
			break
		var res := s.lock_and_resolve()
		if not res["ok"]:
			out["ok"] = false
			out["errors"].append("r%d 结算失败" % rounds)
			break
		# 状态不变量：HP/能量/护盾不越界
		var after := s.get_public_state()
		var viol := count_state_violations(after)
		if viol > 0:
			out["ok"] = false
			out["errors"].append("r%d 状态越界 %d 项" % [rounds, viol])
			break
	var fin := s.get_public_state()
	out["winner"] = fin["winner"]
	out["rounds"] = rounds
	if fin["phase"] != "end":
		out["ok"] = false
		out["errors"].append("未进入 end 阶段")
	elif not ["R", "L", "DRAW"].has(fin["winner"]):
		out["ok"] = false
		out["errors"].append("胜者非法: %s" % fin["winner"])
	return out

## 返回方案中的非法项数（A14 + 目标/能量），0 表示完全合法。
func count_illegal(st: Dictionary, side: String, plan: Dictionary) -> int:
	var bad := 0
	var actions: Dictionary = plan.get("actions", {})
	var enemy := "L" if side == "R" else "R"
	var pool := {}
	for d in RulesConfig.load_from()["dice"]["pool"]:
		pool[int(d)] = true
	var skills := _skills_cache
	var seen := {}
	var alive := 0
	for u: Dictionary in st["teams"][side]:
		if u["hp"] > 0:
			alive += 1
		elif actions.has(u["slot"]):
			bad += 1  # 死亡英雄不得有行动
	if actions.size() != alive:
		bad += 1
	for slot: int in actions:
		var a: Dictionary = actions[slot]
		var u: Dictionary = st["teams"][side][slot - 1]
		var die: int = int(a["die"])
		if not pool.has(die) or seen.has(die):
			bad += 1
		seen[die] = true
		if not ["basic", "active"].has(a["skill"]):
			bad += 1
			continue
		var skill_id: String = u["basicSkillId"] if a["skill"] == "basic" else u["skillId"]
		var skill: Dictionary = skills[skill_id]
		if a["skill"] == "active" and int(u["energy"]) < int(skill["energyCost"]):
			bad += 1
		var t_side := enemy if skill["targetSide"] == "enemy" else side
		var t_slot: int = int(a["target"])
		if t_slot < 1 or t_slot > 6 or st["teams"][t_side][t_slot - 1]["hp"] <= 0:
			bad += 1
	# 全员存活时 1~6 必须各用一次
	if alive == pool.size():
		for d: int in pool:
			if not seen.has(d):
				bad += 1
	return bad

## HP/能量/护盾越界项数。
func count_state_violations(st: Dictionary) -> int:
	var bad := 0
	for side: String in ["R", "L"]:
		for u: Dictionary in st["teams"][side]:
			if u["hp"] < 0 or u["hp"] > u["hp_max"]:
				bad += 1
			if u["energy"] < 0 or u["energy"] > u["energyMax"]:
				bad += 1
			if u["shield"] < 0:
				bad += 1
	return bad

## 批量跑并打印统计，返回汇总。
func run_batch(count: int, mode: String, mirror: bool, title: String) -> Dictionary:
	var wins := {"R": 0, "L": 0, "DRAW": 0}
	var total_rounds := 0
	var anomalies := 0
	var illegal_total := 0
	var first_errors: Array = []
	var t0 := Time.get_ticks_msec()
	for i in range(count):
		var res := run_battle(BASE_SEED + i, mode, mirror)
		illegal_total += int(res["illegal"])
		if not res["ok"]:
			anomalies += 1
			if first_errors.size() < 5:
				first_errors.append("seed=%d %s" % [BASE_SEED + i, str(res["errors"])])
		if wins.has(res["winner"]):
			wins[res["winner"]] += 1
		total_rounds += int(res["rounds"])
	var elapsed := Time.get_ticks_msec() - t0
	print("=== %s ===" % title)
	print("场次: %d  异常数: %d  非法方案数: %d" % [count, anomalies, illegal_total])
	print("R 胜: %d (%.1f%%)  L 胜: %d (%.1f%%)  平局: %d (%.1f%%)" % [
		wins["R"], 100.0 * wins["R"] / count,
		wins["L"], 100.0 * wins["L"] / count,
		wins["DRAW"], 100.0 * wins["DRAW"] / count])
	print("平均回合数: %.2f  总耗时: %d ms  单场均耗时: %.1f ms" % [
		float(total_rounds) / count, elapsed, float(elapsed) / count])
	if not first_errors.is_empty():
		print("首批异常: %s" % str(first_errors))
	return {"wins": wins, "rounds": total_rounds, "anomalies": anomalies,
		"illegal": illegal_total, "elapsed": elapsed, "count": count}

func test_1000_ai_selfplay_exhaustive() -> bool:
	## A15 主基准：完整枚举 720 种骰子排列，1000 场 stage_01 AI 自对弈。
	var s := run_batch(BATTLES, "exhaustive", false,
		"A15 1000 场 AI 自对弈（stage_01, exhaustive 完整 720 排列）")
	assert_eq(s["anomalies"], 0, "A15 异常数 = 0")
	assert_eq(s["illegal"], 0, "A14/A15 非法方案数 = 0")
	assert_eq(s["wins"]["R"] + s["wins"]["L"] + s["wins"]["DRAW"], BATTLES, "每场都有合法终局")
	assert_eq(s["rounds"] > 0, true, "确实进行了回合")
	return true

func test_1000_ai_selfplay_coordinate() -> bool:
	## 对照：坐标下降模式同样 1000 场，验证默认模式的合法性与稳定性。
	var s := run_batch(BATTLES, "coordinate", false,
		"对照 1000 场 AI 自对弈（stage_01, coordinate 坐标下降）")
	assert_eq(s["anomalies"], 0, "coordinate 异常数 = 0")
	assert_eq(s["illegal"], 0, "coordinate 非法方案数 = 0")
	assert_eq(s["wins"]["R"] + s["wins"]["L"] + s["wins"]["DRAW"], BATTLES, "每场都有合法终局")
	return true

func test_mirror_lineup_first_mover() -> bool:
	## 镜像阵容（双方同 6 英雄、同难度）：隔离阵容强度差，观察 Q2 行动顺序先手影响。
	## 仅统计与合法性断言，不对胜率平衡设阈值（平衡属后续调数值范畴）。
	var s := run_batch(MIRROR_BATTLES, "exhaustive", true,
		"镜像阵容 %d 场（同 6 英雄，供 GDD Q2 先手差参考）" % MIRROR_BATTLES)
	assert_eq(s["anomalies"], 0, "镜像异常数 = 0")
	assert_eq(s["illegal"], 0, "镜像非法方案数 = 0")
	assert_eq(s["wins"]["R"] + s["wins"]["L"] + s["wins"]["DRAW"], MIRROR_BATTLES, "镜像每场有终局")
	print("Q2 参考：R 先手胜率 %.1f%%，L 后手胜率 %.1f%%（镜像同阵容）" % [
		100.0 * s["wins"]["R"] / MIRROR_BATTLES, 100.0 * s["wins"]["L"] / MIRROR_BATTLES])
	return true

func test_seed_reproducible_battle() -> bool:
	## 同种子整场结果必须逐字段一致（T3）。
	for mode: String in ["coordinate", "exhaustive"]:
		var a := run_battle(BASE_SEED + 7, mode)
		var b := run_battle(BASE_SEED + 7, mode)
		assert_eq(a["winner"], b["winner"], "%s 同种子胜者一致" % mode)
		assert_eq(a["rounds"], b["rounds"], "%s 同种子回合数一致" % mode)
		assert_eq(a["illegal"], b["illegal"], "%s 同种子非法数一致" % mode)
	return true
