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

Started and done Dec 14, 2026

Plan: build the pinned `core-image-minimal` with `kas build kas.yml`, write the `.wic.bz2` image from `build/tmp/deploy/images/raspberrypi4-64/` to an SD card with `bmaptool`, and boot the Pi 4 from it. Turn on the UART (`ENABLE_UART = "1"` in `kas.yml`) so the boot can be watched and the shell reached over a USB-serial adapter on GPIO 14/15, without needing a monitor or network. No Wi-Fi or other packages yet: this only proves the toolchain, kernel and boot firmware work on the real board.

Done when: the image builds with no errors, the Pi boots it to a `root` login on the serial console, and `uname -a` shows the `linux-raspberrypi` kernel on `aarch64`.

Commands, in the order run, and why:

1. `which kas kas-container docker podman bmaptool`, `nproc`, `free -g`, `df -h .`: see what the build host has before starting. kas is not installed on the host, but Docker and `bmaptool` are, and the `ghcr.io/siemens/kas/kas:4.8` image from iteration 1 is still pulled, so kas runs in that container. The host has 16 threads, 14 GB of RAM and 75 GB free: enough disk for `core-image-minimal`, but RAM is tight for 16 parallel compiler jobs, so the build is capped at 8 (`BB_NUMBER_THREADS=8`, `PARALLEL_MAKE="-j 8"`).
2. Added `ENABLE_UART = "1"` to `kas.yml` (new `uart` block in `local_conf_header`): meta-raspberrypi then writes `enable_uart=1` to `config.txt` and starts a login on the serial port, so the Pi can be watched and used over a USB-serial adapter with no monitor or network.
3. Check that BitBake sees these settings before spending hours on a build:
   ```
   docker run --rm -u root \
     -v "$PWD":/work -v ~/yocto-cache/downloads:/downloads -v ~/yocto-cache/sstate-cache:/sstate \
     -e USER_ID=$(id -u) -e GROUP_ID=$(id -g) -e DL_DIR=/downloads -e SSTATE_DIR=/sstate \
     -e BB_NUMBER_THREADS=8 -e PARALLEL_MAKE="-j 8" \
     -w /work ghcr.io/siemens/kas/kas:4.8 \
     shell kas.yml -c 'bitbake -e core-image-minimal | grep -E "^(ENABLE_UART|BB_NUMBER_THREADS|PARALLEL_MAKE|DL_DIR|SSTATE_DIR|IMAGE_FSTYPES|SERIAL_CONSOLES)="'
   ```
   - `-v "$PWD":/work` and `-w /work`: the container builds this checkout; `build/` lands in it, as on the host.
   - The two cache mounts with `DL_DIR` and `SSTATE_DIR`: inside the container `${TOPDIR}/../../yocto-cache` would point outside the mount and be lost with the container, so the caches are mounted and named in the environment, which overrides the `?=` lines in `kas.yml` (as its comment says).
   - `-u root` with `USER_ID`/`GROUP_ID`: the image's entrypoint needs root to make a `builder` user with the host's IDs, then drops to it, so built files belong to the host user. Without `-u root` it fails with `groupmod: Permission denied`.
   - `--rm`: nothing is kept in the container; everything is in the mounts.

   Result (18 s): `ENABLE_UART="1"`, `SERIAL_CONSOLES="115200;ttyS0"`, `BB_NUMBER_THREADS="8"`, `PARALLEL_MAKE="-j 8"`, `DL_DIR="/downloads"`, `SSTATE_DIR="/sstate"`, and `IMAGE_FSTYPES` includes `wic.bz2 wic.bmap`, the SD card image and its block map for `bmaptool`.
4. The build: the same `docker run` line with `build kas.yml` in place of `shell ...`, output saved to `build/kas-build.log` (in `build/`, so not committed) to read back after. The first try, wrapped in `/usr/bin/time -v` to also record peak memory, failed at once: GNU `time` is not installed on this host. Rerun with the shell's built-in `time`, which gives only the elapsed time.

   Result: done in 30 min 2 s, exit code 0, no warnings or errors. All 3729 tasks succeeded, 1913 of them restored from shared state instead of rebuilt: the sstate summary showed a 47% match (825 of 1754 tasks), from the cache that another Yocto project on this host had already filled. Disk use went from 44 GB to 82 GB; `build/` is 29 GB.
