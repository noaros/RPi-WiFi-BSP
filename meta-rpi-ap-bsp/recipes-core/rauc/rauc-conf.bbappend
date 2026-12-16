# RAUC's system.conf for the rpi4-ap machine: its slots, and U-Boot as the
# bootloader. The keyring and the install policy are the product's, in
# meta-ap's rauc-conf bbappend.
FILESEXTRAPATHS:prepend:rpi4-ap := "${THISDIR}/files:"

PACKAGE_ARCH = "${MACHINE_ARCH}"

do_install:prepend() {
    sed -i 's/@RAUC_SYSTEM_COMPATIBLE@/${RAUC_SYSTEM_COMPATIBLE}/' ${WORKDIR}/system.conf
}
do_install[vardeps] += "RAUC_SYSTEM_COMPATIBLE"
