extends Node

const WARMUP_FRAMES := 12
const SAMPLE_FRAMES := 48


func collect(quality: String, palette: String) -> void:
	await RenderingServer.frame_post_draw
	var first_draw_ms := Time.get_ticks_msec()
	for frame in WARMUP_FRAMES:
		await RenderingServer.frame_post_draw

	var wall_times := PackedFloat64Array()
	var draw_calls := PackedInt64Array()
	var triangles := PackedInt64Array()
	var last := Time.get_ticks_usec()
	for frame in SAMPLE_FRAMES:
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		wall_times.append((now - last) / 1000.0)
		last = now
		draw_calls.append(RenderingServer.get_rendering_info(
			RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
		triangles.append(RenderingServer.get_rendering_info(
			RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
	print("RENDER_SAMPLE ", JSON.stringify({
		"quality": quality,
		"palette": palette,
		"renderer": RenderingServer.get_current_rendering_method(),
		"device": RenderingServer.get_video_adapter_name(),
		"first_draw_ms": first_draw_ms,
		"frame_intervals_ms": wall_times,
		"draw_calls": draw_calls,
		"primitives": triangles,
	}))
	get_tree().quit()
