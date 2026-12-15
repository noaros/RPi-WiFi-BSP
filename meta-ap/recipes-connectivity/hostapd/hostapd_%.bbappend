# Replace hostapd's example configuration with this project's, filling in the
# Wi-Fi passphrase from AP_PASSPHRASE (passed in by kas from the environment;
# see kas.yml). The passphrase is never in a committed file.

FILESEXTRAPATHS:prepend := "${THISDIR}/files:"
SRC_URI += "file://hostapd.conf"

# The default init script starts hostapd at boot (update-rc.d "defaults",
# S20), after networking (S01) has put the address on wlan0.

do_install[postfuncs] += "ap_install_hostapd_conf"
# Rebuild when the passphrase changes
do_install[vardeps] += "AP_PASSPHRASE"

python ap_install_hostapd_conf() {
    import os
    passphrase = d.getVar('AP_PASSPHRASE') or ''
    # WPA2 passphrase: 8 to 63 printable ASCII characters
    if not (8 <= len(passphrase) <= 63 and all(32 <= ord(c) <= 126 for c in passphrase)):
        bb.fatal("AP_PASSPHRASE must be set in the environment to 8 to 63 "
                 "printable ASCII characters (see kas.yml)")
    with open(os.path.join(d.getVar('WORKDIR'), 'hostapd.conf')) as f:
        conf = f.read()
    dest = d.getVar('D') + d.getVar('sysconfdir') + '/hostapd.conf'
    with open(dest, 'w') as f:
        f.write(conf.replace('@AP_PASSPHRASE@', passphrase))
    # Only root may read the passphrase
    os.chmod(dest, 0o600)
}
