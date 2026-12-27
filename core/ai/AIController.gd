extends RefCounted
class_name AIController

## M2-2：启发式 AI。纯逻辑（T1：不继承 Node、不访问场景树），只读公开快照，
## 内部自行克隆评分，绝不修改传入快照或真实战斗状态；不直接触碰 BattleState。
## 权重与搜索参数全部来自 data/ai_config.json（T2）；随机只走注入的 SeededRng（T3）。
##
## 评分模型（可分离期望效用）：
##   每名英雄独立行动，对手单枚骰子的边缘分布为骰池均匀分布，故
##   EV(英雄, 技能, 目标, 己方骰点 d) = Σ_t P(t) · 收益(d, t)。
##   由于点数倍率只有「大于 / 小于 / 同点」三种，收益只有两个伤害分支，
##   上式化简为 ((#{t<d})·V_less + (#{t>d})·V_greater) / n − 同点/未命中惩罚。
##   于是整回合只需预计算一张 [槽位][骰点] 收益矩阵，枚举 720 种排列即查表求和。
##
## 搜索模式（CFG.ai.search_mode）：
##   coordinate  坐标下降：随机初始排列 + 两两交换改进，默认，评估数 << 720。
##   exhaustive  完整枚举全部 P(6,k) 种排列（6 人存活时 720），全局最优基准。
##   两者优化同一目标函数，故 exhaustive 得分必然 >= coordinate。

## 供 DamageCalculator 注入的确定性随机源：按序返回预设 roll，用尽后回落 1.0。
class FixedRolls extends RefCounted:
	var _values: Array = []
	var _index: int = 0
	func _init(values: Array) -> void:
		_values = values
	func roll() -> float:
		if _index >= _values.size():
			return 1.0
		var v: float = _values[_index]
		_index += 1
		return v

var config: Dictionary = {}
var last_stats: Dictionary = {}

var _calc: DamageCalculator
var _counter: RoleCounter
var _ai: Dictionary = {}
var _w: Dictionary = {}
var _pool: Array = []

func _init(rules_config: Dictionary = {}) -> void:
	config = rules_config
	_calc = DamageCalculator.new(config)
	_counter = RoleCounter.new(config)
	# 未显式注入 AI 配置时从 JSON 读取，保证权重单一来源（T2，不硬编码）
	_ai = config.get("ai", {})
	if _ai.is_empty():
		_ai = DataRepository.load_table("ai").get("heuristic", {})
	_w = _ai.get("weights", {})
	# JSON 解析出的数字是 float，统一归一化为 int 骰点
	_pool = []
	for d in config.get("dice", {}).get("pool", [1, 2, 3, 4, 5, 6]):
		_pool.append(int(d))
	_pool.sort()

## 生成己方完整方案：{actions: {slot: {die, skill, target}}}。
## state 必须是 BattleSession.get_public_state() 的快照（回合开始、能量 +1 之后）。
## 只读 state；rng 需提供 next_int(from,to)（SeededRng）。
func make_plan(state: Dictionary, side: String, rng: Object) -> Dictionary:
	var work: Dictionary = state.duplicate(true)  # 评分只在克隆上进行
	var slots: Array = _alive_slots(work, side)
	last_stats = {"mode": String(_ai.get("search_mode", "coordinate")),
		"permutations_evaluated": 0, "sweeps": 0, "score": 0.0}
	if slots.is_empty():
		return {"actions": {}}
	var ev: Dictionary = _build_ev(work, side)
	var best: Dictionary = _best_choices(ev, slots)
	var search: Dictionary = _search(best, slots, rng)
	last_stats["permutations_evaluated"] = search["evaluated"]
	last_stats["sweeps"] = search["sweeps"]
	last_stats["score"] = search["score"]
	var actions := {}
	for i in range(slots.size()):
		var slot: int = slots[i]
		var die: int = search["assign"][i]
		var choice: Dictionary = best[slot][die]
		actions[slot] = {"die": die, "skill": choice["skill"], "target": choice["target"]}
	return {"actions": actions}

## 按同一评分函数为一个既有方案打分（供比较/测试）。只读，不修改 state。
func score_plan(state: Dictionary, side: String, plan: Dictionary) -> float:
	var work: Dictionary = state.duplicate(true)
	var ev: Dictionary = _build_ev(work, side)
	var total := 0.0
	var actions: Dictionary = plan.get("actions", {})
	for slot: int in actions:
		var a: Dictionary = actions[slot]
		var kind: String = a["skill"]
		var target: int = int(a["target"])
		var die: int = int(a["die"])
		if ev.has(slot) and ev[slot].has(kind) and ev[slot][kind].has(target):
			total += float(ev[slot][kind][target][die])
	return total

