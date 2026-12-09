## The user launch args, plus those in a `user://launch-args` file on debug builds.
class_name LaunchArgs
extends RefCounted

## One option per whitespace-separated token. Android's `adb` cannot pass launch args to a
## debug build, so write them here: `adb shell run-as <package> sh -c 'echo "--renderer=3d" > files/launch-args'`.
const FILE_PATH := "user://launch-args"

## `base` plus every token of `file_text`. Pure, so the merge is tested.
static func merge(base: PackedStringArray, file_text: String) -> PackedStringArray:
	var out := base.duplicate()
	for token in file_text.split(" ", false):
		var clean := token.strip_edges()
		if not clean.is_empty():
			out.append(clean)
	return out

## What `OS.get_cmdline_user_args()` returns, extended by the file (debug builds only,
## so a shipped build never reads it).
static func user_args() -> PackedStringArray:
	var base := OS.get_cmdline_user_args()
	if not OS.is_debug_build() or not FileAccess.file_exists(FILE_PATH):
		return base
	return merge(base, FileAccess.get_file_as_string(FILE_PATH).replace("\n", " "))
