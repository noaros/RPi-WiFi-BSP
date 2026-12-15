# The kernel configuration for the rpi4-ap machine: bcm2711_defconfig (from
# meta-raspberrypi) plus rpi-ap.cfg
FILESEXTRAPATHS:prepend := "${THISDIR}/files:"

SRC_URI:append:rpi4-ap = " file://rpi-ap.cfg"
