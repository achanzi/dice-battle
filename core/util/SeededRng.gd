extends RefCounted
class_name SeededRng

## 纯逻辑：固定种子随机数封装，保证测试可复现。不继承 Node、不访问场景树。

var _rng := RandomNumberGenerator.new()

func _init(seed_value: int) -> void:
	_rng.seed = seed_value

func next_int(from: int, to: int) -> int:
	return _rng.randi_range(from, to)

func next_float() -> float:
	return _rng.randf()

## 概率判定统一入口（M1-1）：与 ScriptedRng.roll() 同构，可互换注入。
func roll() -> float:
	return _rng.randf()
