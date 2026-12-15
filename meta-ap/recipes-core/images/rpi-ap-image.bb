SUMMARY = "Raspberry Pi Wi-Fi access point"
DESCRIPTION = "Boots straight into a WPA2 access point on the onboard Wi-Fi \
and routes its clients to the internet over Ethernet."
LICENSE = "MIT"

inherit core-image

# - packagegroup-core-boot: the minimum to boot (init, busybox, udev, the
#   kernel and the machine's essential packages), as in core-image-minimal
# - os-release: /etc/os-release, naming the distro and its version (from
#   DISTRO_NAME and DISTRO_VERSION); core-image-minimal does not install it
IMAGE_INSTALL = "\
    packagegroup-core-boot \
    os-release \
    packagegroup-rpi-ap-wifi \
    packagegroup-rpi-ap-ap \
    packagegroup-rpi-ap-nat \
    ${CORE_IMAGE_EXTRA_INSTALL} \
"

IMAGE_LINGUAS = ""

# As core-image-minimal: the root filesystem is at least 8 MiB
IMAGE_ROOTFS_SIZE ?= "8192"
