SUMMARY = "Finds and installs updates for the Raspberry Pi Wi-Fi access point"
DESCRIPTION = "Asks an update server for a newer version at boot and then at \
every interval, and installs it with RAUC. A version that RAUC refuses or \
that is rolled back is never tried again."
LICENSE = "MIT"
LIC_FILES_CHKSUM = "file://${COMMON_LICENSE_DIR}/MIT;md5=0835ade698e0bcf8506ecda2f7b4f302"

SRC_URI = "\
    file://rpi-ap-updater \
    file://rpi-ap-updater.init \
    file://rpi-ap-updater.conf \
"
S = "${WORKDIR}"

# The update server's URL is not committed: kas passes UPDATE_URL from the
# environment (see kas.yml), as it does the Wi-Fi passphrase.
UPDATE_URL ?= ""
# Seconds between checks: 1 hour. kas.yml sets less for development.
RPI_AP_UPDATE_INTERVAL ?= "3600"

inherit update-rc.d

# Last at boot, after rauc-mark-good (also S99, and before it by name)
INITSCRIPT_NAME = "rpi-ap-updater"
INITSCRIPT_PARAMS = "start 99 2 3 4 5 . stop 20 0 1 6 ."

do_install[vardeps] += "UPDATE_URL RPI_AP_UPDATE_INTERVAL"

do_install() {
    case "${UPDATE_URL}" in
    http://*|https://*) ;;
    *) bbfatal "UPDATE_URL must be set in the environment to the update server's http:// or https:// URL (see kas.yml)" ;;
    esac
    install -d ${D}${sbindir} ${D}${sysconfdir}/init.d
    install -m 0755 ${WORKDIR}/rpi-ap-updater ${D}${sbindir}/rpi-ap-updater
    install -m 0755 ${WORKDIR}/rpi-ap-updater.init ${D}${sysconfdir}/init.d/rpi-ap-updater
    sed -e 's#@UPDATE_URL@#${UPDATE_URL}#' -e 's#@MACHINE@#${MACHINE}#' \
        -e 's#@INTERVAL@#${RPI_AP_UPDATE_INTERVAL}#' \
        ${WORKDIR}/rpi-ap-updater.conf > ${D}${sysconfdir}/rpi-ap-updater.conf
    chmod 0644 ${D}${sysconfdir}/rpi-ap-updater.conf
}

# The machine name is in its configuration
PACKAGE_ARCH = "${MACHINE_ARCH}"

# rauc installs; fw_printenv (with rauc) tells whether this slot was marked bad
RDEPENDS:${PN} = "rauc"
