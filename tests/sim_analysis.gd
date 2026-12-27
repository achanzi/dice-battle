# res://tests/sim_analysis.gd
# 运行：godot --headless --path . --script res://tests/sim_analysis.gd -- --n 1000 --out build/sim_analysis_<tag>.json
# M4-1：平衡诊断分析（非门禁测试；既有门禁仍是 tests/test_simulation.gd 等 13 个脚本）。
# 三类模式严格分开统计，绝不混为一谈：
#   ai_exhaustive  双方同一启发式 AI，exhaustive 完整枚举 720 排列（最优基准）
#   ai_coordinate  双方同一启发式 AI，coordinate 坐标下降（线上「参谋」实际使用的默认模式）
#   random_legal   双方随机合法方案（随机骰子排列 + 随机技能/目标；下界基准，不代表 AI 强度）
# 覆盖 stage_01/02/03 + 镜像阵容（同 6 英雄、难度 1.0，供 Q2 先手差参考）。
# 统计：R/L/DRAW、平均回合、30 回合上限触发率、上限原因分解（存活/HP%/真平局）、
#   技能使用率（提交口径与生效口径分开）、职位战绩（出手/伤害/击杀/存活）、CLASH/MISS/CRIT/RETARGET 率。
# 固定种子（BASE_SEED+i）可复现（T3）；只读公开门面，不改任何规则代码。
extends SceneTree

const BASE_SEED := 20261223
const DEFAULT_N := 1000
const STAGES := ["stage_01", "stage_02", "stage_03"]

var svc: BattleService
var _skills := {}
var _roles_by_id := {}
var _n := DEFAULT_N
var _out := "build/sim_analysis.json"
var _cells_filter: Array = []   # M4-2a：--cells=ai_coordinate|stage_03,ai_exhaustive|mirror 只跑指定格（快速迭代）
var _ai_file := ""              # M4-2a：--ai-file=<path> 用外部 ai 表做同 n 对照实验（不改 data/ai_config.json）
var _max_rounds := 30
var _agg := {}

func _initialize() -> void:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--n="):
			_n = int(a.substr(4))
		elif a.begins_with("--out="):
			_out = a.substr(6)
		elif a.begins_with("--cells="):
			for k: String in a.substr(8).split(","):
				if k.strip_edges() != "":
					_cells_filter.append(k.strip_edges())
		elif a.begins_with("--ai-file="):
			_ai_file = a.substr(10)
	svc = BattleService.new()
	for sk: Dictionary in DataRepository.load_table("skills")["skills"]:
		_skills[sk["id"]] = sk
	for h: Dictionary in DataRepository.load_table("heroes")["heroes"]:
		_roles_by_id[h["id"]] = h["role"]
	for e: Dictionary in DataRepository.load_table("enemies")["enemies"]:
		_roles_by_id[e["id"]] = e["role"]
	_max_rounds = int(RulesConfig.load_from()["battle"]["max_rounds"])
	var t0 := Time.get_ticks_msec()
	print("=== M4-1 平衡诊断分析  n=%d/格  base_seed=%d ===" % [_n, BASE_SEED])
	for mode: String in ["ai_exhaustive", "ai_coordinate", "random_legal"]:
		for stage: String in STAGES:
			if _cells_filter.is_empty() or _cells_filter.has("%s|%s" % [mode, stage]):
				_run_cell(mode, stage, false)
	if _cells_filter.is_empty() or _cells_filter.has("ai_exhaustive|mirror"):
		_run_cell("ai_exhaustive", "mirror", true)
	var elapsed := Time.get_ticks_msec() - t0
	var report := {
		"version": "m4-1-v1", "n": _n, "base_seed": BASE_SEED,
		"max_rounds": _max_rounds, "elapsed_ms": elapsed,
		"balance": DataRepository.load_table("balance"),
		"ai": _ai_table(),
		"cells": _agg,
	}
	var dir := _out.get_base_dir()
	if dir != "" and not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var f := FileAccess.open(_out, FileAccess.WRITE)
	if f == null:
		push_error("cannot write %s" % _out)
		quit(1)
		return
	f.store_string(JSON.stringify(report, "\t"))
	f.close()
	print("JSON 报告: %s  总耗时 %d ms" % [_out, elapsed])
	# 分析脚本自身的健康断言：0 异常、0 非法、每格场次齐全
	var bad := 0
	for key: String in _agg:
		var c: Dictionary = _agg[key]
		if int(c["anomalies"]) != 0 or int(c["illegal"]) != 0 or int(c["battles"]) != _n:
			bad += 1
			push_error("FAIL cell %s anomalies=%d illegal=%d battles=%d" % [key, c["anomalies"], c["illegal"], c["battles"]])
	print("Results: %d cells ok, %d bad" % [_agg.size() - bad, bad])
	quit(1 if bad > 0 else 0)

