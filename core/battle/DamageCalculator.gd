extends RefCounted
class_name DamageCalculator

## M1-1 纯函数：单次伤害结算（不继承 Node、不访问场景树、无内部随机状态）。
## 顺序（MVP_RULES §2.1）：同点短路 → 点数倍率 → 克制 → 命中/闪避 → 暴击
## → 防御减伤 → floor 取整（GAP-2）。数值全部来自 rules_config（T2）。
## 随机源注入：任何提供 roll() -> float 的对象（SeededRng / ScriptedRng）。
## HP 钳制与扣血属 ActionResolver（M1-2），本函数只输出伤害数值与事件。

var config: Dictionary = {}
var _role_counter: RoleCounter

func _init(rules_config: Dictionary = {}) -> void:
	config = rules_config
	_role_counter = RoleCounter.new(config)

func point_multiplier(actor_die: int, target_die: int) -> float:
	## 同点返回 0.0 表示行动无效（CLASH）。
	if actor_die == target_die:
		return 0.0
	var dmg: Dictionary = config.get("damage", {})
	if actor_die > target_die:
		return dmg.get("point_multiplier_greater", 2.0)
	return dmg.get("point_multiplier_less", 0.5)

func defense_reduction(skill_type: String, defender: Dictionary) -> float:
	## R_def = D/(D+K)；physical 用 pDef，magic 用 mDef，true 无视（Q7/A12）。
	if skill_type == "true":
		return 0.0
	var k: float = config.get("damage", {}).get("defense_k", 100)
	var d: float = 0.0
	if skill_type == "physical":
		d = defender.get("pDef", 0.0)
	elif skill_type == "magic":
		d = defender.get("mDef", 0.0)
	return d / (d + k)

func hit_chance(attacker: Dictionary, defender: Dictionary) -> float:
	## P_hit = clamp(命中 - 闪避, 0, 1)（Q8：仅伤害类调用）。
	return clampf(attacker.get("hitRate", 1.0) - defender.get("dodgeRate", 0.0), 0.0, 1.0)

func resolve_damage(
	base_damage: float,
	actor_die: int, target_die: int,
	attacker_role: String, target_role: String,
	skill_type: String,
	attacker: Dictionary, defender: Dictionary,
	rng: Object) -> Dictionary:
	var result := {
		"clash": false,
		"point_multiplier": 0.0,
		"counter_multiplier": 0.0,
		"hit": false,
		"hit_chance": 0.0,
		"crit": false,
		"crit_multiplier": 1.0,
		"defense_reduction": 0.0,
		"final_damage": 0,
		"events": [],
		"rolls_used": 0,
	}
	# 1. 同点最先短路：不判克制/命中/暴击，不消耗随机数（A1）。
	if actor_die == target_die:
		result["clash"] = true
		result["events"].append("CLASH")
		return result
	# 2. 点数倍率（A2）。
	result["point_multiplier"] = point_multiplier(actor_die, target_die)
	# 3. 职位克制（A3–A6）。
	result["counter_multiplier"] = _role_counter.multiplier(attacker_role, target_role)
	# 4. 命中/闪避（A10）：roll < P_hit 命中；未命中整个行动无效（GAP-5）。
	var p_hit := hit_chance(attacker, defender)
	result["hit_chance"] = p_hit
	var hit_roll: float = rng.roll()
	result["rolls_used"] += 1
	if hit_roll >= p_hit:
		result["events"].append("MISS")
		return result
	result["hit"] = true
	# 5. 暴击（A11）：roll < critRate 暴击，K_crit = critDamage（默认走配置）。
	var crit_rate: float = attacker.get("critRate", 0.0)
	var crit_roll: float = rng.roll()
	result["rolls_used"] += 1
	if crit_roll < crit_rate:
		result["crit"] = true
		result["crit_multiplier"] = attacker.get("critDamage",
			config.get("damage", {}).get("crit_multiplier_default", 1.5))
		result["events"].append("CRIT")
	# 6. 防御减伤（A12）。
	var r_def := defense_reduction(skill_type, defender)
	result["defense_reduction"] = r_def
	# 7. 乘算链（A7）+ 取整（GAP-2：floor，min_result）。
	var raw: float = base_damage * result["point_multiplier"] * result["counter_multiplier"] \
		* result["crit_multiplier"] * (1.0 - r_def)
	result["final_damage"] = _round_damage(raw)
	return result

func _round_damage(raw: float) -> int:
	var dmg: Dictionary = config.get("damage", {})
	var mode: String = dmg.get("rounding", "floor")
	var v: float = raw
	match mode:
		"floor": v = floorf(raw)
		"ceil": v = ceilf(raw)
		"round": v = roundf(raw)
		"trunc": v = float(int(raw))
	return maxi(int(v), int(dmg.get("min_result", 0)))
