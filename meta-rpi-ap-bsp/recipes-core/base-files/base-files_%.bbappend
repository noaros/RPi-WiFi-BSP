# The rpi4-ap machine's mounts (files/fstab): the boot partition on
# /boot/firmware, for U-Boot's environment, and the data partition on /data.
# They have to be in the image itself: a root filesystem installed by a RAUC
# bundle does not pass through wic, which would otherwise add them.
FILESEXTRAPATHS:prepend:rpi4-ap := "${THISDIR}/files:"

do_install:append:rpi4-ap() {
    install -d ${D}/boot/firmware ${D}/data
}
