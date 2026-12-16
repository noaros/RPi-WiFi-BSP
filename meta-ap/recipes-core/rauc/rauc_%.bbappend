# RAUC on the access point.
#
# Only the command line tool: no D-Bus service (the image runs sysvinit and
# has no D-Bus; without the service, "rauc install" does the install itself),
# no streaming or HTTP download (the bundle is downloaded first, with wget),
# no JSON output and no GPT support (the SD card uses MBR). nocreate: the
# Pi installs bundles, it does not make them.
PACKAGECONFIG = "nocreate"

# squashfs-tools is not needed to install: the kernel mounts the bundle
RRECOMMENDS:${PN}:remove = "squashfs-tools"

# rauc-mark-good, run last at boot: meta-rauc's marks the slot good as soon
# as it boots. This one first checks that the product works, and marks the
# slot bad and reboots if not: the access point (files/rauc-mark-good.init),
# or for the Wi-Fi client, the Wi-Fi link
# (files/rpi-wifi-client/rauc-mark-good.init).
FILESEXTRAPATHS:prepend := "${THISDIR}/files:"
MARK_GOOD_RDEPENDS = "iw iptables"
MARK_GOOD_RDEPENDS:rpi-wifi-client = "iw"
# Both use new-slot.sh, which comes with the configuration (rauc-conf); rauc
# itself only recommends that
RDEPENDS:${PN}-mark-good += "${MARK_GOOD_RDEPENDS} virtual-rauc-conf"