func _new_ai(mode: String) -> AIController:
	var cfg := RulesConfig.load_from()
	cfg["ai"] = _ai_table()["heuristic"]
	cfg["ai"]["search_mode"] = mode
	return AIController.new(cfg)

## 默认读 data/ai_config.json；--ai-file 时用外部表做同 n 对照（仅诊断，不改工程数据）。
func _ai_table() -> Dictionary:
	if _ai_file == "":
		return DataRepository.load_table("ai")
	var f := FileAccess.open(_ai_file, FileAccess.READ)
	if f == null:
		push_error("cannot open ai-file %s" % _ai_file)
		return DataRepository.load_table("ai")
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("ai-file not a JSON object: %s" % _ai_file)
		return DataRepository.load_table("ai")
	return parsed

func _start(stage: String, seed_val: int, mirror: bool) -> BattleSession:
	if mirror:
		var heroes: Array = DataRepository.load_table("heroes")["heroes"]
		return BattleSession.new(RulesConfig.load_from(), _skills, "stage_01",
			heroes, heroes.duplicate(true), {"hp_mult": 1.0, "atk_mult": 1.0}, seed_val)
	var r: Dictionary = svc.start_stage(stage, seed_val)
	return r["session"] if r["ok"] else null

## 随机合法方案：骰子 Fisher–Yates 随机排列；每英雄在合法候选（技能能量足够）中均匀随机。
func _random_plan(st: Dictionary, side: String, rng: SeededRng) -> Dictionary:
	var enemy := "L" if side == "R" else "R"
	var alive: Array = []
	var ally_t: Array = []
	var enemy_t: Array = []
	for u: Dictionary in st["teams"][side]:
		if u["hp"] > 0:
			alive.append(u)
			ally_t.append(int(u["slot"]))
	for u: Dictionary in st["teams"][enemy]:
		if u["hp"] > 0:
			enemy_t.append(int(u["slot"]))
	var dice: Array = [1, 2, 3, 4, 5, 6]
	for i in range(dice.size() - 1, 0, -1):
		var j: int = rng.next_int(0, i)
		var tmp: int = dice[i]
		dice[i] = dice[j]
		dice[j] = tmp
	var actions := {}
	for i in range(alive.size()):
		var u: Dictionary = alive[i]
		var skill: Dictionary = _skills[u["skillId"]]
		var kind := "basic"
		if int(u["energy"]) >= int(skill["energyCost"]) and rng.next_int(0, 1) == 1:
			kind = "active"
		var s: Dictionary = _skills[u["basicSkillId"]] if kind == "basic" else skill
		var targets: Array = enemy_t if s["targetSide"] == "enemy" else ally_t
		actions[int(u["slot"])] = {"die": dice[i], "skill": kind,
			"target": targets[rng.next_int(0, targets.size() - 1)]}
	return {"actions": actions}

func _run_cell(mode: String, stage: String, mirror: bool) -> void:
	var key := "%s|%s" % [mode, stage]
	var c := {
		"battles": 0, "wins": {"R": 0, "L": 0, "DRAW": 0},
		"rounds_sum": 0, "cap_hits": 0, "cap_by_alive": 0, "cap_by_hp": 0, "cap_true_draw": 0,
		"anomalies": 0, "illegal": 0, "errors": [],
		"skill_sub": {}, "skill_eff": {},
		"events": {"CLASH": 0, "MISS": 0, "CRIT": 0, "RETARGET": 0, "KILL": 0, "DAMAGE_ACTIONS": 0},
		"roles": {},
	}
	var ai: AIController = null
	if mode != "random_legal":
		ai = _new_ai("exhaustive" if mode == "ai_exhaustive" else "coordinate")
	var t0 := Time.get_ticks_msec()
	for i in range(_n):
		var seed_val: int = BASE_SEED + i
		var s := _start(stage, seed_val, mirror)
		if s == null:
			c["anomalies"] += 1
			continue
		var rng_r := SeededRng.new(seed_val * 2 + 1)
		var rng_l := SeededRng.new(seed_val * 2 + 2)
		var ok := true
		var rounds := 0
		while true:
			var st := s.get_public_state()
			if st["phase"] == "end":
				break
			rounds += 1
			if rounds > _max_rounds:
				ok = false
				break
			var plans := {}
			for side: String in ["R", "L"]:
				var rng := rng_r if side == "R" else rng_l
				var plan: Dictionary
				if mode == "random_legal":
					plan = _random_plan(st, side, rng)
				else:
					plan = ai.make_plan(st, side, rng)
				# 提交口径技能计数
				for slot: int in plan["actions"]:
					var a: Dictionary = plan["actions"][slot]
					var u: Dictionary = st["teams"][side][slot - 1]
					var sid: String = u["basicSkillId"] if a["skill"] == "basic" else u["skillId"]
					_bump(c["skill_sub"], sid)
				plans[side] = plan
			for side: String in ["R", "L"]:
				var sub := s.submit_plan(side, plans[side])
				if not sub["ok"]:
					ok = false
					c["illegal"] += 1
					if c["errors"].size() < 3:
						c["errors"].append("seed=%d r%d %s 拒绝: %s" % [seed_val, rounds, side, str(sub["errors"])])
			if not ok:
				break
			var res := s.lock_and_resolve()
			if not res["ok"]:
				ok = false
				break
			_accum_events(c, res["events"])
		var fin := s.get_public_state()
		if not ok or fin["phase"] != "end" or not ["R", "L", "DRAW"].has(fin["winner"]):
			c["anomalies"] += 1
			if c["errors"].size() < 3:
				c["errors"].append("seed=%d 异常终局 phase=%s winner=%s" % [seed_val, fin["phase"], fin["winner"]])
			continue
		c["battles"] += 1
		c["wins"][fin["winner"]] += 1
		c["rounds_sum"] += rounds
		if rounds >= _max_rounds:
			c["cap_hits"] += 1
			_cap_reason(c, fin)
		_role_survival(c, fin)
	c["elapsed_ms"] = Time.get_ticks_msec() - t0
	c["avg_rounds"] = float(c["rounds_sum"]) / maxi(int(c["battles"]), 1)
	c["cap_rate"] = float(c["cap_hits"]) / maxi(int(c["battles"]), 1)
	_agg[key] = c
	_print_cell(key, c)

