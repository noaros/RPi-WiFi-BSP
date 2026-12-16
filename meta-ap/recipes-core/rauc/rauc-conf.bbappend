# What the product adds to RAUC's configuration (the machine's system.conf,
# with the slots, is in meta-rpi-ap-bsp):
# - ca.cert.pem: the keyring. Only bundles signed under this CA install. Its
#   private key and the signing key are never committed (see kas.yml).
# - pre-install: refuses a bundle older than the running system.
FILESEXTRAPATHS:prepend := "${THISDIR}/files:"
SRC_URI += "file://pre-install"

do_install:append() {
    install -d ${D}${nonarch_libdir}/rauc
    install -m 0755 ${WORKDIR}/pre-install ${D}${nonarch_libdir}/rauc/pre-install
}

FILES:${PN} += "${nonarch_libdir}/rauc"
