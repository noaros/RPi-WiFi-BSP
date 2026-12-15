SUMMARY = "udev rules for the rpi4-ap machine"
DESCRIPTION = "Makes /dev/serial0 and /dev/serial1 point to the UARTs the \
device tree's serial0 and serial1 aliases name, as on Raspberry Pi OS."
LICENSE = "MIT"
LIC_FILES_CHKSUM = "file://${COMMON_LICENSE_DIR}/MIT;md5=0835ade698e0bcf8506ecda2f7b4f302"

SRC_URI = "file://serial-aliases.rules"
S = "${WORKDIR}"

INHIBIT_DEFAULT_DEPS = "1"

do_install() {
    install -d ${D}${sysconfdir}/udev/rules.d
    install -m 0644 ${WORKDIR}/serial-aliases.rules ${D}${sysconfdir}/udev/rules.d/
}

PACKAGE_ARCH = "${MACHINE_ARCH}"
