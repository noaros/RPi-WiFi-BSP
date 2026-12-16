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
    packagegroup-rpi-ap-update \
    ${CORE_IMAGE_EXTRA_INSTALL} \
"

# Test tools, only in images built with the "wifi-test" image feature (see
# kas.yml): iperf3, to measure the access point's Wi-Fi throughput. Its server
# is started by hand, never at boot. Defining FEATURE_PACKAGES_<name> makes
# <name> a valid image feature, as core-image does for tools-debug.
FEATURE_PACKAGES_wifi-test = "iperf3"

IMAGE_LINGUAS = ""

# glib (which RAUC uses) recommends shared-mime-info, the database of file
# types for desktop applications, which brings libxml2 and libstdc++ with it.
# Nothing on the access point looks up file types.
BAD_RECOMMENDATIONS += "shared-mime-info"

# As core-image-minimal: the root filesystem is at least 8 MiB
IMAGE_ROOTFS_SIZE ?= "8192"
