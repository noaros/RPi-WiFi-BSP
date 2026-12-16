# Reboot 10 s after a kernel panic instead of hanging, so that a slot whose
# root filesystem cannot start (no init, say) uses up its tries in U-Boot and
# the other slot boots. Without it, the Pi would wait for a power cycle.
CMDLINE:append:rpi4-ap = " panic=10"
