# RPi-WiFi-BSP

## Goal

Build a custom embedded Linux image (board support package) for the Raspberry Pi with Buildroot or Yocto. The Pi boots straight into a Wi-Fi access point that also monitors the network, showing connected clients, signal strength, channel usage and throughput on a small web dashboard.

## Log

Iterations in order, oldest first. Each is a small piece of the goal above.

### 1. Pin the Yocto layers

Started and done Dec 14, 2026

Plan: a `kas.yml` pinning poky and meta-raspberrypi to scarthgap (5.0 LTS) commits, building a plain `core-image-minimal` for now. Other layers (meta-openembedded for hostapd and dnsmasq) come in the iteration that first needs them.

Machine: `raspberrypi4-64` (the board is a Raspberry Pi 4 Model B; 64-bit, since its Cortex-A72 cores support it).

Done when: `kas checkout` fetches every layer at its pinned commit, and every layer is compatible with scarthgap with its dependencies present.

Result: both repos checked out at their pinned commits (38 s in the `ghcr.io/siemens/kas/kas:4.8` container), and both layers passed both checks. poky's `meta` and `meta-poky` and `meta-raspberrypi` all list `scarthgap` in `LAYERSERIES_COMPAT`, each depends only on `core`, and meta-raspberrypi has `conf/machine/raspberrypi4-64.conf`. Checked-out layers and `build/` are in `.gitignore`.