5. `ls -lL build/tmp/deploy/images/raspberrypi4-64/`: find what the build made. The SD card image `core-image-minimal-raspberrypi4-64.rootfs.wic.bz2` (28 MB compressed) with its `.wic.bmap`, the kernel `Image` (Linux 6.6.63 from `linux-raspberrypi`), and the GPU firmware in `bootfiles/`.
6. Check the serial console made it into the image, not only into the BitBake variables:
   - `grep -n uart bootfiles/config.txt`: `enable_uart=1` is set, so the firmware turns on the UART on GPIO 14/15.
   - `cat bootfiles/cmdline.txt`: the kernel gets `console=serial0,115200`, so boot messages go to the UART.
   - `grep ttyS0 .../rootfs/etc/inittab` (in the image's work folder): a `getty` runs on `ttyS0` at 115200, so a login prompt appears there.
   - The `.wic.bmap` gives an image of 181 MB of which only 69 MB (16970 blocks of 4 KiB) hold data: `bmaptool` writes just those, faster than `dd` writing the whole image.
   - `grep '^root' .../rootfs/etc/passwd`: check root can log in. It could not: the password field was `*`, a locked account. Poky's sample `local.conf` adds `debug-tweaks` (an empty root password) for development, but kas writes its own `local.conf` without those sample defaults.
7. Added a `login` block to `kas.yml` with `EXTRA_IMAGE_FEATURES += "allow-empty-password empty-root-password allow-root-login"`: root logs in with no password. These three features are what `debug-tweaks` turns on for logins, named one by one so nothing else comes with them. This is for development only, and is marked in `kas.yml` to be replaced by a real password before the Pi runs as an access point.
8. The same `build kas.yml` again, output in `build/kas-build-2.log`. Result: 41 s, no warnings or errors, only 11 of 3729 tasks rerun (the root filesystem and the images made from it). `/etc/passwd` now has `root::0:0:...`, an empty password.
9. `lsblk -o NAME,SIZE,MODEL,MOUNTPOINTS` with the SD card in a USB card reader on the laptop: find the card's device. It is `/dev/sda` (29.7 GiB, a 32 GB card, with three partitions left from an earlier image, none mounted); `sdb` (0 B) is the reader's empty second slot, and `nvme0n1` is the laptop's own drive. The first time, `lsblk` then showed no `sda` at all: the kernel log (`journalctl -k`) showed a plain `USB disconnect` of the reader, which had come loose. Plugged back in, it was `sda` again.
10. Write the image to the card:
    ```
    sudo bmaptool copy build/tmp/deploy/images/raspberrypi4-64/core-image-minimal-raspberrypi4-64.rootfs.wic.bz2 /dev/sda
    ```
    `bmaptool` finds the `.wic.bmap` next to the image by itself, unpacks the `.bz2` on the fly and writes only the mapped blocks. `sudo` because it writes a whole disk device, which also replaces the old partitions. Result: 66.3 MiB of 172.4 MiB written in 3.4 s, then synced.
11. Wired a 3.3 V FTDI FT232R USB-serial adapter to the Pi's 40-pin header: adapter GND to pin 6, adapter RX to pin 8 (GPIO 14, the Pi's TX), adapter TX to pin 10 (GPIO 15, the Pi's RX). Pin 1 is at the end of the header away from the USB and Ethernet ports, and even pins are in the row along the board's edge. The adapter's power pin is left off: the Pi takes its power from USB-C. On the laptop the adapter is `/dev/ttyUSB0` (driver `ftdi_sio`).
12. Opened the serial console before powering on, so the boot is seen from its first line:
    ```
    picocom -b 115200 /dev/ttyUSB0
    ```
    Then moved the SD card from the laptop to the Pi and plugged in USB-C power. The Pi has no storage of its own for an OS: its EEPROM bootloader only looks for one on the SD card, USB or the network. On the first power-on the card was still in the laptop, so the bootloader found nothing and the console stayed silent.
13. At the `raspberrypi4-64 login:` prompt, logged in as `root` with no password, and ran `uname -a`.

Result: the Pi booted the image to a root shell on the serial console, about 4 s after the kernel started. `uname -a` gives `Linux raspberrypi4-64 6.6.63-v8 #1 SMP PREEMPT ... aarch64 GNU/Linux`, the `linux-raspberrypi` kernel on 64-bit ARM, built by this image's GCC 13.5.0. The boot log shows a Raspberry Pi 4 Model B Rev 1.5, all 4 CPUs started, and the root filesystem mounted from `mmcblk0p2`.

Found in the boot log, for later iterations:
- This board has 1 GB of RAM, of which 512 MiB is reserved for the GPU and camera (the CMA pool), leaving about 390 MB for Linux. Shrinking that pool is worth doing on a headless access point.
- The Wi-Fi chip shows up (`mmc1: new high speed SDIO card`), but the image has no Wi-Fi driver firmware, so there is no `wlan0`: `ip: SIOCGIFFLAGS: No such device` while setting up network interfaces. That is the next iteration's first job.
- The clock reads `Fri Mar 9 12:34:56 UTC 2018`: the Pi has no battery-backed clock and the image has no NTP client, so the time is wrong until something sets it.
