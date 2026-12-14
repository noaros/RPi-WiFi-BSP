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

Those checks read `layer.conf` directly, so BitBake then checked the same in `kas shell kas.yml -c "bitbake-layers show-layers && bitbake -p"` (20 s, no build). It loaded all three layers (`raspberrypi` priority 9, `core` and `yocto` priority 5) and parsed all 961 recipes with no errors or warnings (1923 targets, 76 skipped). `bitbake -e` shows `MACHINE="raspberrypi4-64"`, `TARGET_ARCH="aarch64"`, `TUNE_FEATURES="aarch64 crc cortexa72"` and the kernel `linux-raspberrypi`.

### 2. Build and boot the minimal image

Started Dec 14, 2026

Plan: build the pinned `core-image-minimal` with `kas build kas.yml`, write the `.wic.bz2` image from `build/tmp/deploy/images/raspberrypi4-64/` to an SD card with `bmaptool`, and boot the Pi 4 from it. Turn on the UART (`ENABLE_UART = "1"` in `kas.yml`) so the boot can be watched and the shell reached over a USB-serial adapter on GPIO 14/15, without needing a monitor or network. No Wi-Fi or other packages yet: this only proves the toolchain, kernel and boot firmware work on the real board.

Done when: the image builds with no errors, the Pi boots it to a `root` login on the serial console, and `uname -a` shows the `linux-raspberrypi` kernel on `aarch64`.
