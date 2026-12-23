extends RefCounted
class_name BattleLog

## M1 骨架：结构化战斗日志。事件标记：CLASH / MISS / CRIT / RETARGET，
## 以及 HP 变化、能量变化。验收要求日志可被自动化测试断言（A1~A13）。

var entries: Array[Dictionary] = []

func record(event: StringName, data: Dictionary = {}) -> void:
	var entry := {"round": data.get("round", 0), "event": event}
	entry.merge(data)
	entries.append(entry)

func clear() -> void:
	entries.clear()

# TODO-M1: 统一事件字段规范（actor/target/die/damage/hp_before/hp_after/energy）
