#!/usr/bin/env bash
#
# Turn the internal panel on/off by hand, and record that intent so the
# automatic rules in monitor_toggle.sh do not immediately undo it.
#
# Usage:
#   internal_toggle.sh [toggle]   flip the current state (default)
#   internal_toggle.sh on         force on, clearing any manual-off intent
#   internal_toggle.sh off        request off (honoured only when safe)
#
# The actual enable/disable always goes through monitor_toggle.sh so the
# "never leave zero enabled outputs" invariant lives in exactly one place.
# Asking for "off" as the only output is therefore a no-op, by design.

set -uo pipefail

INTERNAL_MONITOR="eDP-1"
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

STATE_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/hypr"
MANUAL_DISABLE_FLAG="$STATE_DIR/internal-monitor-manually-disabled"

notify() { notify-send -t 2000 "Display" "$1" 2>/dev/null || true; }

internal_is_disabled() {
	local json
	json="$(hyprctl monitors all -j 2>/dev/null)" || return 1
	command -v jq >/dev/null 2>&1 || return 1
	jq -e --arg internal "$INTERNAL_MONITOR" \
		'any(.[]; .name == $internal and .disabled == true)' \
		<<<"$json" >/dev/null 2>&1
}

action="${1:-toggle}"

if [[ "$action" == "toggle" ]]; then
	# An unreadable state resolves to "turn it on": that is the recoverable
	# direction if the panel is already the only output.
	if internal_is_disabled; then
		action="on"
	else
		action="off"
	fi
fi

case "$action" in
on)
	rm -f "$MANUAL_DISABLE_FLAG"
	;;
off)
	mkdir -p "$STATE_DIR"
	touch "$MANUAL_DISABLE_FLAG"
	;;
*)
	echo "usage: ${0##*/} [toggle|on|off]" >&2
	exit 2
	;;
esac

"$SCRIPT_DIR/monitor_toggle.sh" >/dev/null

# Report what actually happened rather than what was asked for: monitor_toggle.sh
# refuses an "off" that would black out the session.
if internal_is_disabled; then
	notify "Internal screen disabled"
else
	rm -f "$MANUAL_DISABLE_FLAG"
	if [[ "$action" == "off" ]]; then
		notify "Cannot disable: internal screen is the only output"
	else
		notify "Internal screen enabled"
	fi
fi
