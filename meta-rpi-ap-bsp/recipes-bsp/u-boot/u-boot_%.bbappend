# The boot partition is mounted on /boot/firmware (see the base-files
# bbappend), not on /boot as meta-raspberrypi's fw_env.config expects, so
# fw_printenv and fw_setenv (and RAUC through them) find U-Boot's environment
# file there.
FILESEXTRAPATHS:prepend:rpi4-ap := "${THISDIR}/files:"
