## Tests for PerfProbe: the `--perf-log` launch option and the report line.
extends GutTest

func test_enabled_only_by_the_flag() -> void:
	assert_true(PerfProbe.enabled_from_args(PackedStringArray(["--perf-log"])))
	assert_true(PerfProbe.enabled_from_args(PackedStringArray(["--renderer=3d", "--perf-log"])))
	assert_false(PerfProbe.enabled_from_args(PackedStringArray()))
	assert_false(PerfProbe.enabled_from_args(PackedStringArray(["--perf"])))

func test_report_carries_fps_and_frame_times() -> void:
	var line := PerfProbe.format_report(300, 5.0, 42.5, 123.4, 3.2, 87)
	assert_eq(line, "perf frames=300 fps=60.0 mean_ms=16.7 worst_ms=42.5 static_mb=123 script_ms=3.2 draws=87")

func test_report_survives_an_empty_window() -> void:
	var line := PerfProbe.format_report(0, 0.0, 0.0, 0.0)
	assert_true(line.begins_with("perf frames=0"))
