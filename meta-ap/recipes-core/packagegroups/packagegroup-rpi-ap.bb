SUMMARY = "Package groups for the Raspberry Pi Wi-Fi access point"
LICENSE = "MIT"

# The NAT kernel modules are named for one machine's kernel
PACKAGE_ARCH = "${MACHINE_ARCH}"

inherit packagegroup

PACKAGES = "${PN}-wifi ${PN}-ap ${PN}-nat ${PN}-update"

# Wi-Fi tools. The driver, firmware and regulatory database are board
# support, installed by the rpi4-ap machine (meta-rpi-ap-bsp).
# - iw: inspect and test the interface
SUMMARY:${PN}-wifi = "Wi-Fi tools"
RDEPENDS:${PN}-wifi = "\
    iw \
"

# Access point (configured by this layer's bbappends):
# - hostapd: runs the access point on wlan0
# - busybox-udhcpd: the init script for busybox's DHCP server, which hands
#   out addresses to clients
SUMMARY:${PN}-ap = "Access point and DHCP server"
RDEPENDS:${PN}-ap = "\
    hostapd \
    busybox-udhcpd \
"

# NAT from the access point to eth0 (rules in this layer's interfaces file):
# - iptables: sets the rules (poky's recipe ships only a systemd unit for
#   them, and this distro uses sysvinit)
# - the kernel modules the rules need, listed because the image installs no
#   modules by itself and iptables' own recommendations miss some on kernel
#   6.6: MASQUERADE is xt_MASQUERADE (not ipt_MASQUERADE), and the
#   "-m conntrack" match is xt_conntrack
SUMMARY:${PN}-nat = "NAT from the access point to Ethernet"
RDEPENDS:${PN}-nat = "\
    iptables \
    kernel-module-iptable-nat \
    kernel-module-iptable-filter \
    kernel-module-xt-masquerade \
    kernel-module-xt-conntrack \
"

# Updates over the network (signed RAUC bundles, see rpi-ap-bundle):
# - rauc: installs a bundle into the slot not running; brings its
#   configuration (rauc-conf), fw_setenv for U-Boot, and rauc-mark-good,
#   which keeps a new slot only if the access point comes up
# - rpi-ap-updater: asks the update server for a newer version and installs
#   it, with no one on the Pi. Downloads with busybox wget.
SUMMARY:${PN}-update = "Signed A/B updates with RAUC, found and installed by the Pi"
RDEPENDS:${PN}-update = "\
    rauc \
    rpi-ap-updater \
"
