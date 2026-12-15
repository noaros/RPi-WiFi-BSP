SUMMARY = "Package groups for the Raspberry Pi Wi-Fi access point"
LICENSE = "MIT"

# The Wi-Fi modules and firmware are for one machine
PACKAGE_ARCH = "${MACHINE_ARCH}"

inherit packagegroup

PACKAGES = "${PN}-wifi ${PN}-ap ${PN}-nat"

# Onboard Wi-Fi (Cypress CYW43455, brcmfmac driver). The image installs
# neither kernel modules nor firmware by itself, and the driver is a module.
# - kernel-module-brcmfmac: the driver; pulls in cfg80211 and brcmutil
# - kernel-module-brcmfmac-wcc: the driver's code for this chip's vendor.
#   brcmfmac loads it by name at runtime, so nothing pulls it in for us:
#   without it, brcmf_fwvid_request_module: mod=wcc: failed, and no wlan0
# - linux-firmware-rpidistro-bcm43455: the chip's firmware and the Pi's
#   brcmfmac settings (the firmware Raspberry Pi OS ships; its licence flag
#   is accepted in the rpi-ap distro)
# - wireless-regdb-static: which channels and power levels are allowed
# - iw: inspect and test the interface
SUMMARY:${PN}-wifi = "Onboard Wi-Fi driver, firmware and tools"
RDEPENDS:${PN}-wifi = "\
    kernel-module-brcmfmac \
    kernel-module-brcmfmac-wcc \
    linux-firmware-rpidistro-bcm43455 \
    wireless-regdb-static \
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
