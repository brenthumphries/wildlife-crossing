## Tests for LaunchArgs: merging the launch-args file into the user args.
extends GutTest

func test_file_tokens_are_appended() -> void:
	var merged := LaunchArgs.merge(PackedStringArray(["--skip-menu"]), "--renderer=3d  --perf-log")
	assert_eq(merged, PackedStringArray(["--skip-menu", "--renderer=3d", "--perf-log"]))

func test_empty_file_changes_nothing() -> void:
	assert_eq(LaunchArgs.merge(PackedStringArray(["--a"]), "  "), PackedStringArray(["--a"]))

func test_merge_leaves_the_base_untouched() -> void:
	var base := PackedStringArray(["--a"])
	LaunchArgs.merge(base, "--b")
	assert_eq(base, PackedStringArray(["--a"]))
