#!/bin/bash
# Measure the access point's Wi-Fi throughput from a laptop (NetworkManager).
#
# Usage: scripts/wifi-throughput.sh LABEL OUTDIR
#
# Joins the access point with the NetworkManager connection RPi-WiFi-BSP
# (made once, with autoconnect off), runs three 10 s iperf3 TCP runs each way
# against the iperf3 server on the Pi (192.168.4.1) and a 20-packet ping, saves
# the results in OUTDIR, then rejoins whatever connection the Wi-Fi interface
# had before, even if a step fails. Prints the middle result of each direction.
#
# If SERIAL is set (e.g. /dev/ttyUSB0, already set up with stty and logged
# elsewhere), it also asks the Pi for "iw dev wlan0 station dump" during the
# second download run, so the link's bit rates are read under load.

set -u
label=$1
out=$2
server=192.168.4.1
ifc=$(nmcli -t -f DEVICE,TYPE dev | awk -F: '$2 == "wifi" { print $1; exit }')
home=$(nmcli -t -f NAME,DEVICE con show --active | awk -F: -v d="$ifc" '$2 == d { print $1; exit }')

back() {
    [ -n "$home" ] && nmcli --wait 30 con up id "$home" > /dev/null 2>&1
}
trap back EXIT

mkdir -p "$out"
nmcli dev wifi rescan ifname "$ifc" 2> /dev/null
sleep 5
if ! nmcli --wait 40 con up id RPi-WiFi-BSP ifname "$ifc" > "$out/$label-join.txt" 2>&1; then
    echo "$label: could not join the access point" >&2
    cat "$out/$label-join.txt" >&2
    exit 1
fi
sleep 3
# The laptop's view of the link: channel, frequency, rate, signal
nmcli -t -f ACTIVE,SSID,CHAN,FREQ,RATE,SIGNAL dev wifi list ifname "$ifc" --rescan no \
    | grep '^yes:' > "$out/$label-link.txt"

for i in 1 2 3; do
    iperf3 -c $server -t 10 -O 2 -J > "$out/$label-up-$i.json"
    if [ "$i" = 2 ] && [ -n "${SERIAL:-}" ]; then
        ( sleep 6; printf 'iw dev wlan0 station dump\r' > "$SERIAL" ) &
    fi
    iperf3 -c $server -t 10 -O 2 -R -J > "$out/$label-down-$i.json"
    wait
done
ping -c 20 $server > "$out/$label-ping.txt"

python3 -I - "$out" "$label" <<'EOF'
import json, re, statistics, sys
out, label = sys.argv[1:]
def rate(d, i):
    with open(f"{out}/{label}-{d}-{i}.json") as f:
        j = json.load(f)
    if "error" in j:
        return None
    return j["end"]["sum_received"]["bits_per_second"] / 1e6
for d in ("down", "up"):
    r = [rate(d, i) for i in (1, 2, 3)]
    ok = [x for x in r if x is not None]
    mid = f"{statistics.median(ok):.1f}" if ok else "-"
    print(f"{label} {d}: middle {mid} Mbit/s, runs " + ", ".join("-" if x is None else f"{x:.1f}" for x in r))
ping = open(f"{out}/{label}-ping.txt").read()
loss = re.search(r"(\d+(?:\.\d+)?)% packet loss", ping)
rtt = re.search(r"= ([\d.]+)/([\d.]+)/([\d.]+)/", ping)
print(f"{label} ping: loss {loss.group(1) if loss else '?'}%, "
      + (f"min/avg/max {rtt.group(1)}/{rtt.group(2)}/{rtt.group(3)} ms" if rtt else "no replies"))
link = open(f"{out}/{label}-link.txt").read().strip().split(":")
if len(link) >= 6:
    print(f"{label} laptop link: channel {link[2]}, {link[3]}, {link[4]}, signal {link[5]}%")
EOF
