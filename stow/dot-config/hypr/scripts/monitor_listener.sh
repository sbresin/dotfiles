#!/usr/bin/env bash

# Internal panel name - hotplug events for this monitor are ignored.
# Enabling or disabling it emits monitoradded/monitorremoved for eDP-1 itself,
# so reacting to those would make monitor_toggle.sh retrigger itself in a loop.
# The internal panel is driven by lid switch bindings and internal_toggle.sh.
INTERNAL_MONITOR="eDP-1"

# Handle the initial state on startup
~/.config/hypr/scripts/monitor_toggle.sh

# Listen for monitor events using socat
# socat listens to the Hyprland socket and pipes output to the while loop
socat -U - UNIX-CONNECT:"$XDG_RUNTIME_DIR"/hypr/"$HYPRLAND_INSTANCE_SIGNATURE"/.socket2.sock | while read -r line; do
	# Events come in two formats:
	#   monitoradded>>DP-1
	#   monitoraddedv2>>0,DP-1,Description Text
	# We only react to the v1 format to avoid duplicate handling
	if [[ "$line" == monitoradded\>\>* ]] || [[ "$line" == monitorremoved\>\>* ]]; then
		# Skip v2 events (they contain commas in the data)
		if [[ "$line" == *v2\>\>* ]]; then
			continue
		fi

		# Extract monitor name from v1 event (e.g., "monitoradded>>DP-1" -> "DP-1")
		monitor_name="${line#*>>}"

		# Only react to external monitors (DP-*, HDMI-*, etc.)
		# Ignore internal panel events to allow manual enable/disable
		if [[ "$monitor_name" != "$INTERNAL_MONITOR" ]]; then
			~/.config/hypr/scripts/monitor_toggle.sh
		fi
	fi
done
