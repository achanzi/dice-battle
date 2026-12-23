extends RefCounted
class_name DataRepository

## M2-1：数据仓库 + 全量校验。读取英雄/技能/关卡/敌人/平衡/规则配置（T2 全 JSON 驱动）。
## validate_all 输出 {ok, errors:[{id, reason}]}，校验失败逐条报具体 ID 与原因。
## 校验规则见 docs/MVP_CONTENT.md §6。

const PATHS := {
	"rules": "res://data/rules_config.json",
	"heroes": "res://data/heroes.json",
	"skills": "res://data/skills.json",
	"stages": "res://data/stages.json",
	"enemies": "res://data/enemies.json",
	"balance": "res://data/balance.json",
	"ai": "res://data/ai_config.json",
	"fixtures": "res://data/test_fixtures.json",
}

const ROLES := ["输出", "守护", "辅助", "先锋"]
const DAMAGE_TYPES := ["physical", "magic", "true", "none"]
const EFFECT_TYPES := ["damage", "heal", "shield", "buff", "debuff"]
const TARGET_SIDES := ["enemy", "ally"]
const SHIELD_TYPES := ["normal", "true"]  # D-NUM-02：护盾类型，缺省 normal

static func load_table(key: String) -> Dictionary:
	if not PATHS.has(key):
		push_error("DataRepository: unknown table '%s'" % key)
		return {}
	return RulesConfig.load_from(PATHS[key])

static func load_all() -> Dictionary:
	var data := {}
	for key: String in ["rules", "heroes", "skills", "stages", "enemies", "balance"]:
		data[key] = load_table(key)
	return data

static func validate_all(data: Dictionary) -> Dictionary:
	var errors: Array = []
	var heroes: Array = data.get("heroes", {}).get("heroes", [])
	var enemies: Array = data.get("enemies", {}).get("enemies", [])
	var skills: Array = data.get("skills", {}).get("skills", [])
	var stages: Array = data.get("stages", {}).get("stages", [])
	var rules: Dictionary = data.get("rules", {})

	var skill_by_id := _index_unique(skills, "skill", errors)
	var hero_ids := _index_unique(heroes, "hero", errors)
	var enemy_ids := _index_unique(enemies, "enemy", errors)
	_index_unique(stages, "stage", errors)
	# heroes 与 enemies ID 不得冲突
	for eid: String in enemy_ids:
		if hero_ids.has(eid):
			errors.append(_err(eid, "英雄与敌人 ID 冲突"))

	var energy_max_default: int = int(rules.get("energy", {}).get("max", 10))
	for unit: Array in [heroes, enemies]:
		for h: Dictionary in unit:
			_validate_unit(h, skill_by_id, energy_max_default, errors)
	for s: Dictionary in skills:
		_validate_skill(s, energy_max_default, errors)
	var stage_ids := {}
	for st: Dictionary in stages:
		stage_ids[st.get("id", "")] = true
	for st: Dictionary in stages:
		_validate_stage(st, enemy_ids, stage_ids, errors)
	_validate_rules_config(rules, errors)
	return {"ok": errors.is_empty(), "errors": errors}

static func _err(id: String, reason: String) -> Dictionary:
	return {"id": id, "reason": reason}

static func _index_unique(items: Array, kind: String, errors: Array) -> Dictionary:
	var seen := {}
	for item: Dictionary in items:
		var id: String = item.get("id", "")
		if id == "":
			errors.append(_err("<missing>", "%s 条目缺少 id" % kind))
			continue
		if seen.has(id):
			errors.append(_err(id, "%s ID 重复" % kind))
		seen[id] = item
	return seen

static func _validate_unit(h: Dictionary, skill_by_id: Dictionary, energy_max_default: int, errors: Array) -> void:
	var id: String = h.get("id", "<missing>")
	if not ROLES.has(h.get("role", "")):
		errors.append(_err(id, "role 非法: %s" % h.get("role", "")))
	# 数值范围
	if float(h.get("hp", 0)) <= 0:
		errors.append(_err(id, "hp 必须 > 0"))
	if float(h.get("atk", 0)) <= 0:
		errors.append(_err(id, "atk 必须 > 0"))
	for k: String in ["pDef", "mDef"]:
		if float(h.get(k, -1)) < 0:
			errors.append(_err(id, "%s 必须 >= 0" % k))
	for k: String in ["critRate", "hitRate", "dodgeRate"]:
		var v: float = float(h.get(k, -1))
		if v < 0.0 or v > 1.0:
			errors.append(_err(id, "%s 必须在 [0,1]: %s" % [k, v]))
	if float(h.get("critDamage", 0)) < 1.0:
		errors.append(_err(id, "critDamage 必须 >= 1"))
	var energy_max: int = int(h.get("energyMax", energy_max_default))
	if energy_max <= 0:
		errors.append(_err(id, "energyMax 必须 > 0"))
	# 技能引用：恰好 1 普攻 + 1 主动，且 kind 匹配
	var basic_id: String = h.get("basicSkillId", "")
	var active_id: String = h.get("skillId", "")
	if basic_id == "" or active_id == "":
		errors.append(_err(id, "缺少 basicSkillId 或 skillId"))
		return
	if basic_id == active_id:
		errors.append(_err(id, "basicSkillId 与 skillId 不得相同"))
	if not skill_by_id.has(basic_id):
		errors.append(_err(id, "basicSkillId 引用不存在: %s" % basic_id))
	elif skill_by_id[basic_id].get("kind", "") != "basic":
		errors.append(_err(id, "basicSkillId 指向非普攻技能: %s" % basic_id))
	if not skill_by_id.has(active_id):
		errors.append(_err(id, "skillId 引用不存在: %s" % active_id))
	elif skill_by_id[active_id].get("kind", "") != "active":
		errors.append(_err(id, "skillId 指向非主动技能: %s" % active_id))

