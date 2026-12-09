## Picks the touch or desktop wording of one authored string, so each hint is written once.
class_name InputWording
extends RefCounted

## A template holds `{desktop text|touch text}` groups; either side may be empty.
## "{Click|Tap} Add crossing{, or press M,|}" reads "Click Add crossing, or press M,"
## on a desktop and "Tap Add crossing" on a touch device.
const GROUP_OPEN := "{"
const GROUP_CLOSE := "}"
const GROUP_SPLIT := "|"

## `template` with every group resolved for the input mode. `touch` defaults to the device.
static func pick(template: String, touch: bool = PhoneLayout.is_touch_device()) -> String:
	var out := ""
	var rest := template
	while true:
		var open := rest.find(GROUP_OPEN)
		var close := rest.find(GROUP_CLOSE, open + 1) if open >= 0 else -1
		if open < 0 or close < 0:
			break
		var parts := rest.substr(open + 1, close - open - 1).split(GROUP_SPLIT)
		out += rest.substr(0, open)
		out += parts[1] if touch and parts.size() > 1 else (parts[0] if not touch else "")
		rest = rest.substr(close + 1)
	return out + rest
