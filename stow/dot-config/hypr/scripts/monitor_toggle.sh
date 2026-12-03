#!/run/current-system/sw/bin/bash
#
# Decide whether the internal panel should be on or off and apply it.
#
# Invoked on Hyprland startup, on lid switch events and on external monitor
# hotplug (see monitor_listener.sh).
#
# Hard invariant: this script must never leave the session with zero enabled
# outputs. Disabling the only output produces a black screen with a live
# compositor and no way back except a VT switch, so every uncertain path here
# resolves to "enable".
# A closed lid blanks that enabled output with DPMS instead of removing it.

set -uo pipefail

# --- Configuration ---
INTERNAL_MONITOR="eDP-1"
LID_STATE_FILE="${LID_STATE_FILE:-/proc/acpi/button/lid/LID0/state}"

# Set by internal_toggle.sh when the user turns the panel off by hand. Lives in
# the runtime dir so it never survives a reboot.
STATE_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/hypr"
MANUAL_DISABLE_FLAG="$STATE_DIR/internal-monitor-manually-disabled"

log() { echo "monitor_toggle: $*"; }

enable_internal() {
	hyprctl eval "hl.monitor({ output = '$INTERNAL_MONITOR', mode = 'preferred', position = '-1440x0', scale = 'auto', disabled = false })" >/dev/null
	# Preserve the only output for the compositor, but not its backlight.
	local power=on
	if [[ "$LID_OPEN" == false ]]; then
		power=off
	fi
	hyprctl eval "hl.dispatch(hl.dsp.dpms({ action = '$power', monitor = '$INTERNAL_MONITOR' }))" >/dev/null
	log "internal monitor enabled ($1)"
}

disable_internal() {
	hyprctl eval "hl.monitor({ output = '$INTERNAL_MONITOR', disabled = true })" >/dev/null
	log "internal monitor disabled ($1)"
}

# --- Gather state ---

# Lid. Unreadable or unexpected content is treated as open: refusing to enable
# the panel because we could not read a sysfs file is not a good trade.
LID_OPEN=true
if [[ -r "$LID_STATE_FILE" ]] && grep -qE '^state:[[:space:]]+closed[[:space:]]*$' "$LID_STATE_FILE"; then
	LID_OPEN=false
fi

# Monitors. 'monitors all' reports connected outputs including disabled ones;
# outputs with nothing plugged in are absent entirely.
MONITORS_JSON="$(hyprctl monitors all -j 2>/dev/null)" || MONITORS_JSON=""

if ! command -v jq >/dev/null 2>&1 ||
	! jq -e 'type == "array" and length > 0' <<<"$MONITORS_JSON" >/dev/null 2>&1; then
	# We cannot see the monitor layout, so we cannot prove that disabling the
	# panel is safe. Enable and bail out.
	enable_internal "monitor state unavailable"
	exit 0
fi

# An external monitor that is connected but disabled cannot take over as the
# only output, so count enabled externals, not merely present ones.
EXTERNAL_ENABLED="$(
	jq --arg internal "$INTERNAL_MONITOR" \
		'[.[] | select(.name != $internal and .disabled == false)] | length' \
		<<<"$MONITORS_JSON"
)"

# --- Decide ---

if [[ "$EXTERNAL_ENABLED" -eq 0 ]]; then
	# The internal panel is the only thing that can display anything. This
	# outranks a manual disable, otherwise unplugging an external monitor
	# would black out the machine.
	rm -f "$MANUAL_DISABLE_FLAG"
	enable_internal "no enabled external monitor"
elif [[ -e "$MANUAL_DISABLE_FLAG" ]]; then
	disable_internal "manually disabled by user"
elif [[ "$LID_OPEN" == false ]]; then
	disable_internal "lid closed with external monitor"
else
	enable_internal "lid open"
fi
