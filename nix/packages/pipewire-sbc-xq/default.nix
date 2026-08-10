# PipeWire with configurable SBC-XQ bitpool patch
#
# Adds support for per-channel-mode bitpool settings in WirePlumber's
# monitor.bluez.properties. Values are clamped to each device's max_bitpool,
# so it's safe to set high values globally.
#
# Available settings:
#   bluez5.a2dp.sbc-xq.bitpool.dual-channel  # for Dual Channel mode (default: 43 @ 44.1kHz)
#   bluez5.a2dp.sbc-xq.bitpool.stereo        # for Stereo/Joint Stereo (default: 86 @ 44.1kHz)
#
# Configured values must be within [SBC_MIN_BITPOOL, SBC_MAX_BITPOOL] = [2, 64];
# anything outside that range is ignored and falls back to the default. Note this
# means the stereo default of 86 cannot be raised, only lowered.
#
# Example usage in WirePlumber config:
#   monitor.bluez.properties = {
#     bluez5.a2dp.sbc-xq.bitpool.dual-channel = 52
#   }
#
# NOTE: This package must be set for BOTH services.pipewire.package AND
# services.pipewire.wireplumber.package (via
# `pkgs.wireplumber.override { pipewire = pkgs.sebe.pipewire-sbc-xq; }`).
# The bluez5 SPA plugins live in wireplumber's process, and wireplumber loads
# them from the pipewire it was built against — setting only
# services.pipewire.package leaves the unpatched plugins in use and the
# bitpool settings are silently ignored.
#
# Do NOT use this as a global overlay: that would cause unnecessary rebuilds of
# all pipewire-dependent packages (like sushi via gstreamer), even though this
# patch only affects runtime Bluetooth codec behavior.
{ pkgs, ... }:
pkgs.pipewire.overrideAttrs (oldAttrs: {
  patches = (oldAttrs.patches or [ ]) ++ [
    ./sbc-xq-configurable-bitpool.patch
  ];
})