func _alive_slots(st: Dictionary, side: String) -> Array:
	var slots: Array = []
	for u: Dictionary in st["teams"][side]:
		if u["hp"] > 0:
			slots.append(int(u["slot"]))
	return slots

func _opposite(side: String) -> String:
	return "L" if side == "R" else "R"

## 预计算 ev[slot][kind][target_slot][die] = 期望收益。
func _build_ev(st: Dictionary, side: String) -> Dictionary:
	var enemy_side := _opposite(side)
	var skills: Dictionary = _skills_by_id()
	var ev := {}
	for u: Dictionary in st["teams"][side]:
		if u["hp"] <= 0:
			continue
		var slot: int = int(u["slot"])
		ev[slot] = {}
		for kind: String in ["basic", "active"]:
			var skill_id: String = u["basicSkillId"] if kind == "basic" else u["skillId"]
			if not skills.has(skill_id):
				continue
			var skill: Dictionary = skills[skill_id]
			if kind == "active" and int(u["energy"]) < int(skill["energyCost"]):
				continue  # 能量不足的技能不进入候选（A14）
			var t_side := enemy_side if skill["targetSide"] == "enemy" else side
			var per_target := {}
			for t: Dictionary in st["teams"][t_side]:
				if t["hp"] <= 0:
					continue  # 目标必须存活
				var v: Dictionary = _branch_values(u, skill, t, t_side == side)
				var per_die := {}
				for d: int in _pool:
					per_die[d] = _expected_value(d, v)
				per_target[int(t["slot"])] = per_die
			if not per_target.is_empty():
				ev[slot][kind] = per_target
	return ev

## best[slot][die] = {skill, target, value}：该骰点下的最优技能与目标。
## 平局时确定性偏好：先普攻后技能（省能量）、目标槽位小者优先 → 结果可复现。
func _best_choices(ev: Dictionary, slots: Array) -> Dictionary:
	var best := {}
	for slot: int in slots:
		best[slot] = {}
		for d: int in _pool:
			var top := {"skill": "basic", "target": 0, "value": -INF}
			for kind: String in ["basic", "active"]:
				if not ev[slot].has(kind):
					continue
				var targets: Array = ev[slot][kind].keys()
				targets.sort()
				for t: int in targets:
					var value: float = ev[slot][kind][t][d]
					if value > top["value"]:
						top = {"skill": kind, "target": t, "value": value}
			best[slot][d] = top
	return best

## 骰子分配搜索：返回 {assign: Array[int], score, evaluated, sweeps}。
func _search(best: Dictionary, slots: Array, rng: Object) -> Dictionary:
	var mode := String(_ai.get("search_mode", "coordinate"))
	if mode == "exhaustive":
		return _search_exhaustive(best, slots)
	return _search_coordinate(best, slots, rng)

func _assign_score(best: Dictionary, slots: Array, assign: Array) -> float:
	var total := 0.0
	for i in range(slots.size()):
		total += float(best[slots[i]][assign[i]]["value"])
	return total

## 完整枚举 P(n,k) 种排列（6 人存活 = 720）。字典序枚举 + 严格大于 → 确定性。
func _search_exhaustive(best: Dictionary, slots: Array) -> Dictionary:
	var state := {"best_value": -INF, "best_assign": [], "evaluated": 0}
	_permute(best, slots, [], _pool.duplicate(), state)
	return {"assign": state["best_assign"], "score": state["best_value"],
		"evaluated": state["evaluated"], "sweeps": 0}

func _permute(best: Dictionary, slots: Array, prefix: Array, remaining: Array, state: Dictionary) -> void:
	if prefix.size() == slots.size():
		state["evaluated"] += 1
		var score := _assign_score(best, slots, prefix)
		if score > state["best_value"]:
			state["best_value"] = score
			state["best_assign"] = prefix.duplicate()
		return
	var slot: int = slots[prefix.size()]
	for i in range(remaining.size()):
		var die: int = remaining[i]
		var rest: Array = remaining.duplicate()
		rest.remove_at(i)
		prefix.append(die)
		_permute(best, slots, prefix, rest, state)
		prefix.pop_back()

