# /etc/wpa_supplicant.conf for the Wi-Fi client (distro rpi-wifi-client): the
# network it joins. The network's name and passphrase are never in a
# committed file: kas passes WIFI_CLIENT_SSID and WIFI_CLIENT_PSK from the
# environment (see kas-wifi-client.yml), and this stops the build with an
# error if they are not set. The access point's image does not install
# wpa_supplicant, so its build never runs this.
#
# The passphrase is not written to the Pi: it is turned into the 256-bit key
# WPA2 uses (PBKDF2-HMAC-SHA1 over the passphrase, with the network's name as
# salt, 4096 rounds, as wpa_passphrase does), and the name is written in hex,
# which wpa_supplicant accepts for any name.

do_install[postfuncs] += "client_install_wpa_supplicant_conf"
# Rebuild when the network changes
do_install[vardeps] += "WIFI_CLIENT_SSID WIFI_CLIENT_PSK"

python client_install_wpa_supplicant_conf() {
    import hashlib, os
    ssid = (d.getVar('WIFI_CLIENT_SSID') or '').encode()
    psk = d.getVar('WIFI_CLIENT_PSK') or ''
    if not 1 <= len(ssid) <= 32:
        bb.fatal("WIFI_CLIENT_SSID must be set in the environment to the "
                 "network's name, 1 to 32 bytes (see kas-wifi-client.yml)")
    # WPA2 passphrase: 8 to 63 printable ASCII characters
    if not (8 <= len(psk) <= 63 and all(32 <= ord(c) <= 126 for c in psk)):
        bb.fatal("WIFI_CLIENT_PSK must be set in the environment to 8 to 63 "
                 "printable ASCII characters (see kas-wifi-client.yml)")
    key = hashlib.pbkdf2_hmac('sha1', psk.encode(), ssid, 4096, 32).hex()
    dest = d.getVar('D') + d.getVar('sysconfdir') + '/wpa_supplicant.conf'
    with open(dest, 'w') as f:
        f.write("# The network the Pi joins (meta-ap's wpa-supplicant bbappend)\n"
                "# Regulatory domain, as the access point's (hostapd.conf)\n"
                "country=US\n"
                "network={\n"
                "\tssid=%s\n"
                "\tpsk=%s\n"
                "\tkey_mgmt=WPA-PSK\n"
                "}\n" % (ssid.hex(), key))
    # Only root may read the key
    os.chmod(dest, 0o600)
}