func _bump(d: Dictionary, k: String) -> void:
	d[k] = int(d.get(k, 0)) + 1

func _role(c: Dictionary, side: String, role: String) -> Dictionary:
	var k := "%s|%s" % [side, role]
	if not c["roles"].has(k):
		c["roles"][k] = {"actions": 0, "damage_dealt": 0, "kills": 0, "survived": 0, "unit_battles": 0}
	return c["roles"][k]

func _accum_events(c: Dictionary, events: Array) -> void:
	for ev: Dictionary in events:
		var t := String(ev.get("event", ""))
		var side: String = ev.get("side", "")
		if t == "ACTION":
			_bump(c["skill_eff"], ev["skill_id"])
			c["events"]["DAMAGE_ACTIONS"] += 1
			var actor_role: String = _roles_by_id.get(ev.get("actor_id", ""), "?")
			var r := _role(c, side, actor_role)
			r["actions"] += 1
			# 实际扣血口径 = 伤害 - 双盾吸收（护盾吸收不算职位输出）
			r["damage_dealt"] += int(ev.get("damage", 0)) - int(ev.get("absorbed", 0)) - int(ev.get("absorbed_true", 0))
			if int(ev.get("hp_before", 1)) > 0 and int(ev.get("hp_after", 1)) == 0:
				r["kills"] += 1
		elif t in ["HEAL", "SHIELD", "BUFF", "DEBUFF"]:
			_bump(c["skill_eff"], ev["skill_id"])
			var actor_role2: String = _roles_by_id.get(ev.get("actor_id", ""), "?")
			_role(c, side, actor_role2)["actions"] += 1
		elif t in ["CLASH", "MISS", "CRIT", "RETARGET", "KILL"]:
			c["events"][t] += 1

func _cap_reason(c: Dictionary, fin: Dictionary) -> void:
	var ra := 0
	var la := 0
	var rc := 0.0
	var lc := 0.0
	var rm := 0.0
	var lm := 0.0
	for u: Dictionary in fin["teams"]["R"]:
		if u["hp"] > 0:
			ra += 1
		rc += u["hp"]
		rm += u["hp_max"]
	for u: Dictionary in fin["teams"]["L"]:
		if u["hp"] > 0:
			la += 1
		lc += u["hp"]
		lm += u["hp_max"]
	if ra != la:
		c["cap_by_alive"] += 1
	elif not is_equal_approx(rc / rm, lc / lm):
		c["cap_by_hp"] += 1
	else:
		c["cap_true_draw"] += 1

func _role_survival(c: Dictionary, fin: Dictionary) -> void:
	for side: String in ["R", "L"]:
		for u: Dictionary in fin["teams"][side]:
			var r := _role(c, side, u["role"])
			r["unit_battles"] += 1
			if u["hp"] > 0:
				r["survived"] += 1

func _print_cell(key: String, c: Dictionary) -> void:
	var n: int = maxi(int(c["battles"]), 1)
	print("--- %s ---" % key)
	print("  R %.1f%%  L %.1f%%  DRAW %.1f%%  平均回合 %.2f  上限触发 %.1f%% (存活%d/HP%d/真平%d)  异常%d 非法%d  %dms" % [
		100.0 * c["wins"]["R"] / n, 100.0 * c["wins"]["L"] / n, 100.0 * c["wins"]["DRAW"] / n,
		c["avg_rounds"], 100.0 * c["cap_rate"],
		c["cap_by_alive"], c["cap_by_hp"], c["cap_true_draw"],
		c["anomalies"], c["illegal"], c["elapsed_ms"]])
