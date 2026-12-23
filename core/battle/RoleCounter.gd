extends RefCounted
class_name RoleCounter

## M1-1：职位克制表（输出/守护/辅助/先锋），纯查表函数。
## 表数据来自 CFG.role_counter：输出→守护 1.5；守护→先锋 1.5；
## 先锋→输出 1.5；输出→先锋 0.5；其余（含辅助）1.0。

var config: Dictionary = {}

func _init(rules_config: Dictionary = {}) -> void:
	config = rules_config

func multiplier(attacker_role: String, target_role: String) -> float:
	var table: Dictionary = config.get("role_counter", {})
	return table.get(attacker_role, {}).get(target_role, 1.0)
