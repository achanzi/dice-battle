extends RefCounted
class_name BattleService

## M2-1：战斗服务门面（T5：后续联网可替换服务层）。
## UI 与 AI 只能通过 BattleService/BattleSession 操作战斗，不得直接修改 BattleState。
## start_stage(stageId, seed) → {ok, session} 或 {ok:false, errors:[{id, reason}]}。

var _data: Dictionary = {}
var _skills_by_id: Dictionary = {}

func _init() -> void:
	_data = DataRepository.load_all()
	var v := DataRepository.validate_all(_data)
	if not v["ok"]:
		push_error("BattleService: 数据校验失败 %s" % str(v["errors"]))
	for s: Dictionary in _data["skills"]["skills"]:
		_skills_by_id[s["id"]] = s

func start_stage(stage_id: String, seed_value: int) -> Dictionary:
	var stage: Dictionary = {}
	for st: Dictionary in _data["stages"]["stages"]:
		if st["id"] == stage_id:
			stage = st
			break
	if stage.is_empty():
		return {"ok": false, "errors": [{"id": stage_id, "reason": "关卡不存在"}]}
	var enemy_by_id := {}
	for e: Dictionary in _data["enemies"]["enemies"]:
		enemy_by_id[e["id"]] = e
	var enemy_defs: Array = []
	for eid: String in stage["enemyLineup"]:
		enemy_defs.append(enemy_by_id[eid])
	var difficulty: Dictionary = _data["balance"].get("stage_difficulty", {}).get(stage_id, {})
	var session := BattleSession.new(_data["rules"], _skills_by_id,
		stage_id, _data["heroes"]["heroes"], enemy_defs, difficulty, seed_value)
	return {"ok": true, "session": session}
