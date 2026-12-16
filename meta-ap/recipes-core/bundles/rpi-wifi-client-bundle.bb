SUMMARY = "RAUC update bundle for the Raspberry Pi Wi-Fi client"
DESCRIPTION = "rpi-wifi-client-image's root filesystem, packed and signed \
for RAUC to install into the slot the Pi is not running from."
LICENSE = "MIT"

inherit bundle

# A Pi installs the bundle only if this matches its system.conf
RAUC_BUNDLE_COMPATIBLE = "${RAUC_SYSTEM_COMPATIBLE}"
# The version, checked against the running system's by the Pi's pre-install
# handler; the image's /etc/os-release has the same (VERSION_ID)
RAUC_BUNDLE_VERSION = "${DISTRO_VERSION}"
RAUC_BUNDLE_DESCRIPTION = "${DISTRO_NAME} ${DISTRO_VERSION}"

# verity: the bundle is a squashfs image with a dm-verity hash tree, which
# the signature covers, so every block is checked as it is read
RAUC_BUNDLE_FORMAT = "verity"

RAUC_BUNDLE_SLOTS = "rootfs"
RAUC_SLOT_rootfs = "rpi-wifi-client-image"
RAUC_SLOT_rootfs[fstype] = "ext4"

# The signing key and certificate are never committed: kas passes their
# paths from the environment (see kas.yml), and the bundle class stops with
# an error if they are not set.
RAUC_KEY_FILE ?= ""
RAUC_CERT_FILE ?= ""
