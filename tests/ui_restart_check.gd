extends SceneTree

## M2-4 重启验证：新进程实例化主场景，确认真实存档进度保留（三关全通）。
##   Godot_v4.7.2 --path . --script res://tests/ui_restart_check.gd

func _initialize() -> void:
	var failed := 0
	var gr: Control = load("res://scenes/main.tscn").instantiate()
	root.add_child(gr)
	await process_frame
	await process_frame
	var select: Control = gr.get_child(0)
	for id: String in ["stage_01", "stage_02", "stage_03"]:
		if select._cards[id].text.contains("已通关") and not select._cards[id].disabled:
			print("PASS 重启后 %s 已通关且可重打" % id)
		else:
			failed += 1
			push_error("FAIL 重启后 %s 进度丢失" % id)
	if select._banner.text.contains("全部通关"):
		print("PASS 重启后全部通关横幅保留")
	else:
		failed += 1
		push_error("FAIL 重启后横幅丢失")
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://screenshots/m24_09_restart_select.png")
	print("Restart check: %d failed" % failed)
	quit(1 if failed > 0 else 0)
