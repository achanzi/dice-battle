# res://tests/scripted_rng.gd
# M1-1 测试辅助：脚本化随机源。按预设序列依次返回 roll 值，
# 使 DamageCalculator 的命中/暴击每个分支都有确定性输入。
# 与 SeededRng 同构（roll() -> float），可互换注入。
extends RefCounted
class_name ScriptedRng

var _values: Array = []
var _index := 0
var calls := 0

func _init(values: Array = []) -> void:
	_values = values

func roll() -> float:
	calls += 1
	if _index >= _values.size():
		push_error("ScriptedRng: roll() exhausted (calls=%d, provided=%d)" % [calls, _values.size()])
		return 1.0
	var v: float = _values[_index]
	_index += 1
	return v
