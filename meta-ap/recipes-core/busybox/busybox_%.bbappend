# Add a configuration for busybox's DHCP server. Poky packages its init script
# (busybox-udhcpd) but no /etc/udhcpd.conf, without which the script exits
# with an error.
FILESEXTRAPATHS:prepend := "${THISDIR}/files:"
SRC_URI += "file://udhcpd.conf"

do_install:append() {
    install -m 0644 ${WORKDIR}/udhcpd.conf ${D}${sysconfdir}/udhcpd.conf
}

FILES:${PN}-udhcpd += "${sysconfdir}/udhcpd.conf"
CONFFILES:${PN}-udhcpd += "${sysconfdir}/udhcpd.conf"