## 坐标下降：随机初始排列 → 两两交换改进，直到无改进或达 max_sweeps。
func _search_coordinate(best: Dictionary, slots: Array, rng: Object) -> Dictionary:
	var assign: Array = _pool.duplicate()
	# Fisher–Yates，随机源注入保证可复现（T3）
	for i in range(assign.size() - 1, 0, -1):
		var j: int = rng.next_int(0, i)
		var tmp: int = assign[i]
		assign[i] = assign[j]
		assign[j] = tmp
	assign = assign.slice(0, slots.size())
	var evaluated := 1
	var score := _assign_score(best, slots, assign)
	var best_assign: Array = assign.duplicate()
	var best_score := score
	var max_sweeps: int = int(_ai.get("max_sweeps", 4))
	var sweeps := 0
	for _s in range(max_sweeps):
		sweeps += 1
		var improved := false
		for i in range(slots.size()):
			for j in range(i + 1, slots.size()):
				var trial: Array = assign.duplicate()
				var tmp: int = trial[i]
				trial[i] = trial[j]
				trial[j] = tmp
				evaluated += 1
				var trial_score := _assign_score(best, slots, trial)
				if trial_score > score:
					assign = trial
					score = trial_score
					improved = true
		if score > best_score:
			best_score = score
			best_assign = assign.duplicate()
		if not improved:
			break
	return {"assign": best_assign, "score": best_score, "evaluated": evaluated, "sweeps": sweeps}

## 计算某 (英雄, 技能, 目标) 的两个点数分支期望收益 V_greater / V_less 及固定惩罚。
func _branch_values(actor: Dictionary, skill: Dictionary, target: Dictionary, is_ally: bool) -> Dictionary:
	var n := float(_pool.size())
	var lo: int = _pool[0]
	var hi: int = _pool[_pool.size() - 1]
	var out := {"v_greater": 0.0, "v_less": 0.0, "penalty": 0.0}
	var cost: int = int(skill["energyCost"])
	out["penalty"] = float(_w.get("energy_spend_penalty", 0.0)) * cost
	if skill["effectType"] == "damage":
		var base := _effective_atk(actor) * float(skill["basePower"])
		var crit_rate: float = float(actor.get("critRate", 0.0))
		# 借用已验证的 DamageCalculator 求分支伤害，保证与真实结算完全一致
		var g_nc: Dictionary = _calc.resolve_damage(base, hi, lo, actor["role"], target["role"],
			skill["damageType"], actor, target, FixedRolls.new([0.0, 1.0]))
		var g_c: Dictionary = _calc.resolve_damage(base, hi, lo, actor["role"], target["role"],
			skill["damageType"], actor, target, FixedRolls.new([0.0, 0.0]))
		var l_nc: Dictionary = _calc.resolve_damage(base, lo, hi, actor["role"], target["role"],
			skill["damageType"], actor, target, FixedRolls.new([0.0, 1.0]))
		var l_c: Dictionary = _calc.resolve_damage(base, lo, hi, actor["role"], target["role"],
			skill["damageType"], actor, target, FixedRolls.new([0.0, 0.0]))
		var p_hit: float = float(g_nc["hit_chance"])
		# D-NUM-02：真伤跳过普通盾，有效承伤池只计真实盾；物理/法术两盾皆计
		var hp_eff: float = float(target["hp"]) + float(target.get("true_shield", 0))
		if not (skill["damageType"] == "true"
				and config.get("damage", {}).get("true_damage_ignores_normal_shield", true)):
			hp_eff += float(target["shield"])
		var threat := _threat(target)
		out["v_greater"] = p_hit * ((1.0 - crit_rate) * _damage_gain(int(g_nc["final_damage"]), hp_eff, threat)
			+ crit_rate * _damage_gain(int(g_c["final_damage"]), hp_eff, threat))
		out["v_less"] = p_hit * ((1.0 - crit_rate) * _damage_gain(int(l_nc["final_damage"]), hp_eff, threat)
			+ crit_rate * _damage_gain(int(l_c["final_damage"]), hp_eff, threat))
		# 同点整个行动无效；未命中亦无效（Q4/Q8）
		var p_clash := _count_equal() / n
		out["penalty"] += float(_w.get("clash_penalty", 0.0)) * p_clash
		out["penalty"] += float(_w.get("miss_penalty", 0.0)) * (1.0 - p_hit) * (1.0 - p_clash)
	else:
		# 非伤害效果：基础效果 × M_d，不判命中/暴击/防御（Q4/Q8）
		var m_greater := _calc.point_multiplier(hi, lo)
		var m_less := _calc.point_multiplier(lo, hi)
		out["v_greater"] = _support_gain(skill, target, m_greater, is_ally)
		out["v_less"] = _support_gain(skill, target, m_less, is_ally)
		out["penalty"] += float(_w.get("clash_penalty", 0.0)) * (_count_equal() / n)
	return out

## EV(d) = ((#{t<d})·V_less + (#{t>d})·V_greater) / n − 固定惩罚
func _expected_value(d: int, v: Dictionary) -> float:
	var less := 0.0
	var greater := 0.0
	for t: int in _pool:
		if t < d:
			less += 1.0
		elif t > d:
			greater += 1.0
	var n := float(_pool.size())
	return (less * float(v["v_less"]) + greater * float(v["v_greater"])) / n - float(v["penalty"])

