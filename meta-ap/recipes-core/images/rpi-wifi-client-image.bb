SUMMARY = "Raspberry Pi Wi-Fi client"
DESCRIPTION = "Joins a Wi-Fi network at boot and keeps itself updated over \
it. The rpi-wifi-client distro's image; its only network is Wi-Fi."
LICENSE = "MIT"

inherit core-image

# As rpi-ap-image, less the access point and NAT, plus wpa_supplicant:
# - packagegroup-core-boot, os-release: as rpi-ap-image
# - packagegroup-rpi-ap-wifi: iw
# - wpa-supplicant: joins the Wi-Fi network (/etc/wpa_supplicant.conf);
#   busybox udhcpc gets the address (/etc/network/interfaces)
# - packagegroup-rpi-ap-update: RAUC and the updater, as on the access point;
#   its health check (rauc-mark-good) checks the Wi-Fi link here
IMAGE_INSTALL = "\
    packagegroup-core-boot \
    os-release \
    packagegroup-rpi-ap-wifi \
    wpa-supplicant \
    packagegroup-rpi-ap-update \
    ${CORE_IMAGE_EXTRA_INSTALL} \
"

# The same test tools as rpi-ap-image (see there), so kas.yml's wifi-test
# image feature is valid for both images
FEATURE_PACKAGES_wifi-test = "iperf3"

IMAGE_LINGUAS = ""

# As rpi-ap-image: no file type database. And only wpa_supplicant itself,
# not what poky's recipe recommends: wpa_cli, wpa_passphrase (the passphrase
# is hashed at build time) and plugins. wpa_supplicant links to libdbus, which
# recommends the D-Bus daemon (dbus-1); it would start at boot and bring
# shadow, sulogin and libexpat, but wpa_supplicant runs here without D-Bus.
BAD_RECOMMENDATIONS += "\
    shared-mime-info \
    dbus-1 \
    wpa-supplicant-cli \
    wpa-supplicant-passphrase \
    wpa-supplicant-plugins \
"

IMAGE_ROOTFS_SIZE ?= "8192"
