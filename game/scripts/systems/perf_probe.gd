## Logs frame time and memory every few seconds when launched with `--perf-log`.
class_name PerfProbe
extends Node

## Launch option that turns the probe on (a user arg, after `--`).
const ARG := "--perf-log"
## Seconds between log lines.
const REPORT_INTERVAL_S := 5.0
const BYTES_PER_MB := 1048576.0

var _elapsed := 0.0
var _frames := 0
var _worst_ms := 0.0

## True when `--perf-log` is among `user_args`. Pure, so the launch contract is tested.
static func enabled_from_args(user_args: PackedStringArray) -> bool:
	return user_args.has(ARG)

## True when the probe should run (the flag, on the command line or in `user://launch-args`).
static func enabled() -> bool:
	return enabled_from_args(LaunchArgs.user_args())

## One report line for a window of `frames` frames over `seconds`, the slowest frame
## `worst_ms`, `static_mb` of engine static memory, the last frame's `process_ms` (script
## and node processing) and `draw_calls`. Pure, so the format is tested.
static func format_report(frames: int, seconds: float, worst_ms: float, static_mb: float,
		process_ms := 0.0, draw_calls := 0) -> String:
	var mean_ms := seconds * 1000.0 / maxf(1.0, float(frames))
	return "perf frames=%d fps=%.1f mean_ms=%.1f worst_ms=%.1f static_mb=%.0f script_ms=%.1f draws=%d" % [
		frames, float(frames) / maxf(0.001, seconds), mean_ms, worst_ms, static_mb, process_ms, draw_calls]

func _process(delta: float) -> void:
	_elapsed += delta
	_frames += 1
	_worst_ms = maxf(_worst_ms, delta * 1000.0)
	if _elapsed < REPORT_INTERVAL_S:
		return
	var mb := float(Performance.get_monitor(Performance.MEMORY_STATIC)) / BYTES_PER_MB
	var debug := get_node_or_null("/root/Debug")
	var process_ms := float(Performance.get_monitor(Performance.TIME_PROCESS)) * 1000.0
	var draws := int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	var line := format_report(_frames, _elapsed, _worst_ms, mb, process_ms, draws)
	if debug:
		debug.info(line)
	_elapsed = 0.0
	_frames = 0
	_worst_ms = 0.0
