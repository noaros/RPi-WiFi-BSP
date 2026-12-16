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
# as it boots. This one first checks that the access point is up, and marks
# the slot bad and reboots if not (files/rauc-mark-good.init).
FILESEXTRAPATHS:prepend := "${THISDIR}/files:"
RDEPENDS:${PN}-mark-good += "iw iptables"