func _count_equal() -> float:
	return 1.0  # 骰池每个点数各一枚，同点情形恰为 1

## 伤害收益：有效伤害（不超出目标当前 HP+护盾）− 溢出惩罚 + 击杀奖励。
func _damage_gain(damage: int, hp_eff: float, threat: float) -> float:
	var effective := minf(float(damage), hp_eff)
	var overkill := maxf(float(damage) - hp_eff, 0.0)
	var gain: float = float(_w.get("damage", 1.0)) * effective
	gain -= float(_w.get("overkill_penalty", 0.0)) * overkill
	if hp_eff > 0.0 and float(damage) >= hp_eff:
		gain += float(_w.get("kill_bonus", 0.0))
		gain += float(_w.get("kill_target_threat", 0.0)) * threat
	return gain

## 治疗/护盾/增益/减益收益（同点已在 EV 中按概率扣罚）。
func _support_gain(skill: Dictionary, target: Dictionary, m_d: float, is_ally: bool) -> float:
	var hp: float = float(target["hp"])
	var hp_max: float = float(target["hp_max"])
	var hp_ratio := 1.0
	var urgency := 1.0
	if hp_max > 0.0:
		hp_ratio = hp / hp_max
		urgency = lerpf(1.0, float(_w.get("low_hp_ally_urgency", 1.0)), 1.0 - hp_ratio)
	match String(skill["effectType"]):
		"heal":
			# M4-2a 方案A：回复释放条件（血量阈值门槛 + 零收益禁止），不是把权重乘小。
			# 依据成熟回合制的公开做法：阴阳师官方公告（蝴蝶精「友方低于 75% 才治疗」）、
			# 星铁自动战斗「治疗约 60%/护盾约 80% 才放，否则平 A」且「技能不能是 0 收益」。
			# 阈值全部走 ai_config.json（T2），缺省 1.0 = 不设门槛（保持旧行为）。
			if hp_ratio > float(_w.get("heal_hp_threshold", 1.0)):
				return 0.0
			var amount := floorf(float(skill["basePower"]) * m_d)
			var effective := minf(amount, maxf(hp_max - hp, 0.0))
			return float(_w.get("heal", 0.0)) * effective * urgency \
				- float(_w.get("heal_waste_penalty", 0.0)) * (amount - effective)
		"shield":
			# 同上：护盾只在目标血量低于阈值时计入收益（满血给盾 = 0 收益，AI 改普攻）。
			if hp_ratio > float(_w.get("shield_hp_threshold", 1.0)):
				return 0.0
			var amount := floorf(float(skill["basePower"]) * m_d)
			# D-NUM-02：真实盾施加值打折，冗余按对应盾池计
			var existing := float(target["shield"])
			if String(skill.get("shieldType", "normal")) == "true":
				amount = floorf(amount * float(config.get("shield", {}).get("true_shield_power_scale", 0.6)))
				existing = float(target.get("true_shield", 0))
			var useful := minf(amount, hp)
			var redundant := minf(amount, existing)
			return float(_w.get("shield", 0.0)) * useful * urgency \
				- float(_w.get("shield_waste_penalty", 0.0)) * redundant
		"buff", "debuff":
			var magnitude: float = absf(float(skill.get("modPercent", 0.0))) * m_d
			var duration := float(skill.get("duration", 0))
			var weight_key := "buff" if is_ally else "debuff"
			return float(_w.get(weight_key, 0.0)) * magnitude * duration * _effective_atk(target)
	return 0.0

## 目标威胁度：职位权重 × 攻击力规模（用于击杀优先级）。
func _threat(u: Dictionary) -> float:
	var cfg: Dictionary = _ai.get("threat", {})
	var role_weight: float = float(cfg.get("role_weight", {}).get(u["role"], 1.0))
	var atk_scale: float = float(cfg.get("atk_scale", 0.0))
	return role_weight * (1.0 + _effective_atk(u) * atk_scale)

## 与 BattleState.effective_atk 同口径：atk × Π(1 + atk 修正)，下限 0。
func _effective_atk(u: Dictionary) -> float:
	var v: float = float(u["atk"])
	for m: Dictionary in u.get("mods", []):
		if m["stat"] == "atk":
			v *= (1.0 + float(m["mod_percent"]))
	return maxf(v, 0.0)

var _skills_cache: Dictionary = {}

func _skills_by_id() -> Dictionary:
	if _skills_cache.is_empty():
		for s: Dictionary in DataRepository.load_table("skills")["skills"]:
			_skills_cache[s["id"]] = s
	return _skills_cache
