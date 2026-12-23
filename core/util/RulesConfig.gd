extends RefCounted
class_name RulesConfig

## 纯逻辑：从 JSON 读取冻结规则配置，不继承 Node、不访问场景树。

const DEFAULT_PATH := "res://data/rules_config.json"

static func load_from(path: String = DEFAULT_PATH) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("RulesConfig: cannot open %s (err=%d)" % [path, FileAccess.get_open_error()])
		return {}
	var text := file.get_as_text()
	file.close()
	var parsed = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("RulesConfig: invalid JSON in %s" % path)
		return {}
	return parsed
