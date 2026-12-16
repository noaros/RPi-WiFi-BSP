# U-Boot's boot script for the rpi4-ap machine: choose root filesystem slot A
# or B the way RAUC expects (files/boot.cmd.in), instead of
# meta-raspberrypi's script, which boots the kernel on the boot partition.
FILESEXTRAPATHS:prepend:rpi4-ap := "${THISDIR}/files:"
