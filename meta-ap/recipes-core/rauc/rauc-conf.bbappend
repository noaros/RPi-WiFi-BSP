# What the product adds to RAUC's configuration (the machine's system.conf,
# with the slots, is in meta-rpi-ap-bsp):
# - ca.cert.pem: the keyring. Only bundles signed under this CA install. Its
#   private key and the signing key are never committed (see kas.yml).
# - pre-install: refuses a bundle older than the running system.
# - post-install: records the slot just installed as new, so only the first
#   boot from it is judged (new-slot.sh, also used by rauc-mark-good and
#   rpi-ap-updater).
FILESEXTRAPATHS:prepend := "${THISDIR}/files:"
SRC_URI += "file://pre-install file://post-install file://new-slot.sh"

do_install:append() {
    install -d ${D}${nonarch_libdir}/rauc
    install -m 0755 ${WORKDIR}/pre-install ${D}${nonarch_libdir}/rauc/pre-install
    install -m 0755 ${WORKDIR}/post-install ${D}${nonarch_libdir}/rauc/post-install
    install -m 0644 ${WORKDIR}/new-slot.sh ${D}${nonarch_libdir}/rauc/new-slot.sh
}

FILES:${PN} += "${nonarch_libdir}/rauc"