static func _validate_skill(s: Dictionary, energy_max_default: int, errors: Array) -> void:
	var id: String = s.get("id", "<missing>")
	var kind: String = s.get("kind", "")
	if not ["basic", "active"].has(kind):
		errors.append(_err(id, "kind 非法: %s" % kind))
	var effect: String = s.get("effectType", "")
	if not EFFECT_TYPES.has(effect):
		errors.append(_err(id, "effectType 非法: %s" % effect))
	var dtype: String = s.get("damageType", "")
	if not DAMAGE_TYPES.has(dtype):
		errors.append(_err(id, "damageType 非法: %s" % dtype))
	if effect == "damage" and dtype == "none":
		errors.append(_err(id, "damage 技能 damageType 不得为 none"))
	if effect != "damage" and dtype != "none":
		errors.append(_err(id, "非 damage 技能 damageType 必须为 none"))
	var side: String = s.get("targetSide", "")
	if not TARGET_SIDES.has(side):
		errors.append(_err(id, "targetSide 非法: %s" % side))
	if ["heal", "shield", "buff"].has(effect) and side != "ally":
		errors.append(_err(id, "%s 技能必须 targetSide=ally（GAP-4）" % effect))
	# D-NUM-02：shieldType 仅 shield 技能可声明，缺省 normal，枚举 normal/true
	if s.has("shieldType"):
		if effect != "shield":
			errors.append(_err(id, "非 shield 技能不得声明 shieldType"))
		elif not SHIELD_TYPES.has(String(s["shieldType"])):
			errors.append(_err(id, "shieldType 非法: %s（须为 normal/true）" % s["shieldType"]))
	if String(s.get("targetRule", "")) == "":
		errors.append(_err(id, "缺少 targetRule"))
	var power: float = float(s.get("basePower", 0))
	if effect == "debuff":
		if float(s.get("modPercent", 0)) == 0.0:
			errors.append(_err(id, "debuff 技能 modPercent 不得为 0"))
		if String(s.get("stat", "")) == "":
			errors.append(_err(id, "debuff 技能缺少 stat"))
	elif power <= 0:
		errors.append(_err(id, "basePower 必须 > 0"))
	var cost: int = int(s.get("energyCost", -1))
	if cost < 0 or cost > energy_max_default:
		errors.append(_err(id, "energyCost 必须在 [0,%d]: %d" % [energy_max_default, cost]))
	if kind == "basic" and cost != 0:
		errors.append(_err(id, "普攻 energyCost 必须为 0"))
	if int(s.get("duration", -1)) < 0:
		errors.append(_err(id, "duration 必须 >= 0"))

static func _validate_stage(st: Dictionary, enemy_ids: Dictionary, stage_ids: Dictionary, errors: Array) -> void:
	var id: String = st.get("id", "<missing>")
	var lineup: Array = st.get("enemyLineup", [])
	if lineup.size() != 6:
		errors.append(_err(id, "敌方阵容必须恰好 6 个单位，当前 %d" % lineup.size()))
	for eid: String in lineup:
		if not enemy_ids.has(eid):
			errors.append(_err(id, "敌方单位引用不存在: %s" % eid))
	var unlock = st.get("unlockAfter", null)
	if unlock != null and not stage_ids.has(unlock):
		errors.append(_err(id, "unlockAfter 引用不存在: %s" % unlock))

static func _validate_rules_config(rules: Dictionary, errors: Array) -> void:
	var id := "rules_config"
	if rules.is_empty():
		errors.append(_err(id, "规则配置为空"))
		return
	for k: String in ["initial", "per_turn", "kill_bonus", "max"]:
		if not rules.get("energy", {}).has(k):
			errors.append(_err(id, "energy 配置缺少 %s" % k))
	for k: String in ["defense_formula", "defense_k", "crit_multiplier_default",
			"point_multiplier_greater", "point_multiplier_less", "rounding", "min_result",
			"true_damage_ignores_normal_shield"]:
		if not rules.get("damage", {}).has(k):
			errors.append(_err(id, "damage 配置缺少 %s" % k))
	# D-NUM-02：shield 配置节完整且取值合法
	var shield_cfg: Dictionary = rules.get("shield", {})
	for k: String in ["types", "true_shield_power_scale", "normal_absorb_order"]:
		if not shield_cfg.has(k):
			errors.append(_err(id, "shield 配置缺少 %s" % k))
	var scale: float = float(shield_cfg.get("true_shield_power_scale", 0))
	if scale <= 0.0 or scale > 1.0:
		errors.append(_err(id, "shield.true_shield_power_scale 必须在 (0,1]: %s" % scale))
	if String(shield_cfg.get("normal_absorb_order", "")) != "normal_then_true":
		errors.append(_err(id, "shield.normal_absorb_order 当前仅支持 normal_then_true"))
	var rc: Dictionary = rules.get("role_counter", {})
	for a: String in ROLES:
		if not rc.has(a):
			errors.append(_err(id, "role_counter 缺少行 %s" % a))
			continue
		for d: String in ROLES:
			if not rc[a].has(d):
				errors.append(_err(id, "role_counter 缺少格 %s→%s" % [a, d]))
