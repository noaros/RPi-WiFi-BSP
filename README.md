# RPi-WiFi-BSP

## Goal

Build a custom embedded Linux image (board support package) for the Raspberry Pi 4 with Yocto. The Pi boots straight into a Wi-Fi access point that routes its clients to the internet over Ethernet. The build is laid out the way a product's is: its own machine, derived from `raspberrypi4-64`, with its own kernel configuration and device tree changes; and its own distro, image recipe and package groups. The access point's Wi-Fi throughput is measured and tuned (power save, band, channel width), with the results recorded. The image updates itself over the network: the Pi checks an update server for a newer signed RAUC bundle, downloads it, installs it to the root filesystem slot it is not running from (A/B), and goes back to the previous slot when the new one fails to boot or fails its checks. The same updates also work over Wi-Fi, shown with a second product on the same board, a Wi-Fi client, which keeps a new slot only if it can still join its network.

## Results

All of the goal is done and tested on the board. Each point links to the iteration that shows it, with every command run and its result.

- **Access point.** The Pi boots straight into a WPA2 access point on 5 GHz, channel 36, 80 MHz (hostapd, busybox udhcpd), and routes its clients to the internet over Ethernet with iptables NAT. A phone joins, gets an address and loads web pages. ([4](#4-broadcast-an-access-point), [5](#5-route-clients-to-the-internet))
- **Product layout.** The board is its own machine, `rpi4-ap`, derived from `raspberrypi4-64`, with its own kernel configuration fragment (sound, Bluetooth and media off, IPv6 built in) and device tree change (`disable-bt`, so the serial console is on the PL011 UART). The Wi-Fi driver and firmware come with the machine. The product is its own distro, `rpi-ap`, with a trimmed feature list, its own image recipe and package groups. Compared with meta-raspberrypi's machine as is, the image went from 27.4 to 26.5 MB, kernel module packages from 1807 to 1295, and the memory reserved for the GPU from 512 to 64 MiB. ([6](#6-give-the-image-its-own-distro-image-recipe-and-package-groups), [7](#7-give-the-image-its-own-machine))
- **Wi-Fi throughput, measured and tuned.** iperf3 between the Pi and a laptop about 2 m away, the middle of three 10-second TCP runs, in Mbit/s ([8](#8-measure-and-tune-the-access-points-wi-fi-throughput)):

  | Band, channel | Width | Pi sending (download) | Pi receiving (upload) |
  |---|---|---|---|
  | 2.4 GHz, 6 | 20 MHz | 57 | 56 |
  | 5 GHz, 36 | 20 MHz | 69 | 76 |
  | 5 GHz, 36 | 40 MHz | 101 | 105 |
  | 5 GHz, 36 | 80 MHz | 103 | 104 |

  Turning power save off made no difference. Above 40 MHz the limit is the SDIO bus between the Pi and its Wi-Fi chip (4 bits at 41.7 MHz), not the radio, whose link ran at 433 Mbit/s. The image uses 80 MHz, with 40 MHz as the fallback if the band gets crowded.
- **Signed A/B updates with rollback.** The SD card has two root filesystem slots. U-Boot picks the slot to boot, and RAUC installs a signed bundle into the slot not running (a 21 MB bundle in about 6 s). A new slot is kept only if it boots and passes a health check (the access point is up and NAT is in place), else the Pi goes back to the old slot. Tested: a good update, three refused bundles (wrong key, wrong product, older version), a slot that fails its check, and a slot whose kernel cannot start init. ([9](#9-update-the-image-over-the-network-with-rauc-ab-slots-and-rollback))
- **Updates the Pi finds by itself.** The Pi polls an update server, downloads a newer bundle, installs it and reboots, with nothing typed on it. A refused or rolled-back version is recorded and never downloaded again. ([10](#10-let-the-pi-find-and-install-updates-by-itself))
- **Updates over Wi-Fi, and a second product.** A Wi-Fi client product, built from the same machine and layers (`kas-wifi-client.yml`), updates itself over Wi-Fi and keeps a new slot only if it can still join its network. A bundle with a wrong Wi-Fi passphrase was rejected and rolled back. The check judges only a newly installed slot and waits, without limit, while its network is out of range, so a power cut that also takes down the router does not throw away a good slot. ([11](#11-update-over-wi-fi), [12](#12-judge-only-a-new-slot-and-do-not-blame-it-for-a-missing-network))

### Layout

- `kas.yml`: the access point build: Yocto scarthgap (5.0 LTS), with poky, meta-raspberrypi, meta-oe and meta-rauc each pinned to a commit. `kas-wifi-client.yml`: the Wi-Fi client, built on `kas.yml`.
- `meta-rpi-ap-bsp/`: the board: machine `rpi4-ap`, kernel fragment, U-Boot and its boot script, the A/B partition layout (`wic/rpi-ap-dual.wks`), RAUC's slot configuration.
- `meta-ap/`: the products: distros `rpi-ap` and `rpi-wifi-client`, their images, package groups, update bundles, the access point and client configuration, the health checks and the updater.
- `scripts/`: `wifi-throughput.sh` (the throughput tests) and `publish-update.sh` (puts a bundle on the update server).

### Build

```
kas build kas.yml
```

`kas build kas-wifi-client.yml` builds the Wi-Fi client. The log ran kas 4.8 from its container, `ghcr.io/siemens/kas/kas:4.8`; [iteration 2](#2-build-and-boot-the-minimal-image) has the full `docker run` line. Nothing secret is committed, so the build takes these from the environment and stops if one is missing: `AP_PASSPHRASE` (the access point's Wi-Fi passphrase), `RAUC_KEY_FILE` and `RAUC_CERT_FILE` (the key and certificate that sign update bundles), `UPDATE_URL` (the update server), and for the client `WIFI_CLIENT_SSID` and `WIFI_CLIENT_PSK`. The SD card image is in `build/tmp/deploy/images/rpi4-ap/`; write it with `bmaptool copy`.

### Known limits

This is a development build, not a shippable one:
- Root logs in with no password, and there is no NTP, so the clock is wrong after every boot.
- Updates come over plain HTTP from a fixed address built into the image; the signature on each bundle is what protects them. There is no secure boot, so the check that refuses older versions is policy, not protection. The signing key is a file on the build machine.
- The boot partition (device trees, `config.txt`) is never updated.
- The Wi-Fi client's network is fixed at build time, and a network that does not advertise its name counts as out of range.
- Clients of the access point get IPv4 only, and use public DNS servers directly.

## Log

Iterations in order, oldest first. Each is a small piece of the goal above.

### 1. Pin the Yocto layers

Started and done Dec 14, 2026

Plan: a `kas.yml` pinning poky and meta-raspberrypi to scarthgap (5.0 LTS) commits, building a plain `core-image-minimal` for now. Other layers (meta-openembedded for hostapd and dnsmasq) come in the iteration that first needs them.

Machine: `raspberrypi4-64` (the board is a Raspberry Pi 4 Model B; 64-bit, since its Cortex-A72 cores support it).

Done when: `kas checkout` fetches every layer at its pinned commit, and every layer is compatible with scarthgap with its dependencies present.

#### Problems encountered

Three problems, in the order hit. None stopped the iteration, but the third meant the first "done" was weaker than it looked.

| # | Step | Symptom | Cause | Fix |
|---|------|---------|-------|-----|
| 1 | 1 | The Pi model was unknown, and plugging the Pi's USB-C into the laptop showed nothing: no new device in `lsusb`, no `/dev/ttyACM*` or `/dev/ttyUSB*`, no new network interface | A Pi 4's USB-C port is only a power input unless the image sets it up as a USB device, and the card in it had no such image | Identify the board by its ports instead (step 1). The boot log in iteration 2 later confirmed it: `Raspberry Pi 4 Model B Rev 1.5` |
| 2 | 3 | `which kas` finds nothing | kas is not installed on this host | Run kas from its official container, `ghcr.io/siemens/kas/kas:4.8`, with Docker, which is installed. The container also gives every build the same tools whatever the host has |
| 3 | 7 | The checks passed, but they only proved the layers' text files say the right things, not that BitBake accepts them | `grep` on `layer.conf` reads a few lines; BitBake also checks layer priorities, parses every recipe, and can fail on a recipe the greps never look at | Add a check by BitBake itself (step 8): list the layers, parse all recipes, print the machine settings |

Commands, in the order run, and why:

1. Identify the board, since the Pi model decides the Yocto machine and the Wi-Fi chip. With the Pi's USB-C plugged into the laptop:
   ```
   lsusb
   journalctl -k --since "-15 min" | grep -iE 'usb|tty|cdc|rndis'
   ls /dev/ttyACM* /dev/ttyUSB*
   ip -br link
   ```
   `lsusb` and the kernel log would show a Pi that presents itself as a USB device, `ttyACM`/`ttyUSB` a serial port, and `ip` a USB network interface. **Problem 1:** none appeared. Identified from the ports instead: USB-C power, two micro-HDMI, a headphone jack, and camera (CSI) and display (DSI) connectors. Only a Pi 4 has all of these: a Pi 3 and older have micro-USB power and one full-size HDMI, and a Pi 5 has no headphone jack.
2. Find the newest commit of each layer's scarthgap branch, to pin to:
   ```
   git ls-remote https://git.yoctoproject.org/poky refs/heads/scarthgap
   git ls-remote https://git.yoctoproject.org/meta-raspberrypi refs/heads/scarthgap
   ```
   `ls-remote` asks the server without cloning anything. Result: poky `0096c708…`, meta-raspberrypi `018d4446…`. scarthgap is Yocto 5.0, the current long-term support release, so it keeps getting fixes.
3. `which kas docker` and `ls ~/yocto-cache`: check the build tools. **Problem 2:** kas is not installed; Docker is. A shared download and shared-state cache already exists in `~/yocto-cache`, so later builds can reuse it.
4. Wrote `kas.yml`, the one file that describes the whole build:
   - `header: version: 14`: the kas config format version, which kas 4.8 reads.
   - `machine: raspberrypi4-64`, `distro: poky`, `target: core-image-minimal`: the board, poky's reference distro settings, and the smallest image that boots to a shell.
   - `local_conf_header` `cache` block: puts `DL_DIR` (downloaded sources) and `SSTATE_DIR` (shared state, built results BitBake can reuse) in `yocto-cache/` outside the checkout, since they grow to tens of GB. With `?=`, the environment can override them, which the container builds do.
   - `repos`: each layer with its URL, branch and pinned `commit`. The commit makes the sources the same on every build until it is edited here; the branch only says where it came from.
5. Wrote `.gitignore` with `build/`, `poky/` and `meta-raspberrypi/`: the layers are cloned by kas from the pins and the build output is regenerated, so neither belongs in this repo.
6. Fetch the layers at their pins:
   ```
   docker run --rm --user root -v "$PWD":/work -w /work \
     -e USER_ID=$(id -u) -e GROUP_ID=$(id -g) \
     ghcr.io/siemens/kas/kas:4.8 checkout kas.yml
   ```
   `checkout` only clones and checks out the repos and writes the build configuration, with no build. `--user root` with `USER_ID`/`GROUP_ID` lets the container's entrypoint make a user with the host's IDs, so the cloned files belong to the host user. Result: 38 s, mostly cloning poky; both repos checked out at their pinned commits.
7. Check the checkout against the done-when:
   - `git -C poky rev-parse HEAD` and the same for `meta-raspberrypi`: each repo is at its pinned commit.
   - `grep -h 'LAYERSERIES_COMPAT\|LAYERDEPENDS'` on the `conf/layer.conf` of `poky/meta`, `poky/meta-poky` and `meta-raspberrypi`: `LAYERSERIES_COMPAT` lists the Yocto releases a layer works with, and `LAYERDEPENDS` the layers it needs. All three list `scarthgap` (meta-raspberrypi lists `nanbield scarthgap`), and both `meta-poky` and `meta-raspberrypi` depend only on `core`, which is poky's `meta`.
   - `ls meta-raspberrypi/conf/machine/raspberrypi4-64.conf`: the machine named in `kas.yml` exists in the pinned layer.

   **Problem 3:** these only read text in the layers' config files.
8. Have BitBake check the same things, without building:
   ```
   docker run --rm --user root -v "$PWD":/work -w /work \
     -v ~/yocto-cache/downloads:/downloads -v ~/yocto-cache/sstate-cache:/sstate \
     -e USER_ID=$(id -u) -e GROUP_ID=$(id -g) -e DL_DIR=/downloads -e SSTATE_DIR=/sstate \
     ghcr.io/siemens/kas/kas:4.8 shell kas.yml -c \
     "bitbake-layers show-layers && bitbake -p && bitbake -e | grep -E '^(MACHINE|DISTRO|TUNE_FEATURES|TARGET_ARCH|PREFERRED_PROVIDER_virtual/kernel)='"
   ```
   - `shell kas.yml -c`: runs a command in the build environment kas sets up, instead of a build.
   - `bitbake-layers show-layers`: the layers BitBake actually loaded, with their priorities (a higher priority wins when two layers provide the same recipe).
   - `bitbake -p`: parse every recipe in every layer and stop. A recipe that is broken or incompatible with this release fails here.
   - `bitbake -e | grep`: the final value of the variables that decide what gets built for this board.
   - The cache mounts with `DL_DIR` and `SSTATE_DIR`: inside the container `TOPDIR` is `/work/build`, so `${TOPDIR}/../../yocto-cache` is `/yocto-cache` on the container's own filesystem, which `--rm` throws away. Instead, the caches are mounted and named in the environment.

Result: both repos checked out at their pinned commits (38 s in the `ghcr.io/siemens/kas/kas:4.8` container), and both layers passed both checks. poky's `meta` and `meta-poky` and `meta-raspberrypi` all list `scarthgap` in `LAYERSERIES_COMPAT`, each depends only on `core`, and meta-raspberrypi has `conf/machine/raspberrypi4-64.conf`. Checked-out layers and `build/` are in `.gitignore`.

BitBake then confirmed it (20 s, exit code 0, no build). It loaded all three layers (`raspberrypi` priority 9, `core` and `yocto` priority 5) and parsed all 961 recipes with no errors or warnings (1923 targets, 76 skipped). `bitbake -e` shows `MACHINE="raspberrypi4-64"`, `DISTRO="poky"`, `TARGET_ARCH="aarch64"`, `TUNE_FEATURES="aarch64 crc cortexa72"` (code compiled for the Pi 4's Cortex-A72 cores) and the kernel `linux-raspberrypi`.

### 2. Build and boot the minimal image

Started and done Dec 14, 2026

Plan: build the pinned `core-image-minimal` with `kas build kas.yml`, write the `.wic.bz2` image from `build/tmp/deploy/images/raspberrypi4-64/` to an SD card with `bmaptool`, and boot the Pi 4 from it. Turn on the UART (`ENABLE_UART = "1"` in `kas.yml`) so the boot can be watched and the shell reached over a USB-serial adapter on GPIO 14/15, without needing a monitor or network. No Wi-Fi or other packages yet: this only proves the toolchain, kernel and boot firmware work on the real board.

Done when: the image builds with no errors, the Pi boots it to a `root` login on the serial console, and `uname -a` shows the `linux-raspberrypi` kernel on `aarch64`.

#### Problems encountered

Five problems, in the order hit. The one that mattered most is the locked root account: the image built cleanly and booted, but nobody could have logged in.

| # | Step | Symptom | Cause | Fix |
|---|------|---------|-------|-----|
| 1 | 3 | The kas container exits at once: `groupmod: Permission denied`, `error: failed switching to "builder"` | The image's entrypoint must start as root to create a `builder` user with the host's user and group IDs, then drop to it | Start the container with `-u root` |
| 2 | 4 | The first build attempt ends in under a second: `/usr/bin/time: No such file or directory` | GNU `time` (for peak memory) is not installed on this host | Use the shell's built-in `time`, which reports only elapsed time |
| 3 | 6 | Root cannot log in to the built image: its password field in `/etc/passwd` is `*`, a locked account | kas writes its own `local.conf` and leaves out poky's sample default `debug-tweaks`, which gives root an empty password | Add `allow-empty-password empty-root-password allow-root-login` to `EXTRA_IMAGE_FEATURES` in `kas.yml` and rebuild (41 s). Development only: replace with a real password before the Pi is an access point |
| 4 | 9 | The SD card vanishes from `lsblk` between two runs | The USB card reader came loose (`USB disconnect` in `journalctl -k`) | Plug the reader back in and check the device name again before writing to it |
| 5 | 12 | Pi powered on, serial console completely silent | The SD card was still in the laptop's card reader. The Pi has no storage of its own for an OS, and its bootloader prints nothing to the serial port by default | Move the card to the Pi and power-cycle it (unplug and replug USB-C, as the Pi has no power button) |

Problem 3 was caught by checking the built root filesystem before flashing rather than after a failed login. Problem 5 shows that a silent console does not mean bad wiring: check the Pi's LEDs first (no flickering green LED means no card being read).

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
   - The two cache mounts with `DL_DIR` and `SSTATE_DIR`: inside the container `TOPDIR` is `/work/build`, so `${TOPDIR}/../../yocto-cache` is `/yocto-cache` on the container's own filesystem, which `--rm` throws away. Instead, the caches are mounted and named in the environment, which overrides the `?=` lines in `kas.yml` (as its comment says).
   - `-u root` with `USER_ID`/`GROUP_ID`: the image's entrypoint needs root to make a `builder` user with the host's IDs, then drops to it, so built files belong to the host user. **Problem 1:** without `-u root` it fails with `groupmod: Permission denied`.
   - `--rm`: nothing is kept in the container; everything is in the mounts.

   Result (18 s): `ENABLE_UART="1"`, `SERIAL_CONSOLES="115200;ttyS0"`, `BB_NUMBER_THREADS="8"`, `PARALLEL_MAKE="-j 8"`, `DL_DIR="/downloads"`, `SSTATE_DIR="/sstate"`, and `IMAGE_FSTYPES` includes `wic.bz2 wic.bmap`, the SD card image and its block map for `bmaptool`.
4. The build: the same `docker run` line with `build kas.yml` in place of `shell ...`, output saved to `build/kas-build.log` (in `build/`, so not committed) to read back after. **Problem 2:** the first try, wrapped in `/usr/bin/time -v` to also record peak memory, failed at once: GNU `time` is not installed on this host. Rerun with the shell's built-in `time`, which gives only the elapsed time.

   Result: done in 30 min 2 s, exit code 0, no warnings or errors. All 3729 tasks succeeded, 1913 of them restored from shared state instead of rebuilt: the sstate summary showed a 47% match (825 of 1754 tasks), from the cache that another Yocto project on this host had already filled. Disk use went from 44 GB to 82 GB; `build/` is 29 GB.
5. `ls -lL build/tmp/deploy/images/raspberrypi4-64/`: find what the build made. The SD card image `core-image-minimal-raspberrypi4-64.rootfs.wic.bz2` (28 MB compressed) with its `.wic.bmap`, the kernel `Image` (Linux 6.6.63 from `linux-raspberrypi`), and the GPU firmware in `bootfiles/`.
6. Check the serial console made it into the image, not only into the BitBake variables:
   - `grep -n uart bootfiles/config.txt`: `enable_uart=1` is set, so the firmware turns on the UART on GPIO 14/15.
   - `cat bootfiles/cmdline.txt`: the kernel gets `console=serial0,115200`, so boot messages go to the UART.
   - `grep ttyS0 .../rootfs/etc/inittab` (in the image's work folder): a `getty` runs on `ttyS0` at 115200, so a login prompt appears there.
   - The `.wic.bmap` gives an image of 181 MB of which only 69 MB (16970 blocks of 4 KiB) hold data: `bmaptool` writes just those, faster than `dd` writing the whole image.
   - `grep '^root' .../rootfs/etc/passwd`: check root can log in. **Problem 3:** it could not: the password field was `*`, a locked account. Poky's sample `local.conf` adds `debug-tweaks` (an empty root password) for development, but kas writes its own `local.conf` without those sample defaults.
7. Added a `login` block to `kas.yml` with `EXTRA_IMAGE_FEATURES += "allow-empty-password empty-root-password allow-root-login"`: root logs in with no password. These three features are what `debug-tweaks` turns on for logins, named one by one so nothing else comes with them. This is for development only, and is marked in `kas.yml` to be replaced by a real password before the Pi runs as an access point.
8. The same `build kas.yml` again, output in `build/kas-build-2.log`. Result: 41 s, no warnings or errors, only 11 of 3729 tasks rerun (the root filesystem and the images made from it). `/etc/passwd` now has `root::0:0:...`, an empty password.
9. `lsblk -o NAME,SIZE,MODEL,MOUNTPOINTS` with the SD card in a USB card reader on the laptop: find the card's device. It is `/dev/sda` (29.7 GiB, a 32 GB card, with three partitions left from an earlier image, none mounted); `sdb` (0 B) is the reader's empty second slot, and `nvme0n1` is the laptop's own drive. **Problem 4:** the next `lsblk` showed no `sda` at all: the kernel log (`journalctl -k`) showed a plain `USB disconnect` of the reader, which had come loose. Plugged back in, it was `sda` again.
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
    Then moved the SD card from the laptop to the Pi and plugged in USB-C power. The Pi has no storage of its own for an OS: its EEPROM bootloader only looks for one on the SD card, USB or the network. **Problem 5:** on the first power-on the card was still in the laptop, so the bootloader found nothing and the console stayed silent.
13. At the `raspberrypi4-64 login:` prompt, logged in as `root` with no password, and ran `uname -a`.

Result: the Pi booted the image to a root shell on the serial console, about 4 s after the kernel started. `uname -a` gives `Linux raspberrypi4-64 6.6.63-v8 #1 SMP PREEMPT ... aarch64 GNU/Linux`, the `linux-raspberrypi` kernel on 64-bit ARM, built by this image's GCC 13.5.0. The boot log shows a Raspberry Pi 4 Model B Rev 1.5, all 4 CPUs started, and the root filesystem mounted from `mmcblk0p2`.

Found in the boot log, for later iterations:
- This board has 1 GB of RAM, of which 512 MiB is reserved for the GPU and camera (the CMA pool), leaving about 390 MB for Linux. Shrinking that pool is worth doing on a headless access point.
- The Wi-Fi chip shows up (`mmc1: new high speed SDIO card`), but the image has no Wi-Fi driver firmware, so there is no `wlan0`: `ip: SIOCGIFFLAGS: No such device` while setting up network interfaces. That is the next iteration's first job.
- The clock reads `Fri Mar 9 12:34:56 UTC 2018`: the Pi has no battery-backed clock and the image has no NTP client, so the time is wrong until something sets it.

### 3. Bring up the Wi-Fi interface

Started and done Dec 15, 2026

Plan: get `wlan0` working on the Pi 4's onboard Cypress CYW43455 chip. The iteration 2 build shows two things missing, not one:
- The driver: `brcmfmac` and the wireless stack it needs (`cfg80211`) are built as kernel modules (`CONFIG_BRCMFMAC=m`, `CONFIG_CFG80211=m`), but the image has no `/lib/modules` at all. meta-raspberrypi asks for `kernel-modules` and the Wi-Fi firmware in `MACHINE_EXTRA_RRECOMMENDS`, but only `packagegroup-base` installs that list, and `core-image-minimal` installs only `packagegroup-core-boot`.
- The firmware: the chip loads its own firmware from `/lib/firmware` when the driver starts, and the image has none.

So add to `kas.yml`, in `IMAGE_INSTALL`: `kernel-module-brcmfmac` (which pulls in `cfg80211` and the other modules it depends on), `linux-firmware-rpidistro-bcm43455` (the firmware and its settings file), `wireless-regdb-static` (the regulatory database `cfg80211` reads for which channels and power levels are allowed) and `iw` (to see and test the interface). The firmware recipe carries `LICENSE_FLAGS = "synaptics-killswitch"`, so BitBake will refuse it until that flag is added to `LICENSE_FLAGS_ACCEPTED`; read the license first. Only these named modules, not all of `kernel-modules`, to keep the image small. No access point yet: hostapd and dnsmasq come from meta-openembedded in a later iteration.

Done when: the image builds with no errors; on the Pi, the boot log shows `brcmfmac` loading the CYW43455 firmware with no errors; `ip link` lists `wlan0`; `iw list` shows `AP` among the supported interface modes; and `iw dev wlan0 scan` finds nearby networks (logged as a count only, with no network names or addresses).

#### Problems encountered

Three problems, in the order hit. The first is the one that mattered: the plan named the driver module but not the second module it loads by name, so the first image booted with the driver loaded and still no `wlan0`.

| # | Step | Symptom | Cause | Fix |
|---|------|---------|-------|-----|
| 1 | 9 | Firmware found, then `brcmf_fwvid_request_module: mod=wcc: failed 256` and `brcmf_attach failed`; no `wlan0` | Since kernel 6.x `brcmfmac` keeps each chip vendor's code in its own module (`brcmfmac-wcc`, `-cyw`, `-bca`) and loads it by name at runtime, so the package manager does not know `brcmfmac` needs it | Add `kernel-module-brcmfmac-wcc` to `IMAGE_INSTALL`, rebuild (35 s) and flash again |
| 2 | 10 | The first command typed after logging in ran with its first letter missing: `-sh: name: not found` for `uname` | After login the shell sends a terminal-size query; the characters sent straight after it are read as the reply | Send an empty line first and wait a second before each command |
| 3 | 10, 14 | `ip -br link` and `head -4` print BusyBox usage text instead of results | The image's `ip` and `head` are BusyBox, which lack `-br` and the `-N` short form | Use `ip link \| grep` and `grep -m2` instead |

Problem 1 was caught by reading the boot log line by line rather than only checking for a login prompt: the driver loaded (`lsmod` showed it), so a check for the module alone would have passed.

Commands, in the order run, and why:

1. Read the firmware's licence before accepting its flag: `meta-raspberrypi/docs/ipcompliance.md` explains the flag, and the licence text is `debian/copyright` in the firmware source, downloaded at the recipe's pinned `SRCREV` (its md5 matches the recipe's `LIC_FILES_CHKSUM`). The CYW43455 files (`cypress/cyfmac43455*`, `brcmfmac43455*`) are under the Cypress licence: binary redistribution allowed, for use with Cypress chips only. The Synaptics licence the flag is named after, which ends without notice on any breach (the "killswitch"), covers the 43436 and 43456 files, which `linux-firmware-rpidistro-bcm43455` does not install. The flag gates the whole recipe, so it is accepted anyway; poky's own `linux-firmware-bcm43455` needs no flag but is not what meta-raspberrypi uses for the Pi.
2. Added a `wifi` block to `kas.yml` (`local_conf_header`):
   - `LICENSE_FLAGS_ACCEPTED += "synaptics-killswitch"`: lets BitBake build the firmware recipe.
   - `IMAGE_INSTALL:append` with `kernel-module-brcmfmac`, `linux-firmware-rpidistro-bcm43455`, `wireless-regdb-static` and `iw`: the driver (which pulls in `cfg80211` and `brcmutil`), the firmware, the regulatory database and the tool to test with. Named packages, not all of `kernel-modules`, to keep the image small.
3. Check BitBake sees the settings, the same `docker run ... shell kas.yml -c` line as iteration 2 step 3 with:
   ```
   bitbake -e core-image-minimal | grep -E "^(LICENSE_FLAGS_ACCEPTED|IMAGE_INSTALL)="
   bitbake -e linux-firmware-rpidistro | grep -E "^CYFMAC43455_SDIO_FIRMWARE="
   ```
   Result (20 s): `LICENSE_FLAGS_ACCEPTED=" synaptics-killswitch"`, `IMAGE_INSTALL` with the four packages after `packagegroup-core-boot`, and `CYFMAC43455_SDIO_FIRMWARE="minimal"`. That last one only sets the generic `cypress/cyfmac43455-sdio.bin`; step 5 shows what the Pi 4 actually gets.
4. The build: the iteration 2 `docker run ... build kas.yml` line, output in `build/kas-build-3.log`. Result: 49 s, exit code 0, no warnings or errors; 102 of 3819 tasks run, the rest restored from shared state. The SD card image is now 39 MB compressed (28 MB in iteration 2).
5. Check the built root filesystem (`build/tmp/work/raspberrypi4_64-poky-linux/core-image-minimal/1.0/rootfs`) before flashing:
   - `find lib/modules -name '*.ko*'`: `brcmfmac`, `brcmutil`, `cfg80211`, `rfkill`. Iteration 2's image had no `lib/modules` at all.
   - `ls -l lib/firmware/brcm lib/firmware/cypress`: the Pi 4's own names, `brcmfmac43455-sdio.raspberrypi,4-model-b.{bin,clm_blob,txt}`, with the `.bin` linking to `cyfmac43455-sdio-standard.bin`. So the Pi 4 loads the standard firmware variant; `minimal` is only the fallback for boards without their own link.
   - `etc/modprobe.d/rpi-brcmfmac.conf` (Raspberry Pi's driver options: `roamoff=1 feature_disable=0x282000`), `lib/firmware/regulatory.db` and `usr/sbin/iw` are all there.
6. `lsblk -o NAME,SIZE,MODEL,TRAN,RM,MOUNTPOINTS` with the SD card in the USB reader: `/dev/sda`, 29.7 GiB, removable, with the iteration 2 image's two partitions and nothing mounted. Then wrote the image, as in iteration 2:
   ```
   sudo bmaptool copy build/tmp/deploy/images/raspberrypi4-64/core-image-minimal-raspberrypi4-64.rootfs.wic.bz2 /dev/sda
   ```
   Result: 92.9 MiB of 219.2 MiB written in 4.9 s.
7. With the card in the Pi and the FTDI adapter wired as in iteration 2, recorded the serial port to a file before powering on, so the whole boot is kept and can be searched:
   ```
   stty -F /dev/ttyUSB0 115200 raw -echo -echoe -echok cs8 -cstopb -parenb
   cat /dev/ttyUSB0 > build/serial-3.log
   ```
   `stty` sets the port to the console's 115200 baud, 8 data bits, no parity, one stop bit, and `raw` passes bytes through unchanged. Commands were then sent with `printf '...\r' > /dev/ttyUSB0` and their output read back from the log, instead of typing into `picocom`.
8. Powered on and searched the log: `grep -aiE 'brcmfmac|cfg80211|wlan|firmware|login:'`.
9. **Problem 1:** the driver found the chip and chose the right firmware name, then failed:
   ```
   brcmfmac: brcmf_fw_alloc_request: using brcm/brcmfmac43455-sdio for chip BCM4345/6
   brcmfmac: brcmf_fwvid_request_module: mod=wcc: failed 256
   ieee80211 phy0: brcmf_attach: brcmf_fwvid_attach failed
   ```
   `ls build/tmp/work/raspberrypi4_64-poky-linux/linux-raspberrypi/6.6.63+git/packages-split | grep brcm`: the kernel build splits the vendor code into `kernel-module-brcmfmac-wcc`, `-cyw` and `-bca`. The log names `wcc`, so only that one is needed.
10. Logged in as `root` and ran `uname -r`, `ls` of the `brcmfmac` module folder, `lsmod | grep -E "brcm|cfg80211"` and `ip link`, to record the failure before changing anything. `brcmfmac`, `brcmutil`, `cfg80211` and `rfkill` were loaded, only `brcmfmac.ko.xz` was in the module folder, and `ip link` listed `lo` and `eth0` only. **Problem 2** and **Problem 3** both showed up here.
11. Added `kernel-module-brcmfmac-wcc` to the `wifi` block in `kas.yml`, with a comment saying why it must be named. Sent `poweroff` over serial so the root filesystem is unmounted cleanly (`reboot: Power down`) before unplugging.
12. Rebuilt (`build/kas-build-4.log`): 35 s, no warnings or errors, 12 of 3819 tasks run. `brcmfmac-wcc.ko.xz` is now in the root filesystem. Checked `lsblk` again (still `/dev/sda`, now with the step 6 image on it) and wrote the card the same way: 92.9 MiB in 5.2 s.
13. Powered on again. The firmware now starts:
    ```
    brcmfmac: brcmf_c_process_txcap_blob: no txcap_blob available (err=-2)
    brcmfmac: brcmf_c_preinit_dcmds: Firmware: BCM4345/6 wl0: Aug 29 2023 01:47:08 version 7.45.265 (28bca26 CY) FWID 01-b677b91b
    ```
    The `txcap_blob` line is informational: that optional transmit-power file is not in the package, and the driver carries on without it.
14. Logged in and checked the done-when:
    - `ip link | grep -E "^[0-9]+:"`: `lo`, `eth0` and `3: wlan0`.
    - `iw dev`: `phy#0`, interface `wlan0`, type `managed`.
    - `iw list`, its "Supported interface modes" section: `IBSS`, `managed`, `AP`, `P2P-client`, `P2P-GO`, `P2P-device`.
    - `iw reg get`: `country 00: DFS-UNSET`, the world regulatory domain, since no country is set yet.
15. Scanned, printing counts only so no network names or addresses reach the log:
    ```
    ip link set wlan0 up && sleep 2 && iw dev wlan0 scan > /tmp/scan
    echo "exit=$? bss=$(grep -c ^BSS /tmp/scan) 2.4GHz=$(grep -cE "freq: 24[0-9]{2}" /tmp/scan) 5GHz=$(grep -cE "freq: 5[0-9]{3}" /tmp/scan)"
    ```
    Result: `exit=0 bss=4 2.4GHz=3 5GHz=1`. The scan file was deleted afterwards, and the Pi shut down with `poweroff`.

Result: the image builds with no errors; at boot `brcmfmac` loads the CYW43455 firmware 7.45.265 with no errors; `wlan0` exists; `iw list` shows `AP` mode; and a scan finds 4 networks on both 2.4 and 5 GHz. The image now has the Wi-Fi driver, its vendor module, the Pi's firmware, the regulatory database and `iw`.

Found in this iteration, for later ones:
- The boot still prints `ip: SIOCGIFFLAGS: No such device` while configuring interfaces, now with `wlan0` present, so iteration 2 was wrong to blame the missing `wlan0`. `/etc/network/interfaces` has no `auto wlan0`; its `auto /en*=eth` line is a likely source, not yet checked.
- The regulatory domain is unset (`country 00`), which limits channels and transmit power. An access point needs the country set.
- `brcmfmac` turns power save on when `wlan0` comes up (`power save enabled`). An access point usually wants it off.
- The CMA reservation and the wrong clock from iteration 2 are unchanged.

### 4. Broadcast an access point

Started and done Dec 15, 2026

Plan: make the Pi a WPA2 access point that a phone can join and get an address from. No routing to Ethernet and no dashboard yet. Three pieces:
- **hostapd** runs the access point. It is in meta-openembedded's `meta-oe` layer (`hostapd_2.10`), so add meta-openembedded to `kas.yml`, pinned to a scarthgap commit, with only `meta-oe` enabled. dnsmasq is not used yet: its layer, `meta-networking`, also needs `meta-python`, and busybox's `udhcpd` does the DHCP job with nothing extra (poky's busybox already has `CONFIG_UDHCPD=y`).
- **A static address on `wlan0`** (`192.168.4.1/24`) and a DHCP range for clients (`192.168.4.10` to `.50`). Replace poky's `/etc/network/interfaces` with our own. This also checks iteration 3's lead on `ip: SIOCGIFFLAGS: No such device`: if it comes from the `auto /en*=eth` line, it goes away with that line.
- **Our own layer, `meta-ap/`, in this repo**, to install the config files: a `hostapd.bbappend` (with `hostapd.conf`), an `init-ifupdown.bbappend` (with `interfaces`) and a `udhcpd.conf` for busybox. `hostapd.conf` sets the SSID, 2.4 GHz channel 6 with 802.11n, WPA2-PSK, and `country_code=US` with `ieee80211d=1`, which also sets the regulatory domain left unset in iteration 3.

The Wi-Fi passphrase must not be committed. `hostapd.conf` gets it from a BitBake variable, `AP_PASSPHRASE`, which kas passes in from the environment (`env:` in `kas.yml`); the recipe stops the build with an error if it is not set or is shorter than WPA's 8 characters. It ends up only in the image and in `build/`, which git ignores, and the log will never print it.

Done when: the image builds with no errors; at boot hostapd starts on `wlan0` with no errors and `iw reg get` shows `country US`; `iw dev wlan0 info` shows type `AP` on channel 6; a phone joins the network and gets an address in the DHCP range; and from the Pi, `iw dev wlan0 station dump` lists one station and pinging the phone's address succeeds (logged with the station's MAC address left out).

#### Problems encountered

Two problems, both small, and both in how the checks were run rather than in the image. The image worked on its first boot.

| # | Step | Symptom | Cause | Fix |
|---|------|---------|-------|-----|
| 1 | 15 | Waiting for the login prompt with `tail -f build/serial-4.log \| grep -m1 'login:'` timed out after 90 s, although the prompt had arrived | The prompt `raspberrypi4-64 login: ` has no newline after it, and `grep` matches only whole lines | Read the log itself instead of waiting for a line; the prompt was there |
| 2 | 18 | `dumpleases -f /var/run/udhcpd.leases`: `can't open ... No such file or directory`, with a phone connected, so no address to ping | busybox `udhcpd` keeps leases in memory and writes the file only every `auto_time` seconds (7200 by default) or on `SIGUSR1` | `killall -USR1 udhcpd` to write it now. Setting `auto_time` lower in `udhcpd.conf` is left for the dashboard iteration, which will read the leases |

Commands, in the order run, and why:

1. Checked meta-openembedded's scarthgap branch before choosing the AP stack: a shallow clone (`git clone --depth 1 -b scarthgap https://git.openembedded.org/meta-openembedded`) into a scratch folder outside the repo, then `find` for the recipes and `grep LAYERDEPENDS` on each layer's `conf/layer.conf`. `hostapd_2.10.bb` is in `meta-oe`, which depends only on `core`. `dnsmasq_2.90.bb` is in `meta-networking`, which needs `core meta-python openembedded-layer`. In poky, `grep UDHCPD poky/meta/recipes-core/busybox/busybox/defconfig` gives `CONFIG_UDHCPD=y`, and `busybox.inc` packages its init script as `busybox-udhcpd` (reading `/etc/udhcpd.conf`) but no config file. So DHCP comes from busybox, and only `meta-oe` is added.
2. `git ls-remote https://git.openembedded.org/meta-openembedded refs/heads/scarthgap`: the branch head, `4cfdccb464215941c86909ed2539908d6e264adb`, which became the pin.
3. Checked how the boot order puts these pieces together, in iteration 3's built root filesystem (`ls etc/rc5.d etc/rcS.d`) and the recipes: `networking` (ifupdown) starts at `S01` in runlevel 5, after `udev` (`S04` in `rcS`) has loaded the Wi-Fi driver. hostapd's and udhcpd's init scripts use update-rc.d's `defaults`, `S20`. So `wlan0` has its address before either starts, which udhcpd needs.
4. Wrote the layer, `meta-ap/`:
   - `conf/layer.conf`: collection `ap`, priority 10, compatible with `scarthgap`, depending on `core` and `openembedded-layer` (meta-oe).
   - `recipes-connectivity/hostapd/`: `files/hostapd.conf` and `hostapd_%.bbappend`. The config: `wlan0` with the `nl80211` driver, SSID `RPi-WiFi-BSP`, `country_code=US` with `ieee80211d=1`, 2.4 GHz channel 6 with 802.11n and WMM, and WPA2-PSK with CCMP only. The bbappend adds a Python function after `do_install` (`do_install[postfuncs]`) that checks `AP_PASSPHRASE` is 8 to 63 printable ASCII characters (WPA2's rule) and stops the build otherwise. It then writes the config to `/etc/hostapd.conf` with the passphrase filled in and mode `0600`, so only root can read it. `do_install[vardeps] += "AP_PASSPHRASE"` makes a new passphrase rerun the task instead of reusing shared state.
   - `recipes-core/init-ifupdown/`: `files/interfaces` and a bbappend that only adds its folder to `FILESEXTRAPATHS`, so this file replaces poky's. It keeps `lo` and `eth0` (DHCP) and adds `auto wlan0` with `192.168.4.1/24`. Poky's `auto /en*=eth` line and its unused interfaces are left out.
   - `recipes-core/busybox/`: `files/udhcpd.conf` and a bbappend that installs it into the `busybox-udhcpd` package. Range `192.168.4.10` to `.50`, leases in `/var/run` (RAM), subnet mask and lease time only. No router or DNS option yet, since the Pi does not route anywhere.
5. Edited `kas.yml`: a `meta-openembedded` repo pinned at step 2's commit with only `meta-oe`, a `this` repo (no URL: kas uses this repo) with the `meta-ap` layer, an `ap` block adding `hostapd busybox-udhcpd` to `IMAGE_INSTALL`, and `env: AP_PASSPHRASE: null`, so kas passes the variable from the environment to BitBake only when it is set. Added `meta-openembedded/` to `.gitignore`.
6. Made a random 20-character passphrase in a file outside the repo, readable only by its owner, so it can never be committed:
   ```
   umask 077 && mkdir -p ~/.config/rpi-wifi-bsp
   tr -dc 'A-Za-z0-9' < /dev/urandom | head -c 20 > ~/.config/rpi-wifi-bsp/ap-passphrase
   ```
   Every build command from here starts with `export AP_PASSPHRASE="$(cat ~/.config/rpi-wifi-bsp/ap-passphrase)"` and adds a bare `-e AP_PASSPHRASE` to `docker run`, so docker copies it from the environment and the value never appears on a command line (where `ps` would show it).
7. Fetched the new layer with the iteration 1 `docker run ... checkout kas.yml` line. Result: 12 s, meta-openembedded checked out at `4cfdccb`.
8. Checked BitBake sees everything, with the iteration 2 `docker run ... shell kas.yml -c` line (plus `-e AP_PASSPHRASE`) running:
   ```
   bitbake-layers show-layers
   bitbake -e hostapd | grep -E "^AP_PASSPHRASE=" | awk '{print "AP_PASSPHRASE set, length", length($0)-length("AP_PASSPHRASE=\"\"")}'
   bitbake -e core-image-minimal | grep -E "^IMAGE_INSTALL="
   bitbake-layers show-appends | grep -A2 -E "^(hostapd|busybox|init-ifupdown)"
   ```
   The `awk` prints only the passphrase's length, never the value. Result (28 s): five layers loaded (`openembedded-layer` 5, `raspberrypi` 9, `core` 5, `yocto` 5, `ap` 10); `AP_PASSPHRASE set, length 20`; `IMAGE_INSTALL` has `hostapd busybox-udhcpd` along with iteration 3's packages; and all three bbappends apply (busybox's after poky's own `meta-poky` one).
9. The build: the iteration 2 `docker run ... build kas.yml` line with `-e AP_PASSPHRASE`, output in `build/kas-build-5.log`. Result: 41 s, exit code 0, no warnings or errors; 67 of 3836 tasks run, the rest restored from shared state (82% match). The SD card image is 40 MB compressed (39 MB in iteration 3).
10. Checked the built root filesystem (`build/tmp/work/raspberrypi4_64-poky-linux/core-image-minimal/1.0/rootfs`) before flashing:
    - `usr/sbin/hostapd` and `hostapd_cli` are there, with the libraries hostapd needs, `libnl-3`, `libnl-genl-3`, `libssl` and `libcrypto`.
    - `etc/hostapd.conf` has mode `-rw-------`. Its settings, printed with comments and the `wpa_passphrase` line filtered out, are the ones from step 4. A `grep -c` for the exact passphrase line counted 1, so the value was filled in.
    - `etc/network/interfaces` is meta-ap's, and `etc/udhcpd.conf` is there.
    - `ls etc/rc5.d`: `S01networking`, `S20busybox-udhcpd`, `S20hostapd`, so both start at boot, after networking.
    - `grep -rl` for the passphrase over `meta-ap`, `kas.yml`, `README.md` and `.git`: no match, so it is in no file the repo holds.
11. Checked the passphrase guard: the `shell kas.yml -c 'bitbake -c install hostapd'` line without `AP_PASSPHRASE`, output in `build/kas-nopass.log`. Result: exit code 1 with `ERROR: hostapd-2.10-r0 do_install: AP_PASSPHRASE must be set in the environment to 8 to 63 printable ASCII characters (see kas.yml)`.

12. The flash, with the Pi, serial adapter and SD card reader connected. Rebuilt first, the same build line (output in `build/kas-build-6.log`): all 3836 tasks restored from shared state, so step 11's failed `hostapd` task left nothing behind. `lsblk -o NAME,SIZE,MODEL,TRAN,RM,MOUNTPOINTS`: the card is `/dev/sda` again (29.7 GiB, removable, iteration 3's two partitions, nothing mounted). Wrote it as before:
    ```
    sudo bmaptool copy build/tmp/deploy/images/raspberrypi4-64/core-image-minimal-raspberrypi4-64.rootfs.wic.bz2 /dev/sda
    ```
    Result: 95.1 MiB of 224.4 MiB written in 5.2 s.
13. Recorded the serial port as in iteration 3 step 7 (`stty` then `cat /dev/ttyUSB0 > build/serial-4.log`), then powered on.
14. The boot, from `Configuring network interfaces` on:
    ```
    udhcpc: no lease, forking to background
    brcmfmac: brcmf_cfg80211_set_power_mgmt: power save enabled
    done.
    starting Busybox UDHCP Server: udhcpd... done.
    Starting HOSTAP Daemon: wlan0: interface state UNINITIALIZED->COUNTRY_UPDATE
    hostapd.
    ```
    The firmware loaded as in iteration 3, before networking started, so `wlan0` was there in time for its address. `udhcpc` waits about 10 s for a DHCP answer on `eth0`, which has no cable, then goes to the background. iteration 3's `ip: SIOCGIFFLAGS: No such device` is gone, so it did come from poky's `auto /en*=eth` line, which meta-ap's `interfaces` leaves out. The green LED stays off once booted: it shows SD card activity, not power.
15. Waited for the login prompt. **Problem 1:** the wait timed out although the prompt was there.
16. Logged in as `root` over serial (commands sent with `printf '...\r' > /dev/ttyUSB0`, as in iteration 3) and checked the access point:
    - `ps | grep -E "hostapd|udhcpd"`: `/usr/sbin/udhcpd /etc/udhcpd.conf` and `/usr/sbin/hostapd /etc/hostapd.conf -B` both running.
    - `iw reg get`: `global` is `country US: DFS-FCC` (iteration 3 had `country 00`). `phy#0` still shows `country 99: DFS-UNSET`: brcmfmac leaves channel rules to the chip's firmware, which keeps its own table. Channel 6 is allowed under both.
    - `iw dev wlan0 info`: `ssid RPi-WiFi-BSP`, `type AP`, `channel 6 (2437 MHz), width: 20 MHz`.
    - `ip addr show wlan0`: `inet 192.168.4.1/24`, state `UP,LOWER_UP`.
    - `hostapd_cli status`: `state=ENABLED`, `channel=6`, `freq=2437`, `num_sta[0]=0`.
17. Joined `RPi-WiFi-BSP` from a phone with the passphrase. Then, from the Pi, printing counts and fields only, so no MAC address reaches the log:
    - `iw dev wlan0 station dump | grep -cE "^Station"`: `1`.
    - `iw dev wlan0 station dump | grep -E "signal:|tx bitrate|rx bitrate|connected time|authorized|WMM"`: `authorized: yes` (the WPA2 handshake finished), `WMM/WME: yes`, `rx bitrate: 65.0 MBit/s` (802.11n's top single-stream 20 MHz rate), `tx bitrate: 1.0 MBit/s`, `connected time: 52 seconds`. brcmfmac reports no signal strength here.
    - `hostapd_cli all_sta | grep -cE "^([0-9a-f]{2}:){5}"`: `1`, so hostapd lists the same station.
18. Found the phone's address from udhcpd's leases. **Problem 2:** `dumpleases` found no lease file. Then:
    ```
    killall -USR1 udhcpd
    IP=$(dumpleases -f /var/run/udhcpd.leases | awk "NR>1{print \$2}")
    ping -c 4 $IP | tail -2
    ```
    Result: `leases=1 ip=192.168.4.10`, the first address in the range, and `4 packets transmitted, 4 packets received, 0% packet loss`, round trip 24.7 / 71.6 / 114.8 ms (min / avg / max).

Result: the image builds with no errors; at boot hostapd starts on `wlan0` with no errors and the regulatory domain is `country US`; `wlan0` is an access point on channel 6 with `192.168.4.1/24`; a phone joined with WPA2 and got `192.168.4.10` from udhcpd; and from the Pi, `iw dev wlan0 station dump` lists one authorized station, which answers all 4 pings. The Wi-Fi passphrase is in no file in the repo.

Found in this iteration, for later ones:
- Ping times of 25 to 115 ms are slow for a phone next to the Pi. `brcmfmac` still turns power save on when `wlan0` comes up (iteration 3), and in AP mode that delays frames. Turning it off (`iw dev wlan0 set power_save off`) should be tried with a before-and-after ping.
- The `tx bitrate` of 1 MBit/s is likely the rate of the last frame sent (probably a management frame), not the link's real rate; worth reading again under traffic when measuring throughput.
- udhcpd writes its lease file only every 2 hours: a dashboard listing clients needs a lower `auto_time` or `SIGUSR1` first.
- The phone reports no internet: there is no router or DNS option, and no NAT to `eth0`. That is the next step for the access point itself.
- From earlier iterations, unchanged: the CMA reservation, the wrong clock, and root with an empty password (which matters more now that the Pi is on a network, though no login service such as SSH listens on it yet).

### 5. Route clients to the internet

Started and done Dec 15, 2026

Plan: give the access point's clients internet through the Pi's Ethernet port, so a phone on `RPi-WiFi-BSP` stops reporting "no internet". The Pi's `eth0` goes by cable to the home router and keeps getting its address by DHCP, as now. No dashboard yet. Four pieces:
- **NAT with iptables.** The kernel already builds what is needed as modules (`CONFIG_NF_NAT`, `CONFIG_IP_NF_NAT`, `CONFIG_IP_NF_TARGET_MASQUERADE`, `CONFIG_NF_CONNTRACK`, all `=m`), and `iptables_1.8.10` is in poky, so no new layer. nftables is left out: on scarthgap it is in `meta-networking`, which also needs `meta-python`. Add `iptables` to the image, and list the netfilter kernel modules explicitly if iptables' `RRECOMMENDS` does not pull them all in (`core-image-minimal` installs no modules by itself, as iteration 3 found).
- **Turn on forwarding and add the rules at boot.** poky's iptables recipe ships only a systemd unit, and this image uses sysvinit, so meta-ap does it: `up` lines on `wlan0` in its `interfaces` file set `net.ipv4.ip_forward=1` and add one `MASQUERADE` rule for traffic leaving `eth0` from `192.168.4.0/24`, plus `FORWARD` rules that accept `wlan0` to `eth0` and only established replies back.
- **Router and DNS for clients.** `udhcpd.conf` gets `option router 192.168.4.1` and `option dns` pointing at public resolvers (`1.1.1.1` and `9.9.9.9`). A DNS forwarder on the Pi (dnsmasq) is left for later, with the `meta-networking` decision.
- **An easier Wi-Fi passphrase.** Replace the random 20-character one in `~/.config/rpi-wifi-bsp/ap-passphrase` with an easy-to-type one before the build. It stays outside the repo and out of this log, as before.

Before flashing, check that the home network's subnet is not also `192.168.4.0/24`, which would clash with `wlan0` (logged as "different" or "the same", not the subnet itself).

Done when: the image builds with no errors; at boot `eth0` gets an address by DHCP and `wlan0` still comes up as the access point; `cat /proc/sys/net/ipv4/ip_forward` is `1`; `iptables -t nat -L POSTROUTING -v -n` shows the `MASQUERADE` rule; a phone joins with the new passphrase, gets an address with the Pi as its router, no longer reports "no internet" and loads a web page; and the rule's packet counter has gone up. Nothing that identifies the home network (its addresses, the router's) goes in the log.

#### Problems encountered

Two problems, neither in the image: one with the USB connections on the laptop, one with a BusyBox command option. The NAT worked on its first boot.

| # | Step | Symptom | Cause | Fix |
|---|------|---------|-------|-----|
| 1 | 9 | Starting the serial recording failed at once with `stty: /dev/ttyUSB0: No such file or directory`, although the port had been there before the flash | The serial adapter's USB connection to the laptop had dropped while the SD card was moved; `lsusb` showed no FTDI device and the kernel logged none. A switched USB extension on the card reader added to the confusion: power-cycling it reconnected the reader, not the adapter | Reconnect the adapter, then check with `ls /dev/ttyUSB*` (and the kernel log's `FTDI USB Serial Device converter now attached to ttyUSB0`) before starting the recording |
| 2 | 15 | `iptables -L FORWARD -v -n \| head -1`: `head: invalid option -- '1'` | BusyBox `head` does not take the old `-NUMBER` form | `head -n 1` |

Commands, in the order run, and why:

1. Checked what NAT needs from the kernel, in iteration 4's kernel build (`grep` on its `.config`): `CONFIG_NF_CONNTRACK`, `CONFIG_NF_NAT`, `CONFIG_IP_NF_IPTABLES`, `CONFIG_IP_NF_NAT`, `CONFIG_IP_NF_FILTER`, `CONFIG_IP_NF_TARGET_MASQUERADE` and `CONFIG_NETFILTER_XT_MATCH_CONNTRACK` are all `=m`, so nothing to change in the kernel, only modules to install. `find poky meta-openembedded/meta-oe -name 'iptables*.bb' -o -name 'nftables*.bb'`: only `poky/meta/recipes-extended/iptables/iptables_1.8.10.bb`; nftables is in `meta-networking`, which is not used (iteration 4).
2. Read the iptables recipe's packaging. It installs only a systemd unit to load rules at boot, which this sysvinit image does not run. Its `RRECOMMENDS` lists kernel modules, but two of the names do not exist in kernel 6.6 (`kernel-module-ipt-masquerade`, `kernel-module-nf-conntrack-ipv4`), and `xt_conntrack`, which the "replies only" rule needs, is not listed. Listing the kernel's module packages (`find` for `kernel-module-*` under `packages-split` in the kernel's work folder) gave the real names: `kernel-module-xt-masquerade` (in 6.6, MASQUERADE is `xt_MASQUERADE`) and `kernel-module-xt-conntrack`.
3. Edited meta-ap:
   - `recipes-core/init-ifupdown/files/interfaces`: `up` lines on `wlan0` write `1` to `/proc/sys/net/ipv4/ip_forward`, set the `FORWARD` policy to `DROP`, accept `wlan0` to `eth0`, accept `eth0` to `wlan0` only for `ESTABLISHED,RELATED` connections (replies), and add `-t nat -A POSTROUTING -s 192.168.4.0/24 -o eth0 -j MASQUERADE`, which rewrites clients' source address to the Pi's on `eth0`. Matching `down` lines remove them. They run when `networking` brings up `wlan0` at boot, so they need no init script of their own.
   - `recipes-core/busybox/files/udhcpd.conf`: `option router 192.168.4.1` and `option dns 1.1.1.1 9.9.9.9`. No DNS server runs on the Pi, so clients use public resolvers directly.
4. Edited `kas.yml`: a `nat` block adding `iptables kernel-module-iptable-nat kernel-module-iptable-filter kernel-module-xt-masquerade kernel-module-xt-conntrack` to `IMAGE_INSTALL`.
5. Replaced the Wi-Fi passphrase in `~/.config/rpi-wifi-bsp/ap-passphrase` with a shorter, easy-to-type one (`printf '%s' '...' > ~/.config/rpi-wifi-bsp/ap-passphrase`, no newline, as before). The file keeps its `-rw-------` mode. The value is not in this log or any file in the repo.
6. Checked BitBake sees the changes, the iteration 4 `docker run ... shell kas.yml -c` line with `-e AP_PASSPHRASE`, running `bitbake -e core-image-minimal | grep -E "^IMAGE_INSTALL="` and iteration 4's length-only `AP_PASSPHRASE` check. Result (27 s): `IMAGE_INSTALL` has the five new packages, and `AP_PASSPHRASE set, length 9`.
7. The build: the iteration 4 build line, output in `build/kas-build-7.log`. Result: 51 s, exit code 0, no warnings or errors; 56 of 3836 tasks run, the rest restored from shared state (84% match). The SD card image is 41 MB compressed (40 MB in iteration 4).
8. Checked the built root filesystem before flashing:
   - `usr/sbin/iptables` links to `xtables-legacy-multi` (the legacy backend, since iptables is built without `libnftnl`), and `usr/lib/xtables` has `libxt_MASQUERADE.so`, `libxt_conntrack.so` and `libxt_standard.so`.
   - `lib/modules` has `iptable_nat`, `iptable_filter`, `ip_tables`, `x_tables`, `xt_MASQUERADE`, `xt_conntrack`, `nf_nat`, `nf_conntrack`, `nf_defrag_ipv4` and `nf_defrag_ipv6`. Every module that `modules.dep` lists as a dependency of the first four is there.
   - `etc/network/interfaces` has the `up`/`down` lines, `etc/udhcpd.conf` the `router` and `dns` options.
   - `etc/hostapd.conf` still has mode `-rw-------`, and a `grep -c` for the new passphrase line counted 1. A `grep -rl` for it over `meta-ap`, `kas.yml`, `README.md` and `.git` found nothing.
   - On the laptop, a check that the home network does not use `192.168.4.0/24`, printing only "the same" or "different": different, so `wlan0`'s subnet does not clash with `eth0`'s.
9. The flash, with the card in the laptop's reader: `lsblk` showed it as `/dev/sda` again (29.7 GiB, removable, iteration 4's two partitions, nothing mounted), written with the iteration 4 `sudo bmaptool copy ...` line. Result: 96.6 MiB in 5.4 s. Starting the serial recording then failed: **Problem 1**.
10. With the adapter reconnected, recorded the serial port as in iteration 4 (`stty` then `cat /dev/ttyUSB0 > build/serial-5.log`) and powered on, with no Ethernet cable yet. The boot reached the login prompt with no error from the `up` lines; `eth0` had no link, so `udhcpc` went to the background as in iteration 4.
11. Logged in over serial (commands sent with `printf '...\r' > /dev/ttyUSB0`, as before) and checked the NAT setup before any client:
    - `cat /proc/sys/net/ipv4/ip_forward`: `1`.
    - `iptables -S`: `-P FORWARD DROP`, `-A FORWARD -i wlan0 -o eth0 -j ACCEPT`, `-A FORWARD -i eth0 -o wlan0 -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT`.
    - `iptables -t nat -L POSTROUTING -v -n`: the `MASQUERADE` rule for `192.168.4.0/24` out of `eth0`, at 0 packets.
    - `lsmod`: `iptable_nat`, `xt_MASQUERADE`, `nf_nat`, `xt_conntrack`, `nf_conntrack`, `nf_defrag_ipv6`, `nf_defrag_ipv4`, `iptable_filter`, `ip_tables`, `x_tables`, all loaded on demand by the `iptables` commands.
    - `ps`: `hostapd` and `udhcpd` running; `iw dev wlan0 info`: `ssid RPi-WiFi-BSP`, `type AP`, channel 6.
12. Shut the Pi down over serial (`poweroff`, until `reboot: Power down`) so the laptop and Pi could be moved next to the router, then stopped the recording. Reconnected the serial adapter straight to the laptop, connected the Pi's Ethernet port to the router, started a new recording (`build/serial-5b.log`) and powered on.
13. The boot, with addresses left out of this log: `eth0: Link is Up - 1Gbps/Full`, then `udhcpc: lease of ... obtained ..., lease time 7200`, and the rest as in step 10.
14. Checked the Pi's own internet over serial: `ip -4 -o addr show eth0 | grep -c inet`: `1`; `ping -c 3 1.1.1.1`: `3 packets transmitted, 3 packets received, 0% packet loss`, round trip 9.3 / 14.5 / 24.9 ms; `nslookup example.com 1.1.1.1` answered.
15. Joined `RPi-WiFi-BSP` from the phone with the new passphrase (after forgetting the network, which had the old one saved). The phone no longer reported "no internet" and loaded a web page. Then, from the Pi:
    - `iw dev wlan0 station dump | grep -cE "^Station"`: `1`.
    - `killall -USR1 udhcpd` and `dumpleases` (as in iteration 4): the phone has `192.168.4.10`.
    - `iptables -t nat -L POSTROUTING -v -n`: `MASQUERADE` at 120 packets (46715 bytes). The NAT table sees only the first packet of each connection, so this counts connections, not traffic.
    - `iptables -L FORWARD -v -n`: 4625 packets (759K) forwarded `wlan0` to `eth0` and 8397 packets (8546K) of replies `eth0` to `wlan0`. Reading the policy line hit **Problem 2**; with `head -n 1`: `policy DROP 0 packets`, so nothing forwarded was refused.
16. `netstat -ltnu` on the Pi, since it is now on the home network with a root login that has no password: no TCP port listening, and only UDP port 67 (udhcpd). Nothing on the network can log in.

Result: the image builds with no errors; at boot `eth0` gets an address by DHCP and `wlan0` comes up as the access point; `ip_forward` is `1` and the `MASQUERADE` rule is in place; a phone joined with the new passphrase, got `192.168.4.10` with the Pi as its router, stopped reporting "no internet" and loaded a web page; and the rule's counters went up from 0. Nothing identifying the home network is in this log.

Found in this iteration, for later ones:
- Clients use public DNS resolvers directly. A DNS forwarder on the Pi (dnsmasq, which would also replace udhcpd) would let them use the home network's DNS, and would let the dashboard show the names clients look up; it needs `meta-networking` and `meta-python`.
- The `down` lines do not put the `FORWARD` policy back to `ACCEPT`. That is harmless for now, since nothing else forwards.
- Clients get IPv4 only: no IPv6 address or route is offered on `wlan0`.
- From earlier iterations, unchanged: brcmfmac's power save (the slow pings of iteration 4), udhcpd's 2-hour lease file writes, the CMA reservation, the wrong clock, and root with an empty password (step 16 found no login service listening, so it is not reachable from the network yet).

### 6. Give the image its own distro, image recipe and package groups

Started and done Dec 15, 2026

Plan: move what the image is out of `kas.yml` and into meta-ap, the way a product BSP is laid out, and trim what the distro builds for. Today `kas.yml` builds Poky's `core-image-minimal` with Poky's distro settings and adds everything else with `IMAGE_INSTALL:append` lines in `local_conf_header`. Nothing the image does should change: the same access point, NAT and packages, checked against iteration 5. Four pieces:
- **A distro, `meta-ap/conf/distro/rpi-ap.conf`.** It starts from `poky.conf` (`require`) and sets its own `DISTRO`, `DISTRO_NAME` and `DISTRO_VERSION`. It trims `DISTRO_FEATURES` to what an access point needs: keeps `acl ext2 ipv4 ipv6 pci seccomp usbhost vfat wifi xattr` (`usbhost` for a USB Wi-Fi adapter later) and drops `alsa bluetooth debuginfod nfs nfc pcmcia usbgadget zeroconf 3g x11` plus Poky's `opengl ptest multiarch wayland vulkan`. It also takes the settings that belong to the product rather than to one build: `ENABLE_UART` and the `synaptics-killswitch` licence flag. Init stays sysvinit.
- **Package groups, `meta-ap/recipes-core/packagegroups/packagegroup-rpi-ap.bb`**: `packagegroup-rpi-ap-wifi` (the driver modules, firmware, regulatory database, `iw`), `-ap` (hostapd, udhcpd) and `-nat` (iptables and its kernel modules), with the comments that explain each package moved over from `kas.yml`.
- **An image recipe, `meta-ap/recipes-core/images/rpi-ap-image.bb`**: `inherit core-image`, with `packagegroup-core-boot` and the three package groups. `kas.yml` then sets `distro: rpi-ap` and `target: rpi-ap-image`.
- **`kas.yml` keeps only what is local to a build:** the download and shared-state paths, the development-only empty root password (still to be replaced, in a later iteration) and `AP_PASSPHRASE`.

A different `DISTRO_FEATURES` changes the configuration of many recipes, so most of the shared state from earlier builds will not match and the build will take much longer than iteration 5's 51 s. The serial console, `ENABLE_UART` and the boot partition contents must not change.

Done when: the image builds with no errors and no warnings; `bitbake -e` shows `DISTRO=rpi-ap` and `DISTRO_FEATURES` without the dropped features; the new image's package manifest, compared with iteration 5's (`core-image-minimal`, 152 lines), has the same packages, with every difference explained in the log; `kas.yml` has no `IMAGE_INSTALL` lines left; and on the Pi `/etc/os-release` shows the new distro name, and iteration 5's checks still pass: hostapd on channel 6, the `MASQUERADE` rule in place, and the phone joins, gets an address and loads a web page.

#### Problems encountered

Five problems, none of them in the new layers' behaviour: the image did on the Pi exactly what iteration 5's did. One was a BitBake default, one a gap in the plan, and three were on the bench (a forgotten serial reader, a badly seated SD card, a missing option).

| # | Step | Symptom | Cause | Fix |
|---|------|---------|-------|-----|
| 1 | 3 | `DISTRO_FEATURES` had `pulseaudio` and `gobject-introspection-data`, although the distro sets it with `=` to a list without them | BitBake appends the `DISTRO_FEATURES_BACKFILL` list (`pulseaudio sysvinit gobject-introspection-data ldconfig`, in `bitbake.conf`) to every distro's features, unless the distro lists them in `DISTRO_FEATURES_BACKFILL_CONSIDERED` | `DISTRO_FEATURES_BACKFILL_CONSIDERED += "pulseaudio gobject-introspection-data"` in `rpi-ap.conf`, keeping `sysvinit` and `ldconfig` |
| 2 | 9 | The first boot's serial log had pieces missing (`OSTAP Daemon:` for `Starting HOSTAP Daemon: ...`, a login banner cut off at `RPi Wi-Fi access po`), and later commands' output came back in fragments | Iteration 5's serial recorder (`cat /dev/ttyUSB0 > build/serial-5b.log`) had been left running. Two programs reading one serial port each get some of the bytes | Stopped the old `cat`, restarted this iteration's recorder and reran the checks, which then read cleanly. Before recording, check that nothing else has the port open (step 12), and stop the recorder at the end of each iteration |
| 3 | 10 | `cat /etc/os-release`: `No such file or directory` | `core-image-minimal` never installed the `os-release` package (it was not in iteration 5's image either); the plan assumed it was there | Added `os-release` to `rpi-ap-image`'s `IMAGE_INSTALL`, rebuilt and reflashed (steps 13 to 15) |
| 4 | 16 | After the reflash, nothing at all on the serial console, and no answer to Enter. Red LED on, green LED not flickering | The SD card was not seated properly in the Pi's slot, so it could not be read | Reseat the card. The green LED flickered and the Pi booted; as in iteration 2, a steady green LED means no card being read |
| 5 | 18 | `dumpleases`: `can't open '/var/lib/misc/udhcpd.leases'` | `udhcpd.conf` keeps leases in `/var/run/udhcpd.leases`, and `dumpleases` reads its own default path unless told otherwise | `dumpleases -f /var/run/udhcpd.leases`, as in iteration 4 |

Commands, in the order run, and why:

1. Read what the image uses from Poky: `poky/meta-poky/conf/distro/poky.conf` (Poky's own features are `opengl ptest multiarch wayland vulkan` on top of `DISTRO_FEATURES_DEFAULT`, and it adds `packagegroup-core-boot` and `kernel-module-af-packet` through `DISTRO_EXTRA_RDEPENDS`/`RRECOMMENDS`), `default-distrovars.inc` (`DISTRO_FEATURES_DEFAULT` is `acl alsa bluetooth debuginfod ext2 ipv4 ipv6 pcmcia usbgadget usbhost wifi xattr nfs zeroconf pci 3g nfc x11 vfat seccomp`) and `core-image-minimal.bb` (`packagegroup-core-boot`, `IMAGE_ROOTFS_SIZE ?= "8192"`, `inherit core-image`). Also checked that nothing in the layers used uses a `:poky` override that a new distro name would lose: only meta-poky's `psplash` bbappend, which this image does not build.
2. Wrote the new files in meta-ap:
   - `conf/distro/rpi-ap.conf`: `require conf/distro/poky.conf`, then `DISTRO = "rpi-ap"`, `DISTRO_NAME = "RPi Wi-Fi access point"`, `DISTRO_VERSION = "0.6"`, `DISTRO_FEATURES = "acl ext2 ipv4 ipv6 pci seccomp usbhost vfat wifi xattr"` (a comment says why each stays), `ENABLE_UART = "1"` and `LICENSE_FLAGS_ACCEPTED += "synaptics-killswitch"`, with their comments moved from `kas.yml`. Starting from `poky.conf` keeps `TARGET_VENDOR = "-poky"`, so the toolchain and native tools already in shared state still match.
   - `recipes-core/packagegroups/packagegroup-rpi-ap.bb`: three packages, `packagegroup-rpi-ap-wifi`, `-ap` and `-nat`, each with the `RDEPENDS` and comments that were in `kas.yml`'s `wifi`, `ap` and `nat` blocks. `PACKAGE_ARCH = "${MACHINE_ARCH}"`, because the kernel module and firmware names are for this machine.
   - `recipes-core/images/rpi-ap-image.bb`: `inherit core-image`, `IMAGE_INSTALL` with `packagegroup-core-boot`, the three package groups and `${CORE_IMAGE_EXTRA_INSTALL}`, and `core-image-minimal`'s `IMAGE_LINGUAS` and `IMAGE_ROOTFS_SIZE`.
   - `kas.yml`: `distro: rpi-ap`, `target: rpi-ap-image`; the `uart`, `wifi`, `ap` and `nat` blocks removed. `local_conf_header` keeps only `cache` and the development-only `login`. `meta-ap/conf/layer.conf`'s comment now says what the layer holds.
3. Checked BitBake sees the new distro, with the iteration 5 `docker run ... shell kas.yml -c` line (with `-e AP_PASSPHRASE`) running `bitbake -e rpi-ap-image | grep -E "^(DISTRO|DISTRO_NAME|DISTRO_VERSION|DISTRO_FEATURES|ENABLE_UART|LICENSE_FLAGS_ACCEPTED|IMAGE_INSTALL|EXTRA_IMAGE_FEATURES|SERIAL_CONSOLES)="` and iteration 4's length-only `AP_PASSPHRASE` check. Result (18 s): `DISTRO="rpi-ap"`, the new name and version, `ENABLE_UART="1"`, `SERIAL_CONSOLES="115200;ttyS0"`, the licence flag, `EXTRA_IMAGE_FEATURES` with the development login, `IMAGE_INSTALL` with the core boot group and the three package groups, and `AP_PASSPHRASE set, length 9`. But `DISTRO_FEATURES` ended in `sysvinit pulseaudio gobject-introspection-data ldconfig`: **Problem 1**. After the fix the same check gave `DISTRO_FEATURES="acl ext2 ipv4 ipv6 pci seccomp usbhost vfat wifi xattr sysvinit ldconfig"`, and `bitbake-layers show-recipes` listed `packagegroup-rpi-ap` and `rpi-ap-image` from `ap`.
4. Before the build: `df -h .` (36 GB free) and `free -g` (8 GB available), and copied iteration 5's package manifest to `build/manifest-5.txt` to compare against after.
5. The build: the iteration 5 build line, output in `build/kas-build-8.log`. Result: 11 min 1 s, exit code 0, no warnings or errors. 2704 tasks (3836 in iteration 5: fewer features, fewer recipes), of which 1780 did not need to run. The shared-state summary: 636 wanted, 118 found, 518 missed (18% match), since the new features change the configuration of most target recipes; the toolchain and native tools were reused. The SD card image is 41 MB compressed, as before.
6. Compared the new image's package manifest with iteration 5's (`diff` of the package names, then of names with versions): 155 lines against 152, the same packages at the same versions, plus the three `packagegroup-rpi-ap-*` packages, which install no files.
7. Compared the root filesystems, listing both `rootfs.tar.bz2` files with sizes: 970 files each, the same paths, and every file the same size except three text files. `/etc/issue` and `/etc/issue.net` give the new distro name instead of Poky's, and `/etc/motd` is empty instead of Poky's 197-byte "reference distribution" warning. Kernel modules included: the kernel was rebuilt under the new distro, but every module is byte-for-byte the same size.
8. Checked the boot partition's inputs. Opening the two images' FAT partitions needs `mtools`, which neither this host nor the kas container has, so instead read the files the image tool copies in from the deploy folder: `config.txt` still has `enable_uart=1` (and `dtoverlay=vc4-kms-v3d`), and `cmdline.txt` still has `console=serial0,115200 root=/dev/mmcblk0p2`.
9. The flash and first boot. `lsblk -o NAME,SIZE,MODEL,TRAN,RM,MOUNTPOINTS`: the card is `/dev/sda` again (29.7 GiB, removable, iteration 5's two partitions, nothing mounted); written with iteration 5's `sudo bmaptool copy ...` line, now naming `rpi-ap-image-raspberrypi4-64.rootfs.wic.bz2`. Result: 96.6 MiB in 5.4 s. Recorded the serial port as before (`stty` then `cat /dev/ttyUSB0 > build/serial-6.log`), moved the card to the Pi, with its Ethernet still to the router, and powered on. The boot reached the login prompt, but the log was missing pieces: **Problem 2**.
10. Logged in over serial (commands sent with `printf '...\r' > /dev/ttyUSB0`, as before). The banner read `RPi Wi-Fi access point 0.6 raspberrypi4-64 /dev/ttyS0`, `uname -r` gave `6.6.63-v8` as before, but there was no `/etc/os-release`: **Problem 3**. `ps`: `hostapd` and `udhcpd` running. `iw dev wlan0 info`: `ssid RPi-WiFi-BSP`, `type AP`, channel 6. `iw reg get`: `country US`.
11. Longer commands then came back in fragments. Listing the processes that had `/dev/ttyUSB0` open (from `/proc/*/fd`) found two `cat /dev/ttyUSB0`: this iteration's and one started at the end of iteration 5, still writing to `build/serial-5b.log` (Problem 2). Stopped the old one, which also ended this iteration's recorder, and restarted it (`cat /dev/ttyUSB0 >> build/serial-6.log`).
12. Reran iteration 5's checks over the clean line, with only one reader on the port:
    - `cat /proc/sys/net/ipv4/ip_forward`: `1`.
    - `iptables -S`: `-P FORWARD DROP`, `-A FORWARD -i wlan0 -o eth0 -j ACCEPT`, `-A FORWARD -i eth0 -o wlan0 -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT`.
    - `iptables -t nat -L POSTROUTING -v -n`: the `MASQUERADE` rule for `192.168.4.0/24` out of `eth0`, at 0 packets.
    - `ip -4 -o addr show eth0 | grep -c inet`: `1`; `ping -c 3 1.1.1.1`: 0% packet loss, round trip 9.2 / 9.5 / 9.7 ms.
13. Added `os-release` to `rpi-ap-image.bb`'s `IMAGE_INSTALL` (Problem 3) and rebuilt with the same build line, output in `build/kas-build-9.log`. Result: 21 s, exit code 0, no warnings or errors; 29 of 2721 tasks run. The manifest now differs from iteration 5's by `os-release` and the three package groups, and the root filesystem's `usr/lib/os-release` has `ID=rpi-ap`, `NAME="RPi Wi-Fi access point"`, `VERSION_ID=0.6`.
14. `poweroff` over serial, until `reboot: Power down`, then the card to the laptop's reader.
15. The second flash: `lsblk` showed the card as `/dev/sda` again, nothing mounted; the same `bmaptool` line, 5.4 s. Listing the processes with `/dev/ttyUSB0` open found only this iteration's recorder.
16. Powered on: **Problem 4**. With the card reseated, the Pi booted.
17. The second boot, with addresses left out of this log: the log is whole this time, `eth0: Link is Up - 1Gbps/Full`, `Starting HOSTAP Daemon: wlan0: interface state UNINITIALIZED->COUNTRY_UPDATE`, and the banner `RPi Wi-Fi access point 0.6 raspberrypi4-64 /dev/ttyS0`. Over serial:
    - `cat /etc/os-release`: `ID=rpi-ap`, `PRETTY_NAME="RPi Wi-Fi access point 0.6 (scarthgap)"`.
    - `iw dev wlan0 info`: `ssid RPi-WiFi-BSP`, `type AP`, channel 6; `ip_forward` is `1`; the `MASQUERADE` rule at 0 packets.
18. Joined `RPi-WiFi-BSP` from the phone with the same passphrase. It did not report "no internet" and loaded a web page. Then, from the Pi:
    - `iw dev wlan0 station dump | grep -cE "^Station"`: `1`.
    - `killall -USR1 udhcpd`, then `dumpleases`: **Problem 5**. With `-f /var/run/udhcpd.leases`: the phone has `192.168.4.10`.
    - `iptables -t nat -L POSTROUTING -v -n`: `MASQUERADE` at 362 packets (104K).
    - `iptables -L FORWARD -v -n`: 10392 packets (2680K) forwarded `wlan0` to `eth0` and 14791 packets (13M) of replies `eth0` to `wlan0`; `policy DROP 0 packets`.
    - `netstat -ltnu`: still only UDP port 67 (udhcpd), and no TCP port listening. It also printed `/proc/net/tcp6: No such file or directory`, as in iteration 5: there is no IPv6 in the running kernel (see below).
19. Stopped the serial recorder (Problem 2).

Result: the image builds with no errors and no warnings; `bitbake -e` shows `DISTRO="rpi-ap"` and `DISTRO_FEATURES` without the dropped features; the package manifest has iteration 5's 152 packages at the same versions, plus `os-release` and the three package groups; `kas.yml` has no `IMAGE_INSTALL` lines; and on the Pi `/etc/os-release` names the new distro, hostapd runs on channel 6, the `MASQUERADE` rule is in place, and the phone joined, got an address and loaded a web page.

Found in this iteration, for later ones:
- The Wi-Fi driver and firmware are in `packagegroup-rpi-ap-wifi`. They belong to the board rather than the product, so they move to the machine in the next iteration.
- `ipv6` is a distro feature, but the running kernel has no IPv6 (`/proc/net/tcp6` is missing): the Raspberry Pi kernel builds it as a module, and nothing installs `kernel-module-ipv6`. That fits "IPv4 only" from iteration 5.
- From earlier iterations, unchanged: brcmfmac's power save, udhcpd's 2-hour lease file writes, the `down` lines that leave `FORWARD` at `DROP`, the CMA reservation (`524288K cma-reserved` at boot), the wrong clock, and root with an empty password (no login service listens).

### 7. Give the image its own machine

Started and done Dec 15, 2026

Plan: define this product's own machine, `rpi4-ap`, in its own BSP layer, so that what belongs to the board (serial port, device tree, kernel configuration, Wi-Fi driver and firmware) is set there, and meta-raspberrypi is used as a base rather than as is. Iteration 6 did the same for the distro and image. The access point, NAT and packages should work as before; the changes are in the kernel and the boot configuration. Six pieces:
- **A BSP layer, `meta-rpi-ap-bsp/`, in this repo**, separate from meta-ap (distro, image and access point configuration), as Yocto lays out BSP and distro layers. It depends on meta-raspberrypi. `kas.yml` adds it and sets `machine: rpi4-ap`.
- **The machine, `conf/machine/rpi4-ap.conf`.** It adds `raspberrypi4-64` to `MACHINEOVERRIDES` and then `require`s `raspberrypi4-64.conf`, so every setting and append meta-raspberrypi has for that machine still applies (the `bcm2711_defconfig`, the device trees, the boot files). The hostname, which comes from the machine name, becomes `rpi4-ap`, and the images move to `build/tmp/deploy/images/rpi4-ap/`. It also removes from `MACHINE_FEATURES` what this board does not use in this product: `alsa bluetooth keyboard screen touchscreen`.
- **The serial console on the PL011 UART, with Bluetooth off.** On the Pi 4 the full UART (PL011) goes to Bluetooth, and GPIO 14/15 get the mini UART, whose baud rate follows the GPU's core clock. The `disable-bt` overlay (`dtoverlay=disable-bt` through `RPI_EXTRA_CONFIG`) gives GPIO 14/15 the PL011 instead, so the console becomes `ttyAMA0` (`SERIAL_CONSOLES = "115200;ttyAMA0"`). `ENABLE_UART` moves from the distro to the machine, since it is about the board. `cmdline.txt` uses `console=serial0`, which follows the change.
- **No VC4 graphics.** The Pi runs headless. `DISABLE_VC4GRAPHICS = "1"` drops `dtoverlay=vc4-kms-v3d` from `config.txt` and meta-raspberrypi's `vc4graphics.cfg` kernel fragment. That overlay is expected to be what reserves the 512 MiB of CMA memory found in iteration 2 (`524288K cma-reserved`), so the reservation should shrink to the device tree's default.
- **A kernel configuration fragment, `rpi-ap.cfg`**, added by a `linux-raspberrypi_%.bbappend` for this machine only. It turns off what this product does not use: sound (`CONFIG_SOUND`, now built in), Bluetooth (`CONFIG_BT`) and camera and video (`CONFIG_MEDIA_SUPPORT`). It builds IPv6 in (`CONFIG_IPV6=y`, now a module that is never installed, as iteration 6 found). Measured before and after: the kernel `Image` (27.4 MB now) and the number of kernel module packages (1807 now).
- **The Wi-Fi driver and firmware in the machine.** `kernel-module-brcmfmac`, `kernel-module-brcmfmac-wcc`, `linux-firmware-rpidistro-bcm43455` and `wireless-regdb-static` move from `packagegroup-rpi-ap-wifi` to the machine's `MACHINE_ESSENTIAL_EXTRA_RRECOMMENDS`, which `packagegroup-core-boot` installs. (`MACHINE_EXTRA_RRECOMMENDS`, where meta-raspberrypi lists the firmware, would also bring `kernel-modules`, every module the kernel builds, through `rpi-base.inc`.) `iw`, a tool rather than board support, stays in the package group.

Most of the kernel and boot files rebuild for a new machine; packages built for the CPU (`cortexa72`) are reused from shared state.

Done when: the image builds with no errors and no warnings, including none from the kernel's configuration check about fragment values that did not take effect; the built kernel `.config` has sound, Bluetooth and media off and `CONFIG_IPV6=y`, and the `Image` size and module count are logged against the numbers above; `config.txt` has `dtoverlay=disable-bt` and no `vc4-kms-v3d`; the package manifest has iteration 6's packages, with every difference explained; and on the Pi, the boot shows a login prompt `rpi4-ap login:` on `ttyAMA0` (the boot log names the PL011, and `/dev/serial0` points to `ttyAMA0`), the CMA reservation is smaller than 512 MiB, `/proc/net/if_inet6` exists, `wlan0` comes up as the access point, and iteration 5's checks still pass: the `MASQUERADE` rule in place, and the phone joins, gets an address and loads a web page.

#### Problems encountered

Three problems, none of them in how the new machine behaves: on the Pi it did what the plan said. One was a gap in the plan, one was on the bench (the SD card not seated, as in iteration 6), and one was a quirk of sending commands over serial.

| # | Step | Symptom | Cause | Fix |
|---|------|---------|-------|-----|
| 1 | 1 | The plan checks that `/dev/serial0` points to `ttyAMA0`, but nothing in the image would create `/dev/serial0` | The link comes from udev rules (`99-com.rules` from Raspberry Pi OS), which meta-raspberrypi packages as `udev-rules-rpi` and lists only in `MACHINE_EXTRA_RRECOMMENDS`; `packagegroup-core-boot` does not install those, so iteration 6's image has no such rule. `99-com.rules` also sets groups (`gpio`, `i2c`, `spi` ...) this image does not have | A rule of the machine's own, `serial-aliases.rules` in a new `udev-rules-rpi-ap` recipe in meta-rpi-ap-bsp, installed through `MACHINE_ESSENTIAL_EXTRA_RRECOMMENDS`. It makes `/dev/serial0` and `/dev/serial1` point to the UARTs the device tree's `serial0` and `serial1` aliases name, using only busybox tools |
| 2 | 16 | After power on, nothing on the serial console but 6 NUL bytes in two minutes, and no answer to Enter | The SD card was not seated properly in the Pi's slot again, so it could not be read | Reseated the card and power-cycled. The Pi booted; reseat the card every time it goes back into the Pi |
| 3 | 18 | The first command sent after logging in came back as `-sh: ase: not found` | Right after login the shell sends the terminal a size query (`ESC[6n`) and reads the reply; the start of a command sent at once is taken as that reply. `head -3` also failed: busybox `head` needs `-n 3` | Sent the command again. Wait a moment after logging in before the first command |

Commands, in the order run, and why:

1. Read what the new machine builds on, in meta-raspberrypi: `conf/machine/raspberrypi4-64.conf` (`MACHINEOVERRIDES =. "raspberrypi4:"`, `SERIAL_CONSOLES ?= "115200;ttyS0"`, the Wi-Fi and Bluetooth firmware in `MACHINE_EXTRA_RRECOMMENDS`), `conf/machine/include/rpi-base.inc` (`MACHINE_FEATURES += "... keyboard ... screen touchscreen alsa bluetooth ..."` and `vc4graphics` unless `DISABLE_VC4GRAPHICS` is `1`; `MACHINE_EXTRA_RRECOMMENDS += "kernel-modules udev-rules-rpi"`), `recipes-kernel/linux/linux-raspberrypi.inc` (`vc4graphics.cfg` only with the `vc4graphics` machine feature, `KBUILD_DEFCONFIG:raspberrypi4-64 = "bcm2711_defconfig"`), `recipes-bsp/bootfiles/rpi-config_git.bb` (`dtoverlay=${VC4DTBO}` only with `vc4graphics`; `RPI_EXTRA_CONFIG` is written with `printf`, so `\n` makes new lines) and `rpi-cmdline.bb` (`console=serial0,115200` with `ENABLE_UART`). `vc4graphics.cfg` builds `CONFIG_DRM_VC4`, `CONFIG_SND` and `CONFIG_SND_SOC` in, and the kernel's `DRM_VC4` depends on `SND && SND_SOC`, so with sound off VC4 cannot be built either; nothing in the kernel `select`s `SND`, `BT` or `MEDIA_SUPPORT`, so a fragment can turn them off. Iteration 6's image has no `udev-rules-rpi`: **Problem 1**.
2. Saved iteration 6's results to compare against, in `build/`: the package manifest (`manifest-6.txt`, 156 lines), the kernel `.config` (`kernel-config-6.txt`) and `config.txt` (`config-txt-6.txt`: `enable_uart=1`, `dtoverlay=vc4-kms-v3d`). The baselines in the plan check out: `Image` is 27,400,704 bytes, and `build/tmp/deploy/rpm/raspberrypi4_64/` has 1807 `kernel-module-*` packages.
3. Wrote the BSP layer, `meta-rpi-ap-bsp/`:
   - `conf/layer.conf`: collection `rpi-ap-bsp`, priority 10, `LAYERDEPENDS` on `core` and `raspberrypi`.
   - `conf/machine/rpi4-ap.conf`: `MACHINEOVERRIDES =. "raspberrypi4-64:"` then `require conf/machine/raspberrypi4-64.conf`; `MACHINE_FEATURES:remove = "alsa bluetooth keyboard screen touchscreen"`; `DISABLE_VC4GRAPHICS = "1"`; `ENABLE_UART = "1"`; `RPI_EXTRA_CONFIG` with `dtoverlay=disable-bt`; `SERIAL_CONSOLES = "115200;ttyAMA0"`; and `MACHINE_ESSENTIAL_EXTRA_RRECOMMENDS` with `kernel-module-brcmfmac`, `kernel-module-brcmfmac-wcc`, `linux-firmware-rpidistro-bcm43455`, `wireless-regdb-static` and `udev-rules-rpi-ap`, each with the comment that was in the package group.
   - `recipes-kernel/linux/linux-raspberrypi_%.bbappend`: `SRC_URI:append:rpi4-ap = " file://rpi-ap.cfg"`, so the fragment applies to this machine only.
   - `recipes-kernel/linux/files/rpi-ap.cfg`: `# CONFIG_SOUND is not set`, `# CONFIG_BT is not set`, `# CONFIG_MEDIA_SUPPORT is not set`, `CONFIG_IPV6=y`.
   - `recipes-core/udev/udev-rules-rpi-ap.bb` and `files/serial-aliases.rules` (Problem 1).
4. Changed meta-ap and `kas.yml`: `packagegroup-rpi-ap-wifi` keeps only `iw`; `ENABLE_UART` and its comment leave the `rpi-ap` distro, whose `DISTRO_VERSION` becomes `0.7`; `kas.yml` sets `machine: rpi4-ap` and lists `meta-rpi-ap-bsp` before `meta-ap` under `this`.
5. Checked BitBake sees the machine, with the iteration 6 `docker run ... shell kas.yml -c` line (with `-e AP_PASSPHRASE`) running `bitbake-layers show-layers`, `bitbake -e rpi-ap-image | grep -E "^(MACHINE|MACHINEOVERRIDES|MACHINE_FEATURES|ENABLE_UART|SERIAL_CONSOLES|RPI_EXTRA_CONFIG|MACHINE_ESSENTIAL_EXTRA_RRECOMMENDS|DISTRO_VERSION)="` and `bitbake -e virtual/kernel | grep -E "^(SRC_URI|KBUILD_DEFCONFIG|PREFERRED_PROVIDER_virtual/kernel)="`. Result (18 s): layer `rpi-ap-bsp` loaded at priority 10; `MACHINE="rpi4-ap"`, `MACHINEOVERRIDES="rpi:aarch64:raspberrypi4:raspberrypi4-64:rpi4-ap"`; `MACHINE_FEATURES` without `alsa bluetooth keyboard screen touchscreen vc4graphics` (it has `qemu-usermode`, BitBake's machine backfill, as before); `SERIAL_CONSOLES="115200;ttyAMA0"`; the kernel is still `linux-raspberrypi` with `bcm2711_defconfig`, and its `SRC_URI` has `rpi-ap.cfg` and no `vc4graphics.cfg`.
6. Before the build: `df -h .` (35 GB free) and `free -g` (8 GB available).
7. The build: the iteration 6 build line, output in `build/kas-build-10.log`. Result: 8 min 34 s, exit code 0, no warnings or errors, so the kernel's configuration check (`do_kernel_configcheck`) found every value in `rpi-ap.cfg` in the final `.config`. 197 of 2704 tasks run. The shared-state summary: 432 wanted, 334 found, 98 missed (77% match): the packages built for `cortexa72` were reused, and the kernel and the machine's own packages rebuilt. The images are in `build/tmp/deploy/images/rpi4-ap/`; the SD card image is 40 MB compressed (41 MB in iteration 6).
8. Checked the kernel, in `build/tmp/work-shared/rpi4-ap/kernel-build-artifacts/.config`: `# CONFIG_SOUND is not set`, `# CONFIG_BT is not set`, `# CONFIG_MEDIA_SUPPORT is not set`, `CONFIG_IPV6=y`, and no `CONFIG_DRM_VC4` (DRM itself is now a module, from the defconfig). 627 `CONFIG_` lines of iteration 6's `.config` are gone or changed. `Image`: 26,466,816 bytes (27,400,704 before, 0.9 MB less). Kernel module packages in `build/tmp/deploy/rpm/rpi4_ap/`: 1295 (1807 before, 512 fewer).
9. Checked the boot files: `config.txt` has `enable_uart=1` and `dtoverlay=disable-bt`, and no `vc4-kms-v3d`; `cmdline.txt` still has `console=serial0,115200`.
10. Compared the package manifest with iteration 6's (names with versions): 155 lines against 156. `udev-rules-rpi-ap` is new (Problem 1). `kbd` and `keymaps` are gone: `packagegroup-core-boot` installs `keymaps` (which needs `kbd`) only when the machine has the `keyboard` feature, which `rpi4-ap` removes; the Pi has no keyboard, and the serial console does not use keymaps. The Wi-Fi driver modules, firmware and regulatory database are still there, now through the machine, at the same versions; so are the NAT modules. Every other package is the same at the same version.
11. Compared the root filesystems (`tar tjf` of both `rootfs.tar.bz2`): 942 entries against 972. Gone: 27 programs in `/usr/bin`, `/etc/init.d/keymap.sh` and its `rcS.d` link, and two `opkg` alternatives, all from `kbd` and `keymaps`. New: `/etc/udev/rules.d/serial-aliases.rules`. `/etc/hostname` is `rpi4-ap`, and `/etc/inittab` starts the getty on `ttyAMA0`. The modules under `/lib/modules` are the same paths as before.

12. The flash. The card went into the laptop's reader; `lsblk -o NAME,SIZE,MODEL,TRAN,RM,MOUNTPOINTS` showed it as `/dev/sda` again (29.7 GiB, removable, iteration 6's two partitions, nothing mounted). Written with iteration 6's `sudo bmaptool copy ...` line, now naming `build/tmp/deploy/images/rpi4-ap/rpi-ap-image-rpi4-ap.rootfs.wic.bz2`. Result: 94.1 MiB in 5.3 s, synced; `lsblk` then showed the new root partition's size (93.6 MiB).
13. The card went into the Pi, the serial adapter straight into the laptop (on GPIO 14/15 as before: the PL011 uses the same pins), and the Ethernet to the router.
14. Checked that nothing had `/dev/ttyUSB0` open (from `/proc/*/fd`): nothing. Recorded the serial port as before (`stty` then `cat /dev/ttyUSB0 > build/serial-7.log`) and checked that this was the only reader.
15. Powered on: **Problem 2**.
16. With the card reseated, the Pi booted. From the boot log:
    - `Kernel command line: ... console=ttyAMA0,115200 ...`: the firmware turned `console=serial0` into `ttyAMA0`.
    - `Serial: AMBA PL011 UART driver`, `fe201000.serial: ttyAMA0 at MMIO 0xfe201000 ... is a PL011 rev2`, `printk: console [ttyAMA0] enabled`.
    - `65536K cma-reserved` (`524288K` before): 64 MiB, the device tree's default, now that the VC4 overlay is gone.
    - brcmfmac loaded the same firmware (`version 7.45.265`) and turned power save on, as before; `Starting HOSTAP Daemon`.
    - The banner `RPi Wi-Fi access point 0.7 rpi4-ap /dev/ttyAMA0` and the prompt `rpi4-ap login:`.
17. Logged in as root over serial (commands sent with `printf '...\r' > /dev/ttyUSB0`, as before).
18. The board checks: **Problem 3** on the first command, then:
    - `grep -E "^(ID|PRETTY)" /etc/os-release`: `ID=rpi-ap`, `PRETTY_NAME="RPi Wi-Fi access point 0.7 (scarthgap)"`; `hostname`: `rpi4-ap`; `uname -r`: `6.6.63-v8`.
    - `ls -l /dev/serial*`: `/dev/serial0 -> ttyAMA0` (Problem 1's rule works); `cat /proc/consoles`: `ttyAMA0`.
    - `grep -i cma /proc/meminfo`: `CmaTotal: 65536 kB`.
    - `/proc/net/if_inet6` exists, with 4 addresses (loopback, and link-local ones on the interfaces), and so does `/proc/net/tcp6`, missing in iteration 6.
    - `ls /sys/class/bluetooth` and `cat /proc/asound/cards`: no such file: no Bluetooth or sound in the kernel.
    - `lsmod`: `brcmfmac`, `brcmfmac_wcc`, `brcmutil`, `cfg80211`, now installed through the machine.
19. Iteration 5's checks:
    - `ps`: `hostapd` and `udhcpd` running. `iw dev wlan0 info`: `ssid RPi-WiFi-BSP`, `type AP`, channel 6. `iw reg get`: `country US` (and brcmfmac's own `country 99`, as before).
    - `cat /proc/sys/net/ipv4/ip_forward`: `1`. `iptables -S`: `-P FORWARD DROP` and the two `FORWARD` rules as before. `iptables -t nat -L POSTROUTING -v -n`: the `MASQUERADE` rule for `192.168.4.0/24` out of `eth0`, at 0 packets.
    - `ip -4 -o addr show eth0 | grep -c inet`: `1`; `ping -c 3 1.1.1.1`: 0% packet loss.
20. Joined `RPi-WiFi-BSP` from the phone with the same passphrase. It loaded a web page. Then, from the Pi:
    - `iw dev wlan0 station dump | grep -cE "^Station"`: `1`.
    - `killall -USR1 udhcpd`, then `dumpleases -f /var/run/udhcpd.leases`: the phone has `192.168.4.10`.
    - `iptables -t nat -L POSTROUTING -v -n`: `MASQUERADE` at 325 packets (98K).
    - `iptables -L FORWARD -v -n`: 13241 packets (2217K) forwarded `wlan0` to `eth0` and 18959 packets (23M) of replies `eth0` to `wlan0`; `policy DROP 0 packets`.
    - `netstat -ltnu`: only UDP port 67 (udhcpd); no TCP port listening, and no more `/proc/net/tcp6` error.
    - `ip -6 -o addr`: 4 IPv6 addresses, one of them global: the Pi took one from the home router's IPv6 announcements on `eth0`.
21. Stopped the serial recorder, and checked that nothing had `/dev/ttyUSB0` open.

Result: the image builds with no errors and no warnings, including none from the kernel's configuration check; the kernel `.config` has sound, Bluetooth and media off and `CONFIG_IPV6=y`; the `Image` is 26.5 MB (27.4 MB before) and the kernel builds 1295 module packages (1807 before); `config.txt` has `dtoverlay=disable-bt` and no `vc4-kms-v3d`; the package manifest has iteration 6's packages, less `kbd` and `keymaps` (no keyboard) and plus `udev-rules-rpi-ap`; and on the Pi the boot shows `rpi4-ap login:` on `ttyAMA0`, the boot log names the PL011, `/dev/serial0` points to `ttyAMA0`, CMA is 64 MiB, `/proc/net/if_inet6` exists, `wlan0` is the access point, the `MASQUERADE` rule is in place, and the phone joined, got an address and loaded a web page.

Found in this iteration, for later ones:
- The Pi now has IPv6, including a global address from the home router. Nothing listens on TCP, but root still has an empty password. Clients on the access point still get IPv4 only: IPv6 forwarding is off, and no IPv6 rules are set.
- `bluez-firmware-rpidistro-*` and `linux-firmware-rpidistro-bcm43456` stay in `MACHINE_EXTRA_RRECOMMENDS` from `raspberrypi4-64.conf`. This image does not install them (`packagegroup-core-boot` uses only the essential list), but an image with `packagegroup-base` would.
- From earlier iterations, unchanged: brcmfmac's power save, udhcpd's 2-hour lease file writes, the `down` lines that leave `FORWARD` at `DROP`, and the wrong clock. The CMA reservation is now fixed.

### 8. Measure and tune the access point's Wi-Fi throughput

Started and done Dec 15, 2026

Plan: measure how fast the access point moves data over Wi-Fi with iperf3, for each of five settings of power save, band and channel width, record the numbers, and build the fastest setting that works into the image. The measurement is of the Wi-Fi link between a client and the access point, not of the NAT: the iperf3 server runs on the Pi, on its access point address. Four pieces:
- **iperf3 in the image, as a test image feature.** `rpi-ap-image.bb` defines `FEATURE_PACKAGES_wifi-test = "iperf3"` (iperf3 3.18, from meta-oe, already pinned), and `kas.yml` adds `wifi-test` to `EXTRA_IMAGE_FEATURES` next to the development login. An image built without the feature has no iperf3; this is how Yocto images add tools such as `tools-debug`. The iperf3 server is not started at boot: it is started by hand over serial for the tests, bound to `192.168.4.1` (`iperf3 -s -B 192.168.4.1`), so it never listens on `eth0` and the home LAN, and stopped at the end.
- **The client: the laptop's Wi-Fi** (2×2, with 5 GHz and 80 MHz support, so the Pi's onboard Wi-Fi, which has one antenna stream, sets the limit), with iperf3 installed from the distribution's package. The laptop stays in one place about 2 m from the Pi for every run, and its own Wi-Fi settings are left at their defaults throughout. To join the access point it leaves the home network; while joined, its internet goes through the Pi. Each setting is tested by one script on the laptop that joins the access point, runs the tests, saves the results to a file outside the repo, and rejoins the home network whatever happens, so a failed join cannot leave the laptop offline. For each setting, from the laptop: three 10-second TCP runs in each direction (`iperf3 -c 192.168.4.1 -t 10 -O 2`, the first 2 s of each run left out of the result; and with `-R` for the access point sending, the direction that matters most for clients), and `ping -c 20 192.168.4.1` for latency. From the Pi: `iw dev wlan0 info` (channel and width), `iw dev wlan0 get power_save`, and `iw dev wlan0 station dump` (signal strength, and the bit rates the link uses each way). The result for each direction is the middle of the three runs, as the receiver measured it.
- **Five settings, changed on the Pi** by editing `/etc/hostapd.conf` with `sed` and restarting hostapd (`/etc/init.d/hostapd restart`), with no rebuild between them. The file is never printed, since it holds the passphrase. The highest bit rates the link could reach, for one stream with the short guard interval, are given for each:

  | Setting | Band, channel | Width | Power save | Highest bit rate |
  |---|---|---|---|---|
  | A | 2.4 GHz, 6 | 20 MHz | on (the image as built) | 72.2 Mbit/s |
  | B | 2.4 GHz, 6 | 20 MHz | off (`iw dev wlan0 set power_save off`) | 72.2 Mbit/s |
  | C | 5 GHz, 36 | 20 MHz | the better of A and B | 86.7 Mbit/s (802.11ac) |
  | D | 5 GHz, 36 | 40 MHz | the better of A and B | 200 Mbit/s |
  | E | 5 GHz, 36 | 80 MHz | the better of A and B | 433.3 Mbit/s |

  5 GHz is `hw_mode=a` and `channel=36`, with `ieee80211ac=1`; 40 MHz adds `ht_capab=[HT40+][SHORT-GI-20][SHORT-GI-40]`, and 80 MHz also `vht_oper_chwidth=1`, `vht_oper_centr_freq_seg0_idx=42` and `vht_capab=[SHORT-GI-80]`. Channel 36 is in the lowest 5 GHz band, where the access point can start without first listening for radar (DFS, a later item). 40 MHz on 2.4 GHz is left out: it covers most of the band, and hostapd drops back to 20 MHz when other networks overlap it, as they do at home. Expected trouble: brcmfmac's firmware keeps its own country table (`country 99`, iteration 4), which may refuse channel 36 or the wider widths; if so, that is logged as a problem and its cause found before going on.
- **The fastest setting, built in.** meta-ap's `hostapd.conf` takes the band, channel and width of the fastest setting the phone can also join, and if power save off measured better, the access point turns it off at boot (a line in meta-ap's `interfaces` or hostapd's start, whichever still holds once hostapd is running; checked on the Pi). The onboard Wi-Fi runs one access point on one band at a time, so moving to 5 GHz leaves out clients that only have 2.4 GHz; that is noted with the result.

Done when: the image builds with no errors and no warnings, and its package manifest is iteration 7's plus `iperf3` and whatever it depends on, every difference explained; the log has a table of the five settings with, for each, the middle download and upload throughput, the ping average and maximum, the channel and width the Pi reports, the signal strength and the bit rates, or for a setting that could not run, why; the image with the fastest setting built in boots, `iw dev wlan0 info` shows its channel and width, power save is as chosen after boot, one run in each direction comes within 10% of that setting's row, iperf3 is stopped and `netstat -ltn` shows no TCP port listening, and iteration 5's checks still pass: the `MASQUERADE` rule in place, and the phone joins, gets an address and loads a web page.

#### Problems encountered

Three problems. None changed a result: the runs they spoiled were run again in full. Two are about the iperf3 server on the Pi, whose cause was not found; one was on the bench.

| # | Step | Symptom | Cause | Fix |
|---|------|---------|-------|-----|
| 1 | 14 | The third run of setting C failed in both directions with `unable to connect to server ... Connection refused`; on the Pi, no `iperf3` process and nothing on port 5201, and nothing in the kernel log | Unknown. The server, started with `-D` (run detached), had exited with no message; `-D` with no log file throws its output away | Started the server again with `--logfile /tmp/iperf3.log` and ran all of setting C again; it stayed up through C, D and E |
| 2 | 19 | After the reflash the card went back in and the Pi was "on", but the serial log stayed silent | `poweroff` halts the Pi but leaves the board powered, so its power light stays on; a halted Pi starts again only when its power is cut and restored | Unplugged the USB-C power and plugged it back in. The Pi booted |
| 3 | 21 | On the final image, the server stopped again after one run each way; its log ended normally after the download run, with no error | Unknown, as in Problem 1. Both times the server ran with `-D`. A signal such as `SIGPIPE`, sent when the client hangs up while the server is still writing, would end it this way, but that is not confirmed | Ran the server from a shell loop that records each exit status in `/tmp/iperf3-exit.log` and starts it again. It did not exit again (no status recorded), so the cause stays open |

Commands, in the order run, and why:

1. Saved iteration 7's package manifest (`build/manifest-7.txt`, 155 lines) to compare against. Its root filesystem list (`build/rootfs-7.txt`, 942 entries) was already there.
2. Added the test image feature: in `rpi-ap-image.bb`, `FEATURE_PACKAGES_wifi-test = "iperf3"`, with a comment; in `kas.yml`, a `test-tools` block in `local_conf_header` with `EXTRA_IMAGE_FEATURES += "wifi-test"`, marked development only like the login block. The distro's `DISTRO_VERSION` became `0.8`.
3. The build: the iteration 6 `docker run ... build kas.yml` line, output in `build/kas-build-11.log`. Result: 45 s, exit code 0, no warnings or errors. 2721 tasks, 2677 of them not needing to run again; shared state 82% match (iperf3 itself was new).
4. Compared with iteration 7: the manifest has 156 lines, iteration 7's plus `iperf3 3.18`. The root filesystem has 945 entries, iteration 7's plus `/usr/bin/iperf3`, `/usr/lib/libiperf.so.0` and `/usr/lib/libiperf.so.0.0.0`. `readelf -d` on `libiperf` shows it needs `libssl.so.3` and `libcrypto.so.3`, which the image already had for hostapd, so no other package came with it.
5. Set up the laptop as the client: `sudo pacman -S iperf3` (iperf3 3.22), and a NetworkManager connection for the access point, with automatic joining off so that the laptop joins it only when the test script asks:
   ```
   nmcli con add type wifi ifname <wifi-interface> con-name RPi-WiFi-BSP ssid RPi-WiFi-BSP autoconnect no \
     wifi-sec.key-mgmt wpa-psk wifi-sec.psk "$(cat ~/.config/rpi-wifi-bsp/ap-passphrase)"
   ```
6. Wrote `scripts/wifi-throughput.sh LABEL OUTDIR`. It notes which connection the laptop's Wi-Fi is on, joins `RPi-WiFi-BSP`, records the laptop's view of the link, runs `iperf3 -c 192.168.4.1 -t 10 -O 2 -J` three times each way (with `-R` for download), runs `ping -c 20 192.168.4.1`, and rejoins the first connection from an `EXIT` trap, so it does even when a step fails. With `SERIAL` set it also sends `iw dev wlan0 station dump` to the Pi's console 6 s into the second download run, to read the link's bit rates under load. It prints the middle of the three runs each way, as the receiver measured them (`end.sum_received` in iperf3's JSON). The results stay in `build/throughput-8/`, outside the repo.
7. The flash: the iteration 7 `sudo bmaptool copy ...` line, after `lsblk` showed the card as `/dev/sda` (29.7 GiB, removable, nothing mounted). 5.1 s.
8. Checked nothing had `/dev/ttyUSB0` open, then recorded the console as before (`stty`, then `cat /dev/ttyUSB0 > build/serial-8.log`).
9. The card was seated properly this time, and the Pi booted on the first try: `RPi Wi-Fi access point 0.8 rpi4-ap /dev/ttyAMA0`, `65536K cma-reserved`, the same Wi-Fi firmware (`7.45.265`), and `power save enabled`. Logged in as root over serial. `iperf3 --version`: `iperf 3.18`. `iw dev wlan0 info`: `type AP`, `channel 6 (2437 MHz), width: 20 MHz`; `iw dev wlan0 get power_save`: `on`.
10. Started the server: `iperf3 -s -B 192.168.4.1 -D`. `netstat -ltn`: only `192.168.4.1:5201`, so nothing listens on `eth0`.
11. Setting A, the image as built: `SERIAL=/dev/ttyUSB0 scripts/wifi-throughput.sh A build/throughput-8`. Results in the table below. The station dump has `tx bitrate` and `rx bitrate` (72.2 Mbit/s each way, the most a single stream can do at 20 MHz) but no `signal` line: brcmfmac does not report the signal strength of a station joined to its access point. The signal in the table is therefore the laptop's view, from NetworkManager, in percent.
12. Setting B: `iw dev wlan0 set power_save off` (exit code 0; the kernel log has `brcmf_cfg80211_set_power_mgmt: power save disabled`, and `get power_save` says `off`). Then the script with label `B`. Throughput and bit rates were the same as A's, and ping was no better. The 20 single ping times show why: in both A and B most replies take 21 to 26 ms and a few take 1 to 7 ms. That pattern fits the client's power save, not the access point's: a sleeping laptop collects frames only when it next wakes up. The laptop's settings stay at their defaults, as planned, so this was not tested further.
13. Power save off measured no better, so C to E ran with it on, as the image ships: `iw dev wlan0 set power_save on`. Then, with a copy of the original file kept as `/etc/hostapd.conf.orig`, setting C: `sed -i -e 's/^hw_mode=g/hw_mode=a/' -e 's/^channel=6/channel=36/' -e 's/^wmm_enabled=1/wmm_enabled=1\nieee80211ac=1/' /etc/hostapd.conf`, checked with `grep` on the changed keys only (the file holds the passphrase), and `/etc/init.d/hostapd restart`. hostapd went `COUNTRY_UPDATE->ENABLED`, `AP-ENABLED`, and `iw dev wlan0 info` showed `channel 36 (5180 MHz), width: 20 MHz`: the firmware's own country table did not refuse channel 36. Power save stayed on through the restart.
14. Setting C: **Problem 1**. Run again in full with the server restarted. The download bit rate was 86.6 Mbit/s, the plan's highest for 20 MHz, and the upload bit rate 96.1 Mbit/s, above it: most likely MCS 9 at 20 MHz, which the 802.11ac standard leaves out for a single stream but which Broadcom chips use.
15. Setting D: `sed` added `ht_capab=[HT40+][SHORT-GI-20][SHORT-GI-40]` after `ieee80211ac=1`; hostapd restarted through `HT_SCAN` (its check for overlapping networks before using 40 MHz), and `iw dev wlan0 info` showed `width: 40 MHz, center1: 5190 MHz`. Bit rates 200 Mbit/s each way, the most for 40 MHz.
16. Setting E: `sed` added `vht_oper_chwidth=1`, `vht_oper_centr_freq_seg0_idx=42` and `vht_capab=[SHORT-GI-80]`; `width: 80 MHz, center1: 5210 MHz`. Bit rates 433.3 Mbit/s each way, but throughput only 2% above D's. `top` on the Pi just after: 100% idle, so the Pi's processor was not the limit.
17. Looked for the limit: `mount -t debugfs none /sys/kernel/debug`, then `grep -E "clock|bus width|timing" /sys/kernel/debug/mmc*/ios`. `mmc1`, the bus to the Wi-Fi chip (its SDIO functions are `mmc1:0001:1` to `:3`), runs at `actual clock: 41666667 Hz`, `bus width: 2 (4 bits)`, `sd high-speed`: 166.7 Mbit/s raw, before the commands, block framing and brcmfmac's own bus protocol take their share. That fits about 100 Mbit/s of TCP each way, reached at 40 MHz already. (`mmc0`, the SD card, runs at 50 MHz in DDR50.)
18. Built the fastest setting in. E's download was 1.8% above D's in all three runs (103.0 to 103.1 against 101.3 to 101.6), and the plan picks by download, so E: meta-ap's `hostapd.conf` now has `hw_mode=a`, `channel=36`, `ieee80211ac=1`, `ht_capab`, and the three `vht_` lines, with comments giving the measurements and the SDIO limit. Power save stays on, as the driver sets it. The build (`build/kas-build-12.log`): 39 s, no warnings or errors; the same manifest as step 4; `tar xjOf ... ./etc/hostapd.conf | grep` on the band keys shows the new values.
19. Stopped the server (`killall iperf3`) and ran `poweroff`. Flashed the card as in step 7 (5.4 s). **Problem 2.**
20. On the final image after boot: `iw dev wlan0 info`: `ssid RPi-WiFi-BSP`, `type AP`, `channel 36 (5180 MHz), width: 80 MHz, center1: 5210 MHz`; `get power_save`: `on`; `ps`: `hostapd` and `udhcpd`; `iw reg get`: `country US: DFS-FCC` (and brcmfmac's `country 99`, as before); `netstat -ltn`: no TCP port listening.
21. The check run: the server started with `-D --logfile /tmp/iperf3.log`, then the script with label `final`. The first run each way gave 115.9 Mbit/s down and 117.3 up, 12 to 13% above E's row, and then **Problem 3**.
22. Ran it again with the server in a loop: `(while true; do iperf3 -s -B 192.168.4.1 --logfile /tmp/iperf3.log; echo "iperf3 exit $?" >> /tmp/iperf3-exit.log; sleep 1; done) &`. All six runs worked: 102.4 Mbit/s down (102.4, 102.4, 102.6) and 104.1 up (104.1, 103.9, 104.6), within 1% of E's row. No exit was recorded. The fast first run of step 21 was the only run straight after a boot; no other run, of any setting, came within 10% of it, and its cause is unknown.
23. Stopped the server and its loop (`kill %1; killall iperf3`): no `iperf3` process, and `netstat -ltn` shows no TCP port listening. Iteration 5's checks: `ip_forward` is `1`; `iptables -S FORWARD`: `-P FORWARD DROP` and the two rules as before; `MASQUERADE` for `192.168.4.0/24` out of `eth0` in place, already at 146 packets from the laptop's traffic; `ping -c 3 1.1.1.1` from the Pi: 0% packet loss.
24. Joined `RPi-WiFi-BSP` from the phone, now at 5 GHz, with the same passphrase. It loaded a web page. From the Pi: `iw dev wlan0 station dump`: one station, at 433.3 Mbit/s each way (80 MHz); `killall -USR1 udhcpd` and `dumpleases`: two leases, the laptop's and the phone's (`192.168.4.10` and `.11`); `MASQUERADE` at 330 packets; `FORWARD`: 8263 packets (2004K) `wlan0` to `eth0` and 12382 packets (15M) of replies back, `policy DROP 0 packets`.
25. Stopped the serial recorder, and checked that nothing had `/dev/ttyUSB0` open.

The results, one laptop about 2 m from the Pi. Throughput is the middle of three 10-second TCP runs; download is the access point sending. Bit rates are what the Pi's station dump reported during the second download run.

| Setting | Band, channel | Width (Pi reports) | Power save | Download (Mbit/s) | Upload (Mbit/s) | Ping avg / max (ms) | Laptop signal | Bit rate, Pi sends / receives (Mbit/s) |
|---|---|---|---|---|---|---|---|---|
| A | 2.4 GHz, 6 | 20 MHz | on | 57.0 | 56.0 | 18.6 / 26.5 | 88% | 72.2 / 72.2 |
| B | 2.4 GHz, 6 | 20 MHz | off | 56.6 | 56.5 | 20.7 / 47.9 | 92% | 72.2 / 72.2 |
| C | 5 GHz, 36 | 20 MHz | on | 69.0 | 76.1 | 13.4 / 26.1 | 84% | 86.6 / 96.1 |
| D | 5 GHz, 36 | 40 MHz | on | 101.3 | 104.7 | 19.2 / 26.4 | 86% | 200 / 200 |
| E | 5 GHz, 36 | 80 MHz | on | 103.1 | 103.9 | 18.5 / 26.7 | 84% | 433.3 / 433.3 |
| E, built in | 5 GHz, 36 | 80 MHz | on | 102.4 | 104.1 | 20.5 / 26.2 | 85% | 433.3 / 433.3 |

NetworkManager's rate for the link (65 Mbit/s at 2.4 GHz, 1170 Mbit/s at 5 GHz whatever the width) is left out: 1170 Mbit/s is more than this access point can do at any width, so it is not the link's rate.

Result: the image builds with no errors and no warnings, and its manifest is iteration 7's plus `iperf3` (its library is in the same package, and the OpenSSL libraries it needs were already there); all five settings were measured, with the table above; the image with setting E built in boots with `channel 36`, `width: 80 MHz` and power save on, its check run (102.4 down, 104.1 up) is within 1% of E's row, iperf3 is stopped and no TCP port is listening, the `MASQUERADE` rule is in place, and the phone joined at 5 GHz, got an address and loaded a web page.

Found in this iteration, for later ones:
- Throughput stops at about 100 Mbit/s each way, whatever the width beyond 40 MHz: the limit is the SDIO bus to the Wi-Fi chip, not the radio. More would need a Wi-Fi adapter on USB 3 or PCIe.
- 80 MHz takes channels 36 to 48, the whole lowest 5 GHz band, for 2% over 40 MHz. If neighbouring networks crowd that band, 40 MHz gives the same throughput in half of it.
- Clients that only have 2.4 GHz can no longer join.
- The ~20 ms pings are the laptop's own power save, not the access point's; brcmfmac's power save on the access point made no difference to throughput or latency.
- The iperf3 server exited with no message twice when run with `-D` (Problems 1 and 3), and one run straight after boot was 12% faster than any other; both are unexplained.
- iperf3 is in the image through the development-only `wifi-test` feature; a product build leaves it out of `kas.yml`.
- From earlier iterations, unchanged: udhcpd's 2-hour lease file writes, the `down` lines that leave `FORWARD` at `DROP`, the wrong clock, clients on IPv4 only, and root with an empty password.

### 9. Update the image over the network with RAUC, A/B slots and rollback

Started and done Dec 16, 2026

Plan: make the image update itself the way a product's does. The SD card gets two root filesystem slots, A and B. The Pi boots from one; an update is a RAUC bundle, signed at build time, that the Pi downloads from the laptop and RAUC writes to the other slot after checking its signature. U-Boot then boots the new slot, and if it fails to boot, or boots but the access point does not come up, the Pi goes back to the slot it came from. RAUC 1.15.2, from meta-rauc (scarthgap branch, pinned in `kas.yml`). meta-rauc-community's Raspberry Pi layer is used only as a reference, not added: it is a demo layer that appends to `core-image-minimal` and ships its own keys. Six pieces:
- **U-Boot between the Pi's firmware and the kernel.** `RPI_USE_U_BOOT = "1"` in the `rpi4-ap` machine: the firmware loads U-Boot, and U-Boot runs a boot script that picks the slot. The script is meta-rauc-community's, in a bbappend in meta-rpi-ap-bsp: it keeps the order to try the slots in (`BOOT_ORDER`, `A B` at first) and the boots each slot has left (`BOOT_A_LEFT`, `BOOT_B_LEFT`, 3 each), takes one off before booting a slot, and when none is left tries the next. It loads the kernel from `/boot` inside the chosen slot, so the kernel and its modules always match; the device trees, overlays and `config.txt` stay on the shared boot partition and are not updated (noted with the result). U-Boot keeps these values in `uboot.env` on the boot partition, which Linux reads and writes with `fw_printenv` and `fw_setenv` (meta-raspberrypi's `fw_env.config`). `panic=10` goes on the kernel command line, so a kernel that cannot start init reboots instead of hanging. U-Boot needs the serial console, which is already on (`ENABLE_UART`); whether U-Boot's output shows on the PL011 with `disable-bt` is checked on the first boot.
- **Four partitions.** A wic file in meta-rpi-ap-bsp, set as the machine's `WKS_FILE`: the boot partition (FAT), `rootfs_A` and `rootfs_B` (ext4, 512 MiB each, so a later image has room to grow), and `data` (ext4, 128 MiB, mounted on `/data`), which keeps RAUC's own state and the downloaded bundle across updates. Both slots start with the same image. The image also installs the kernel into `/boot`, which it has not needed until now.
- **RAUC on the Pi, without D-Bus.** The image runs sysvinit and has no D-Bus, so RAUC is built without its service (`PACKAGECONFIG` without `service`); `rauc install` then does the install itself. Streaming installs (`rauc install http://...`) are also left out: they need an HTTP server that answers range requests and the kernel's network block device, and the bundle is small enough to download first. RAUC's `system.conf` (the slots, their partitions, U-Boot as the bootloader) is the board's, so it is in a `rauc-conf` bbappend in meta-rpi-ap-bsp; `compatible` is `rpi4-ap`. The kernel needs squashfs, loop devices and dm-verity to open a bundle (RAUC's `verity` format); whichever of these the kernel configuration lacks goes into the `rpi-ap.cfg` fragment.
- **Signed bundles.** A development CA and a signing certificate under it, made with `openssl` on the laptop and kept in `~/.config/rpi-wifi-bsp/rauc/`, like the Wi-Fi passphrase. The private key is never committed; kas passes its path and the certificate's to the build from the environment (`RAUC_KEY_FILE`, `RAUC_CERT_FILE`), and the build stops if they are not set. The CA certificate (public) is committed in meta-ap and installed as RAUC's keyring, since who signs updates is the product's choice, not the board's. A bundle recipe in meta-ap, `rpi-ap-bundle`, packs `rpi-ap-image` into a bundle for the `rootfs` slot and signs it; its version is the distro's (`DISTRO_VERSION`, now 0.8, set to 0.9 for this iteration).
- **The checks that keep a new slot.** A boot script in meta-ap, run last, waits up to 60 s for the access point: hostapd running, `wlan0` in AP mode, and the `MASQUERADE` rule in place. If all hold, `rauc status mark-good` resets the slot's boots left to 3. If not, `rauc status mark-bad` and a reboot: U-Boot skips the bad slot and boots the other. A slot that cannot get as far as the script runs out of boots instead. A pre-install handler in `system.conf` refuses a bundle whose version is older than the running system's (`RAUC_MF_VERSION` against `VERSION_ID` in `/etc/os-release`), so an old bundle, even a correctly signed one, cannot be installed by mistake. This is a policy, not a protection: without secure boot, anyone who can write to the SD card can put any image on it.
- **Download over HTTP.** The laptop serves the build's deploy folder with `python3 -m http.server`, only for the tests, and the Pi fetches the bundle with busybox `wget` into `/data`, then `rauc install` and `reboot`. Plain HTTP is enough on the home LAN: the bundle's signature is what RAUC trusts, not the connection. The laptop's address is not written in the log. A server that pushes updates to many devices and rolls them out in stages (such as hawkBit) is not part of this iteration.

The tests, in this order, starting from the image as flashed (slot A, version 0.9):
- **A good update:** a bundle from the same build with `DISTRO_VERSION` 0.9.1, downloaded and installed. The Pi boots slot B, the checks pass, and `rauc status` shows B booted and good.
- **Refused before anything is written,** from slot B: a bundle signed with a second, unrelated key; one whose `compatible` is another machine's; and the 0.9 bundle again (older than the running 0.9.1). Each is refused, and slot A's state in `rauc status` is unchanged.
- **Rollback when the checks fail:** a 0.9.2 bundle built with a local, uncommitted change that stops hostapd from starting (a channel the hardware does not allow). The Pi boots it, the checks fail, it marks the slot bad and reboots into B, which still runs the access point.
- **Rollback when the slot does not boot:** a 0.9.3 bundle built with a local, uncommitted change that removes `/sbin/init`. The kernel panics and reboots three times, and U-Boot then boots B.

Every local change used to build a test bundle is shown in the log and reverted before the final build.

Done when: the image and bundle build with no errors and no warnings, and the image's package manifest is iteration 8's plus RAUC, U-Boot's environment tools, the kernel image and whatever they depend on, every difference explained; the flashed SD card has the four partitions; the Pi boots through U-Boot, with its output on the serial console, into slot A, and `rauc status` shows A booted and good; the four tests above give the results described, each with the `rauc status` and `fw_printenv` values before and after; after the last test the Pi runs version 0.9.1 from a slot marked good, `netstat -ltn` shows no TCP port listening, the laptop's HTTP server is stopped, and iteration 5's checks still pass: the `MASQUERADE` rule is in place, and the phone joins, gets an address and loads a web page.

#### Problems encountered

Five problems. Three were in this iteration's own work and each was fixed in the layers and committed: the certificates (Problem 1), the pre-install handler (Problem 2) and the health check (Problem 3). Problem 3 is why the last tests use versions 0.9.4 to 0.9.6 instead of the plan's 0.9.1 to 0.9.3. Two were in the scripts on the laptop that drove the tests.

| # | Step | Symptom | Cause | Fix |
|---|------|---------|-------|-----|
| 1 | 15 | `rauc install` of 0.9.1 failed at once: `signature verification failed: Verify error: certificate is not yet valid`. Nothing was written: slot B and U-Boot's environment were unchanged | The Pi has no clock and no NTP (open since iteration 2), so it boots believing it is 9 March 2018. The certificates were made valid from the day they were made, 16 Dec 2026, so on the Pi they were not valid yet | New CA and signing certificates, valid from 1 Jan 1970 to the end of 2036, as meta-rauc's own example CA does (`default_startdate = 19700101000000Z`) for devices without a clock. `openssl verify -attime` at the Pi's date: OK. The CA certificate is the image's keyring, so the image and every bundle were built again and the card flashed again |
| 2 | 18 | The fixed bundle verified, then the pre-install handler refused it: `Refusing bundle version : older than the running 0.9`, with no version in the message | `RAUC_MF_VERSION`, which the handler read, is set only for the hooks inside a bundle, not for system handlers (RAUC's reference, "Custom Handlers (Interface)"); a handler gets the mounted bundle, `RAUC_BUNDLE_MOUNT_POINT`. The empty version compared as older than anything, so the handler refused every bundle | The handler reads `version=` from the `[update]` section of `$RAUC_BUNDLE_MOUNT_POINT/manifest.raucm`, and refuses a bundle with no version on purpose, with its own message. Tested on the laptop against a manifest for four running versions. The bundles were built again; slot A, already flashed, got the fixed handler copied in by `wget` (step 19) instead of another reflash |
| 3 | 23 | 0.9.2, built with hostapd on a channel that does not exist, booted from slot A and the health check passed: `access point up after 0 s; marking this slot good`. After login, `wlan0` was `type managed` and no hostapd was running | A race. hostapd puts `wlan0` into AP mode when it starts, before it sets the channel, and exits when setting the channel fails. The check (hostapd running, `wlan0` in AP mode, the NAT rule) ran in that window and passed | The check asks hostapd itself: `hostapd_cli -i wlan0 status` must say `state=ENABLED`, which it does only once the access point is broadcasting on its channel, and all three conditions must still hold 5 s later. Built into new bundles 0.9.4 to 0.9.6, since the Pi was by then running 0.9.2 and the handler allows no older version. A good slot now passes after 5 s, the time hostapd takes to reach `ENABLED` |
| 4 | 21, 24 | `wget: bad address ':8000'` twice after a reboot: the shell variable holding the server's address was empty, so nothing was downloaded or installed | The commands sent right after typing `root` at the login prompt arrived before the shell was ready and were lost | A login script on the laptop that waits for the shell prompt and then checks that the variable is set before going on. Both times the test was run again from the start |
| 5 | 30 | The command that stopped the laptop's HTTP server ended with exit code 144 and printed nothing | `pkill -f 'http.server 8000'` matched the command line of the shell running it, and killed that shell as well as the server | `ss -ltn` showed nothing on port 8000: the server had stopped. The Pi's checks were run again in a new command |

Commands, in the order run, and why:

1. Saved iteration 8's package manifest (`build/manifest-8.txt`, 156 lines) to compare against.
2. Made the signing keys on the laptop, in `~/.config/rpi-wifi-bsp/rauc/` (mode 700, keys 600), outside the repo: a development CA (RSA 4096, `basicConstraints=critical,CA:TRUE`, `keyUsage=critical,keyCertSign,cRLSign`) with `openssl req -x509`, and a signing key and certificate under it (`CA:FALSE`, `keyUsage=critical,digitalSignature`) with `openssl req` and `openssl x509 -req -CA`. The same again for an unrelated CA and signing key, for the refusal test. `openssl verify -CAfile dev-ca.cert.pem` on the two signing certificates: OK for the development one, `unable to get local issuer certificate` for the unrelated one. (These were made again in step 16, **Problem 1**.)
3. Wrote the integration, using meta-rauc-community's `meta-rauc-raspberrypi` (its scarthgap branch, cloned outside the repo) as the reference. In meta-rpi-ap-bsp, the board's side:
   - the `rpi4-ap` machine: `RPI_USE_U_BOOT = "1"`, `PREFERRED_PROVIDER_virtual/bootloader = "u-boot"` (which also makes meta-rauc's recipe depend on `u-boot-fw-utils`), `WKS_FILE = "rpi-ap-dual.wks"`, `IMAGE_FSTYPES = "ext4 wic.bz2 wic.bmap"` (meta-raspberrypi's default also makes `tar.bz2` and `ext3`, which nothing uses), `RPI_EXTRA_IMAGE_BOOT_FILES = "u-boot.bin;${SDIMG_KERNELIMAGE} boot.scr"` (meta-raspberrypi also copies the kernel to the boot partition, which U-Boot does not use), and `kernel-image` and `u-boot-env` in `MACHINE_ESSENTIAL_EXTRA_RRECOMMENDS`;
   - `wic/rpi-ap-dual.wks`: the boot partition (100 MiB asked; wic makes it 130 MiB), `rootfs_A` and `rootfs_B` (`--fixed-size 512M`), and `data` (`--fixed-size 128M`, no source, so an empty ext4). `--no-fstab-update` on the boot and data partitions, since the mounts must be in the image's own `/etc/fstab`: a root filesystem installed from a bundle never passes through wic;
   - a base-files bbappend with that fstab (poky's, plus `/dev/mmcblk0p1` on `/boot/firmware` and `/dev/mmcblk0p4` on `/data`) and the two mount points. The boot partition goes on `/boot/firmware`, as on Raspberry Pi OS, so that it does not hide the slot's own `/boot`, where the kernel is;
   - a u-boot bbappend with `fw_env.config` pointing at `/boot/firmware/uboot.env` (meta-raspberrypi's points at `/boot`);
   - an rpi-u-boot-scr bbappend with meta-rauc-community's `boot.cmd.in` (MIT), with comments added: the slot choice with `BOOT_ORDER` and `BOOT_A_LEFT`/`BOOT_B_LEFT`, `root=` and `rauc.slot=` added to the firmware's command line, and the kernel loaded from `boot/Image` in the chosen slot;
   - an rpi-cmdline bbappend adding `panic=10`;
   - a rauc-conf bbappend with `system.conf`: `compatible=rpi4-ap`, `bootloader=uboot`, `data-directory=/data/rauc`, the keyring `ca.cert.pem`, the pre-install handler, and the slots `rootfs.0` (`/dev/mmcblk0p2`, bootname `A`) and `rootfs.1` (`/dev/mmcblk0p3`, `B`);
   - in `rpi-ap.cfg`: `CONFIG_SQUASHFS=y`, `CONFIG_BLK_DEV_DM=y` and `CONFIG_DM_VERITY=y`. The kernel build from iteration 8 had all three as modules, and loop devices (`CONFIG_BLK_DEV_LOOP=y`) already built in; building them in means RAUC does not depend on the modules being loaded for it.

   In meta-ap, the product's side:
   - the distro: `DISTRO_VERSION = "0.9"`, and `rauc` in `DISTRO_FEATURES` (meta-rauc warns without it);
   - a rauc bbappend: `PACKAGECONFIG = "nocreate"` (no D-Bus service, streaming, network download, JSON or GPT), `squashfs-tools` dropped from its recommendations, and meta-rauc's `rauc-mark-good` init script replaced by the health check. meta-rauc's own script, already in the recipe at S99, marks the slot good unconditionally;
   - a rauc-conf bbappend: the CA certificate as the keyring, and the pre-install handler in `/usr/lib/rauc/pre-install`;
   - the bundle recipe `rpi-ap-bundle` (`inherit bundle`; compatible `${MACHINE}`, version `${DISTRO_VERSION}`, format `verity`, slot `rootfs` from `rpi-ap-image`'s ext4);
   - `packagegroup-rpi-ap-update` (`rauc`), added to the image.

   In `kas.yml`: meta-rauc pinned (scarthgap, `d63878f`), and `RAUC_KEY_FILE` and `RAUC_CERT_FILE` passed from the environment. `.gitignore` gains `meta-rauc/`.
4. Fetched the new layer with the iteration 1 `docker run ... checkout kas.yml` line: meta-rauc checked out at `d63878f`.
5. From here, every build command is the iteration 6 `docker run` line with two additions: `-v ~/.config/rpi-wifi-bsp/rauc:/rauc-keys:ro`, so the container sees the keys read-only, and `-e RAUC_KEY_FILE -e RAUC_CERT_FILE`, set to `/rauc-keys/dev-signing.key.pem` and `/rauc-keys/dev-signing.cert.pem` (or `other-...` for the bundle signed with the unrelated key). Checked BitBake sees it all with `shell kas.yml -c` running `bitbake-layers show-layers`, `bitbake-layers show-appends` and `bitbake -e` on the variables. Result: seven layers (`rauc` at priority 6); every bbappend applies (base-files after meta-poky's, u-boot after meta-raspberrypi's, rauc-conf from both of this repo's layers); `PACKAGECONFIG="nocreate"`; `RDEPENDS:rauc=" u-boot-fw-utils"`; the bundle's key and certificate from `/rauc-keys`; `WKS_FULL_PATH` finds `rpi-ap-dual.wks`; the boot files end in `u-boot.bin;kernel8.img boot.scr`; and the command line ends in `panic=10`.
6. The build: `shell kas.yml -c 'bitbake rpi-ap-image rpi-ap-bundle'`, output in `build/kas-build-13.log`. Result: 9 min 50 s, exit code 0, no warnings or errors; 3256 tasks, 470 run (the kernel again, for the new fragment, and U-Boot, RAUC, glib and their dependencies for the first time); shared state 36% match. D-Bus was built (meta-rauc lists it as a dependency of its `rauc-service` package whatever the configuration) but is not in the image.
7. Compared with iteration 8: the manifest had 15 new packages. Three came from `glib-2.0` recommending `shared-mime-info`, a database of file types for desktop applications, which needs `libxml2` and `libstdc++`. Added `BAD_RECOMMENDATIONS += "shared-mime-info"` to `rpi-ap-image.bb`, with a comment, and built again (`build/kas-build-14.log`): 21 tasks run, no warnings. The manifest is now iteration 8's plus 12 packages: `rauc`, `rauc-conf`, `rauc-mark-good` and `packagegroup-rpi-ap-update`; glib (`libglib-2.0-0`) with the libraries it needs (`libffi8`, `libmount1`, `libpcre2`); `libubootenv-bin` (`fw_printenv` and `fw_setenv`) with `libubootenv0` and `libyaml-0-2`; and `u-boot-env` (`fw_env.config`). `kernel-image` is not new: iteration 8's image already had the kernel in `/boot` (`kernel-image-image`), so the plan's "which it has not needed until now" was wrong; the line in the machine now says why it must be there.
8. Checked the built files. In the root filesystem: `/boot/Image` (26.7 MB), empty `/boot/firmware` and `/data`, `/etc/fw_env.config` pointing at `/boot/firmware/uboot.env`, `/etc/rauc/system.conf` and `ca.cert.pem`, `/usr/lib/rauc/pre-install`, `/etc/rc5.d/S99rauc-mark-good`, and the fstab lines. `sfdisk -d` on the decompressed SD card image: four partitions, the boot partition bootable (FAT32), the other three Linux. The deployed `cmdline.txt` ends in `panic=10`; `config.txt` is unchanged (`enable_uart=1`, `dtoverlay=disable-bt`), and the firmware boots `kernel8.img`, which is now U-Boot.
9. Checked the bundle with the build's own `rauc` (`recipe-sysroot-native` of `rpi-ap-bundle`, inside the container): `rauc info --keyring /rauc-keys/dev-ca.cert.pem`: `Verified inline signature by 'O = RPi-WiFi-BSP, CN = rpi-ap development CA signing'`, compatible `rpi4-ap`, version `0.9`, format `verity`, one image for `rootfs` (the ext4, 83.9 MB). With the unrelated CA as the keyring: `signature verification failed: Verify error: unable to get local issuer certificate`. The bundle is 21 MB.
10. Committed and pushed the integration (`c9f63e3`), after checking the diff has no private key, passphrase or laptop path: the only key material is the CA certificate, which is public.
11. The flash: `lsblk` showed the card as `/dev/sda` (29.7 GiB, removable, nothing mounted), then the iteration 7 `sudo bmaptool copy` line with this image: 9.9 s. Mounted the boot partition read-only to check it: the firmware files, the four Pi 4 device trees, 68 overlays, `config.txt`, `cmdline.txt`, `boot.scr`, and `kernel8.img`, which `cmp` shows is `u-boot.bin`. `blkid`: `rootfs_A`, `rootfs_B` and `data`, all ext4.
12. Checked nothing had `/dev/ttyUSB0` open, then recorded the console as before (`stty`, then `cat /dev/ttyUSB0 > build/serial-9.log`), and powered the Pi on.
13. The first boot. U-Boot 2024.01 prints on the serial console, so U-Boot finds the PL011 with `disable-bt`: `RPI 4 Model B`, `Loading Environment from FAT... Unable to read "uboot.env"` (there is none yet), a 2-second autoboot countdown, then the boot script: `Found valid RAUC slot A`, `Saving Environment to FAT... OK`, `26665472 bytes read in 1096 ms` (the kernel, from the slot's ext4), `Starting kernel`. U-Boot also prints `Card did not respond to voltage select! : -110`; it probes the Pi's second SD controller, which only the Wi-Fi chip uses, with no card on it, and the boot goes on. The kernel's command line ends in `panic=10 root=/dev/mmcblk0p2 rauc.slot=A`. `/data` mounted; then `rauc-mark-good: access point up after 0 s; marking this slot good` and `Marked slot rootfs.0 as good`; then the prompt `RPi Wi-Fi access point 0.9 rpi4-ap /dev/ttyAMA0`.
14. Logged in as root over serial. `rauc status`: compatible `rpi4-ap`, booted from `rootfs.0 (A)`, activated `rootfs.0 (A)`, both slots `good`. `fw_printenv BOOT_ORDER BOOT_A_LEFT BOOT_B_LEFT`: `A B`, `3`, `3`. `mount`: `/dev/mmcblk0p1` on `/boot/firmware` (vfat), `/dev/mmcblk0p4` on `/data` (ext4). `df -h`: the root filesystem is 479 MiB (wic makes it as big as its partition), `/data` 118 MiB. RAUC prints `Failed to load system status: No such file or directory` until it has first written its status to `/data/rauc`, which it does at the first install.
15. Built the test bundles, one at a time, each by a local change that was reverted after its build (`git status` clean at the end), and copied each to `build/ota-9/`, outside the repo, so the next build would not replace it:
    - `v0.9.1`: `DISTRO_VERSION = "0.9.1"`;
    - `v0.9.1-otherkey`: the same, signed with the unrelated key;
    - `v0.9.1-raspberrypi4-64`: the same, with `RAUC_BUNDLE_COMPATIBLE = "raspberrypi4-64"` in the bundle recipe;
    - `v0.9.2-badchannel`: `channel=14` in place of `channel=36` in meta-ap's `hostapd.conf` (5 GHz has no channel 14);
    - `v0.9.3-badinit`: a `ROOTFS_POSTPROCESS_COMMAND` in the image recipe that makes `/sbin/init` a script that exits with code 1. The plan said to remove `/sbin/init`, but then the kernel tries `/etc/init`, `/bin/init` and `/bin/sh` in turn and boots to a shell instead of panicking; an init that exits makes it panic (`Attempted to kill init`).

    Each build had no warnings. `rauc info` on each: the compatible and version above, and the signature verifies against the development CA for all but `otherkey`.

    Served `build/ota-9/` from the laptop with `python3 -m http.server 8000 --bind <laptop>` (the laptop's address on the home network; nothing on the laptop filters incoming connections, as `nft list ruleset` shows only Docker's forwarding rules). On the Pi, `wget -q http://<laptop>:8000/v0.9.1.raucb -O /data/update.raucb`: 21 MB in 1.9 s. Then `rauc install /data/update.raucb`: **Problem 1**.
16. Made the four certificates again with `-not_before 19700101000000Z -not_after 20361231235959Z` (the first ones kept in `old-2026-start/` in the same folder), copied the new CA certificate into meta-ap, rebuilt the image and all the test bundles as in step 15, and committed the certificate (`ef0fbe0`). `poweroff` on the Pi, then a power cycle at the end.
17. Flashed the card again (10.0 s); the slot's `/etc/rauc/ca.cert.pem` is the new CA (`cmp`). Booted: slot A, marked good, `BOOT_ORDER=A B`, 3 tries each.
18. Test 1, the good update: downloaded `v0.9.1` and `rauc install`: the signature verified, the bundle was mounted through `/dev/loop0` and dm-verity (`/dev/dm-0`), and then **Problem 2**.
19. Fixed the handler, committed it (`d278f9b`), rebuilt every bundle again, and put the fixed handler on slot A: `wget -q http://<laptop>:8000/pre-install -O /usr/lib/rauc/pre-install`, `chmod 755`; `md5sum` on the Pi and on the laptop match.
20. Test 1 again. `rauc install` (5.8 s): signature verified; `Bundle version 0.9.1, running 0.9: allowed`; `Marking target slot rootfs.1 as non-bootable (bad)`; `Updating /dev/mmcblk0p3 with /mnt/rauc/bundle/rpi-ap-image-rpi4-ap.rootfs.ext4` (5.6 s); `Marked slot rootfs.1 as active`; `Installation ... succeeded`. Then `BOOT_ORDER=B A`, 3 tries each; `rauc status`: booted A, activated B. `reboot`: `Found valid RAUC slot B`, `rauc.slot=B`, `access point up after 0 s; marking this slot good`, prompt `RPi Wi-Fi access point 0.9.1`. `/etc/os-release`: `VERSION_ID=0.9.1`; `rauc status`: booted and activated B, both slots good; `BOOT_ORDER=B A`, 3 tries each. Test 1 passes. `df -h /`: 69.5 MiB: RAUC writes the bundle's ext4 as built, smaller than the 512 MiB partition.
21. Test 2, the refusals, from slot B (0.9.1). First `md5sum /dev/mmcblk0p2`, to show slot A unchanged afterwards. The first try at the downloads: **Problem 4**. Then, for each bundle, `wget` and `rauc install`:
    - `v0.9.1-otherkey`: `signature verification failed: Verify error: unable to get local issuer certificate`;
    - `v0.9.1-raspberrypi4-64`: signature verified, the handler allowed it (equal versions are allowed), then `Compatible mismatch: Expected 'rpi4-ap' but bundle manifest has 'raspberrypi4-64'`. So RAUC 1.15 runs the pre-install handler before it checks the compatible string, not after as the handler's comment said; the comment was corrected;
    - `v0.9`: `Refusing bundle version 0.9: older than the running 0.9.1`, `Pre-install handler error: Child process exited with code 1`.

    Afterwards `md5sum /dev/mmcblk0p2` gives the same sum, `BOOT_ORDER=B A` with 3 tries each, and `rauc status` shows B activated and both slots good. Test 2 passes.
22. Test 3, rollback when the checks fail: `v0.9.2-badchannel` installed into slot A (`Bundle version 0.9.2, running 0.9.1: allowed`), `BOOT_ORDER=A B`, `reboot`.
23. It booted A and the check passed: **Problem 3**. On the Pi, `grep` on the band keys of `/etc/hostapd.conf` (not the passphrase): `channel=14`; `iw dev wlan0 info`: `type managed`; no hostapd running.
24. Fixed the check, committed it with the handler's corrected comment (`dc09a66`), and built `v0.9.4` (good), `v0.9.5-badchannel` and `v0.9.6-badinit` as in step 15. Installed `v0.9.4` into slot B (`running 0.9.2: allowed`) and rebooted: `Found valid RAUC slot B`, `access point up after 5 s and 5 s later; marking this slot good`. The first try at the next download: **Problem 4** again.
25. Test 3 again: `v0.9.5-badchannel` into slot A (`running 0.9.4: allowed`), `BOOT_ORDER=A B`, `reboot`. On A, hostapd got as far as `UNINITIALIZED->COUNTRY_UPDATE` and no further, and after 60 s: `rauc-mark-good: access point not up, or not steady, after 60 s; marking this slot bad and rebooting`, `Marked slot rootfs.0 as bad`. Then `Found valid RAUC slot B`, its check passed in 5 s, prompt `RPi Wi-Fi access point 0.9.4`. `fw_printenv`: `BOOT_ORDER=B`, `BOOT_A_LEFT=0`, `BOOT_B_LEFT=3`; `rauc status`: booted B, A `bad`. Test 3 passes.
26. Test 4, rollback when the slot does not boot: `v0.9.6-badinit` into slot A (`running 0.9.4: allowed`); `BOOT_ORDER=A B`, 3 tries each; `reboot`. Three times: `Found valid RAUC slot A`, `Run /sbin/init as init process`, `Kernel panic - not syncing: Attempted to kill init! exitcode=0x00000100`, `Rebooting in 10 seconds..`. Then `Found valid RAUC slot B`, its check passed, prompt `RPi Wi-Fi access point 0.9.4`. Test 4 passes.
27. The end state, after removing `/data/update.raucb`: `VERSION_ID=0.9.4`; `rauc status`: booted and activated B, `good`, A `bad`; `fw_printenv`: `BOOT_ORDER=A B`, `BOOT_A_LEFT=0`, `BOOT_B_LEFT=3` (installing 0.9.6 put A first, and nothing has reordered it since; U-Boot passes over A each boot, as it has no tries left).
28. `netstat -ltn`: no TCP port listening. Iteration 5's checks: `hostapd_cli -i wlan0 status`: `state=ENABLED`, `channel=36`; `MASQUERADE` for `192.168.4.0/24` out of `eth0` in place; `FORWARD` policy `DROP` with the two rules; `ip_forward` is `1`; `ping -c 3 1.1.1.1` from the Pi: 0% packet loss.
29. Joined `RPi-WiFi-BSP` from the phone; it loaded a web page. On the Pi: `iw dev wlan0 station dump`: one station, 433.3 Mbit/s sent and 325.0 received; `dumpleases -f /var/run/udhcpd.leases`: one lease; `MASQUERADE` at 183 packets; `FORWARD`: 6425 packets (1.3 MB) `wlan0` to `eth0`, and 16014 packets (20 MB) of replies back.
30. Stopped the HTTP server on the laptop (**Problem 5**): nothing listens on port 8000. Stopped the serial recorder; nothing has `/dev/ttyUSB0` open.
31. Built the committed tree once more (`build/kas-build-15.log`), so the build folder no longer holds the last test image: no warnings; `VERSION_ID=0.9`, `/sbin/init` the normal link to `init.sysvinit`, and the manifest iteration 8's plus the same 12 packages (saved as `build/manifest-9.txt`). The bundle is 21 MB, its ext4 image 84 MB, and the SD card image 53 MB compressed (iteration 8's was 40 MB; the difference is the second slot).

Result: the image and the bundle build with no errors and no warnings, and the manifest is iteration 8's plus RAUC, its configuration and health check, glib, U-Boot's environment tools and `fw_env.config`, every difference explained (the kernel image was already there); the flashed card has the four partitions; the Pi boots through U-Boot, with its output on the serial console, into slot A, marked good; the four tests give the results the plan describes: the good update boots slot B and keeps it, the three refused bundles leave slot A's contents and state as they were, a slot whose access point does not come up is marked bad and the Pi goes back to the other, and a slot that panics is tried three times and the Pi goes back to the other; at the end the Pi runs 0.9.4 (not the plan's 0.9.1, because of Problem 3) from a slot marked good, no TCP port is listening, the laptop's HTTP server is stopped, the `MASQUERADE` rule is in place, and the phone joined, got an address and loaded a web page.

Found in this iteration, for later ones:

- The clock is still wrong. The certificates are now valid from 1970, so updates install whatever the Pi thinks the date is; but for the same reason their expiry is not really checked either. NTP would make both mean something.
- If both slots fail their checks, the Pi never stops: each is marked bad and rebooted in turn, and when neither has tries left U-Boot gives both 3 again (`No valid RAUC slot found. Resetting tries to 3`). A fallback (stop after so many rounds, or keep the last slot that was good) would need more in the boot script.
- A slot's root filesystem is as big as the bundle's ext4 (69.5 MiB, 16 MiB free), not its 512 MiB partition. `resize=true` on the slots in `system.conf`, with `resize2fs` in the image, would grow it after writing.
- The boot partition (`config.txt`, device trees, overlays, U-Boot and its script) is shared by both slots and no bundle updates it. A change there still needs the card taken out.
- The version check is a policy, not a protection: without secure boot anyone who can write to the SD card can put any image on it.
- The signing key is a file on the laptop. A product would keep the CA's key offline and sign in one controlled place (a hardware token through PKCS#11, which RAUC supports).
- Updates happen only by hand over serial: nothing on the Pi checks for them. An update server (hawkBit with `rauc-hawkbit-updater`) would add polling and staged rollouts; streaming installs (`rauc install http://...`) would save the download to `/data`.
- U-Boot's 2-second autoboot countdown stops on any key on the serial port.
- The kernel's command line, printed on the serial console at every boot, includes the Pi's Ethernet address (the firmware adds it).
- From earlier iterations, unchanged: udhcpd's 2-hour lease file writes, the `down` lines that leave `FORWARD` at `DROP`, clients on IPv4 only, and root with an empty password (development only, in `kas.yml`).

### 10. Let the Pi find and install updates by itself

Started and done Dec 16, 2026

Plan: in iteration 9 every update was started by hand, with `wget` and `rauc install` typed on the serial console. Here the Pi does that itself: it asks an update server on the network, through `eth0` (its uplink, the way a router gets its firmware), whether there is a newer version, and if so downloads it, installs it and reboots, and iteration 9's checks then keep the new slot or go back. Nobody types anything on the Pi. Four pieces:
- **The server: plain HTTP on the laptop, as in iteration 9.** It serves a folder with the bundles, named by version (`rpi-ap-bundle-0.10.1.raucb`), and one small file per machine, `rpi4-ap.latest`, with one line: the newest version and its bundle's file name. A script in the repo, `scripts/publish-update.sh`, copies a built bundle into the folder under its version and rewrites `rpi4-ap.latest`; it reads the version from the bundle itself (`rauc info`), not from the file name. The `.latest` file is not signed: it only says what to download, and the bundle's own signature is what decides whether it installs. The server's address is not committed: kas passes it to the build from the environment (`UPDATE_URL`), like the passphrase and the signing key, and the build stops if it is not set.
- **The updater on the Pi: `rpi-ap-updater`, a shell script in meta-ap** (busybox `wget`, `awk` and `logger`; the image has no cron), started at boot after `rauc-mark-good` and then running in the background. Every interval it fetches `rpi4-ap.latest`, compares the version with the running one (`VERSION_ID`, compared field by field as the pre-install handler does, so 0.10 is newer than 0.9), and if it is newer and not on its list of failed versions: downloads the bundle into `/data`, runs `rauc install`, deletes the bundle, notes the version as pending in `/data/rpi-ap-update/`, and reboots. If anything fails (the server cannot be reached, the download, the install), it logs why and tries again at the next interval. Everything it does goes to syslog and the serial console, tagged `rpi-ap-updater`. The interval is 1 hour in the product; `kas.yml` sets 2 minutes for development, next to the development login, so the tests do not wait hours.
- **No update loops.** A version that RAUC refuses, or that installs but does not survive its checks, would otherwise be installed again at every interval, and the Pi would roll back over and over. So at start the updater looks at the pending version: if the Pi is now running it, the update worked; if not (the new slot was rolled back), that version goes on the failed list in `/data/rpi-ap-update/failed` and is never tried again. A version RAUC refuses goes on the list at once. Only a newer version is tried after that.
- **The version scheme.** `DISTRO_VERSION` becomes 0.10, iteration 10's image, and the test bundles are 0.10.1 to 0.10.4.

The tests, in this order, starting from the image as flashed (0.10, slot A) with the serial console recorded but nothing typed into it until the last check; each step only publishes on the laptop and then waits:
- **Nothing to do:** the server has only 0.10 published. The Pi checks twice and logs that it is up to date.
- **Server down:** the laptop's HTTP server is stopped for one interval. The Pi logs that it cannot reach it and carries on; nothing is installed.
- **A good update, hands-off:** 0.10.1 is published. At its next check the Pi downloads and installs it, reboots into slot B, the checks mark B good, and the next check logs up to date.
- **A refused update:** 0.10.2, signed with iteration 9's unrelated key, is published. RAUC refuses it, the updater puts 0.10.2 on its failed list, and the next checks skip it without downloading it again.
- **A failed update:** 0.10.3, with iteration 9's broken hostapd channel, is published. The Pi installs it into slot A, the checks fail and it rolls back to B (0.10.1); the updater then puts 0.10.3 on its failed list and skips it at the next checks, so the Pi does not install it again.
- **Moving past it:** 0.10.4 (good) is published. The Pi installs it into A and keeps it.

Done when: the image builds with no errors and no warnings, and its package manifest is iteration 9's plus `rpi-ap-updater`, every difference explained; the six tests above give the results described, each shown by the serial log alone (U-Boot's choice of slot, RAUC's messages and the updater's and the checks' lines), and nothing is typed on the Pi from power-on to the end of the last test; then, over serial, `rauc status` and `fw_printenv` agree with the log; after the last test the Pi runs 0.10.4 from a slot marked good, `/data` holds no leftover bundle, `netstat -ltn` shows no TCP port listening (the updater only makes outgoing connections), the laptop's HTTP server is stopped, and iteration 5's checks still pass: the `MASQUERADE` rule is in place, and the phone joins, gets an address and loads a web page.

#### Problems encountered

Two problems, both small. One was in the updater and was fixed and committed; one was in the final check.

| # | Step | Symptom | Cause | Fix |
|---|------|---------|-------|-----|
| 1 | 12 | When RAUC refused 0.10.2, the updater's line gave as the reason ``Installing `/data/rpi-ap-update/update.raucb` failed``, which says only that it failed | The updater took the last line of RAUC's output that matched `failed`, `rejected` or the like, and RAUC's last line is that summary. The reason is on an earlier line, `Installation <id> failed: <reason>`, after a `rauc-event-Message: <time>: ` prefix and possibly colour codes | The updater strips colour codes and takes the text after `Installation <id> ` from the last such line. Checked on the laptop against a sample with colour codes, committed (`c9c41ee`), and built into 0.10.3 and 0.10.4 before they were published. On the Pi, under 0.10.4, an extra bundle 0.10.5 signed with the unrelated key gave `RAUC refused 0.10.5, not trying it again: failed: signature verification failed: Verify error: unable to get local issuer certificate` (step 15) |
| 2 | 18 | `dumpleases` on the Pi: `can't open '/var/run/udhcpd.leases'`, after the serial recorder had been stopped | udhcpd writes its lease file only every 2 hours or when sent `SIGUSR1` (iteration 4), and the `killall -USR1 udhcpd` used in iteration 9 was left out | Started the recorder again, appending to the same log, sent `SIGUSR1` and read the leases (step 19) |

Commands, in the order run, and why:

1. Checked what the image offers for running the updater: no `crond` or `crontab` in the root filesystem, but busybox has `wget`, `logger`, `sleep` and `start-stop-daemon`. So the updater is a shell loop started at boot. Checked also that the build's own `rauc` runs on the laptop outside the container, for the publish script: its interpreter is the build's uninative loader (`build/tmp/sysroots-uninative/x86_64-linux/lib/ld-linux-x86-64.so.2`), and called through that loader with the native sysroot's libraries it reads a bundle's version (`rauc info --no-verify`).
2. Wrote the updater, in meta-ap's new `recipes-core/rpi-ap-updater`:
   - `rpi-ap-updater`, the script, installed in `/usr/sbin`. At start it does nothing if the booted slot (`rauc.slot=` on the kernel command line) has `BOOT_<slot>_LEFT=0` in U-Boot's environment, that is, if `rauc-mark-good` has just marked it bad and the Pi is about to reboot; then it settles the last update: if `/data/rpi-ap-update/pending` names the running version, the update worked; if not, that version is appended to `/data/rpi-ap-update/failed`. Then, every interval: `wget` the `.latest` file; check that it is a version and a file name ending in `.raucb`; if the version is newer (compared field by field, as the pre-install handler does) and not in `failed`, download the bundle to `/data/rpi-ap-update/update.raucb`, `rauc install` it (output in `install.log`), delete the bundle, write `pending`, and `reboot`; if RAUC refuses it, append the version to `failed`. A version that RAUC refuses is not tried again even though the plan's second piece said a failed install is retried: a refusal is about the bundle, not the network, and retrying it would download it every interval. Each step is logged to `/dev/console` and syslog, tagged `rpi-ap-updater`;
   - `rpi-ap-updater.init`: `start-stop-daemon -S -b -m -p /var/run/rpi-ap-updater.pid`, at S99 in runlevels 2 to 5. `S99rpi-ap-updater` sorts after `S99rauc-mark-good`, so it starts once the booted slot has been kept or rejected;
   - `rpi-ap-updater.conf`, filled in at build time: `UPDATE_URL`, `MACHINE` and `INTERVAL` (`RPI_AP_UPDATE_INTERVAL`, 3600 s by default);
   - the recipe: stops the build if `UPDATE_URL` is not an `http://` or `https://` URL; `RDEPENDS` on `rauc`.

   Added `rpi-ap-updater` to `packagegroup-rpi-ap-update`; `DISTRO_VERSION = "0.10"`; in `kas.yml`, `UPDATE_URL` in `env` and an `update-checks` block setting `RPI_AP_UPDATE_INTERVAL = "120"`, marked development only. Wrote `scripts/publish-update.sh BUNDLE DIR`: it reads the bundle's version and compatible with the build's `rauc` (through the loader, as in step 1), copies it to `DIR/rpi-ap-bundle-VERSION.raucb`, and writes `DIR/COMPATIBLE.latest` to a temporary file and renames it, so the Pi never reads half a line.
3. Checked the version comparison on the laptop: 0.10 is newer than 0.9, 0.10.1 than 0.10, 1.0 than 0.10.4; 0.9 is not newer than 0.10, nor 0.10 than 0.10 or 0.10.1. Ran the publish script on iteration 9's 0.9.4 bundle: it wrote `0.9.4 rpi-ap-bundle-0.9.4.raucb`.
4. The builds: the iteration 9 `docker run` line plus `-e UPDATE_URL`, set to `http://<laptop>:8000` (the laptop's address on the home network, not written here; it is only in the built images). The 0.10 image (`build/kas-build-10-v0.10.log`): 60 of 3273 tasks run, no warnings. Then, as in iteration 9, each from a local change reverted after its build, the bundles `v0.10.1`, `v0.10.2-otherkey` (signed with the unrelated key), `v0.10.3-badchannel` (`channel=14`) and `v0.10.4`, copied to `build/ota-10/`, all with no warnings. The manifest is iteration 9's plus `rpi-ap-updater`. Mounted slot A of the image read-only: `/etc/rpi-ap-updater.conf` has the URL, `MACHINE=rpi4-ap` and `INTERVAL=120`; `/etc/rc5.d` has `S99rauc-mark-good` and then `S99rpi-ap-updater`; `VERSION_ID=0.10`.
5. Committed and pushed (`95ae53a`); the diff has no address or laptop path.
6. Published 0.10 alone (`scripts/publish-update.sh build/ota-10/v0.10.raucb build/updates-10`), and served `build/updates-10` with `python3 -m http.server 8000 --bind <laptop>`, its request log in `build/http-10.log`. `curl` of `rpi4-ap.latest`: `0.10 rpi-ap-bundle-0.10.raucb`.
7. Flashed the card (10.4 s) after `lsblk` showed it as `/dev/sda`; slot A has `VERSION_ID=0.10` and `S99rpi-ap-updater`. Started the serial recorder (`build/serial-10.log`). From here until step 16 nothing was typed on the Pi: each test was started by publishing on the laptop, and the results read from the serial log and the server's request log.
8. Test 1, nothing to do. The Pi booted slot A; `rauc-mark-good: access point up after 5 s and 5 s later`; `Starting rpi-ap-updater`; `rpi-ap-updater: up to date: running 0.10, the server has 0.10`, then the same every 2 minutes (the server's log has a request at 11:11:19, 11:13:19 and so on to 11:39:20). Then the Pi was power cycled by hand, and booted slot A again (U-Boot's `Loading Environment from FAT... OK` this time), and its updater carried on. Test 1 passes.
9. Test 2, server down: stopped the server at 11:43:11 (`kill` on its process ID; `ss -ltn` shows nothing on port 8000). At 11:45:06 the Pi logged `cannot reach the update server; trying again in 120 s`. Nothing was downloaded or installed. Test 2 passes.
10. Started the server again, then test 3, the hands-off update: published 0.10.1 at 11:45:17. At 11:47:06 the Pi fetched `rpi-ap-bundle-0.10.1.raucb`, then `installing 0.10.1`, `installed 0.10.1; rebooting into it`, `Stopping rpi-ap-updater`; `Found valid RAUC slot B`; `access point up after 5 s and 5 s later; marking this slot good`; `update to 0.10.1 worked: running it from slot B`; prompt `RPi Wi-Fi access point 0.10.1`; and at its next check `up to date: running 0.10.1, the server has 0.10.1` (11:47:50). Test 3 passes.
11. Test 4, a refused update: published 0.10.2 (the unrelated key) at 11:47:55. At 11:49:49 the Pi downloaded it; `installing 0.10.2`; `RAUC refused 0.10.2, not trying it again`, with the reason of **Problem 1**. The next two checks: `skipping 0.10.2: it failed before; running 0.10.1`. The server's log has one request for the bundle. Test 4 passes.
12. Fixed **Problem 1**, committed it, and built 0.10.3 and 0.10.4 again with the fix.
13. Test 5, a failed update: published 0.10.3 (`channel=14`) at 11:55:15. At 11:55:51 the Pi downloaded it, installed it and rebooted: `Found valid RAUC slot A`; after 60 s `rauc-mark-good: access point not up, or not steady, after 60 s; marking this slot bad and rebooting`; `Found valid RAUC slot B`; its check passed; `update to 0.10.3 was rolled back (running 0.10.1); not trying it again`; then `skipping 0.10.3: it failed before; running 0.10.1` at the next two checks. One request for the bundle. On slot A the updater did not get to start before the reboot, so its own check for a slot marked bad was not needed this time. Test 5 passes.
14. Test 6, moving past it: published 0.10.4 at 12:00:07. At 12:02:01 the Pi downloaded it, installed it into slot A and rebooted: `Found valid RAUC slot A`, marked good, `update to 0.10.4 worked: running it from slot A`, then `up to date: running 0.10.4, the server has 0.10.4` (12:02:44). Test 6 passes.
15. The fix for **Problem 1** was in 0.10.4 but not yet seen working, so one more bundle: 0.10.5, signed with the unrelated key, built (no warnings) and published. The Pi downloaded it at 12:04:44 and logged `RAUC refused 0.10.5, not trying it again: failed: signature verification failed: Verify error: unable to get local issuer certificate`, then `skipping 0.10.5`. In all, the Pi made 29 requests for `rpi4-ap.latest` (the server's log has two more, the `curl` checks from the laptop) and downloaded each bundle once. `grep -c 'login: root'` on the serial log: 0, so nothing had been typed on the Pi.
16. Stopped the server, then logged in over serial for the first time in this iteration. `VERSION_ID=0.10.4`; `rauc status`: booted and activated `rootfs.0 (A)`, both slots `good` (B still holds 0.10.1); `fw_printenv`: `BOOT_ORDER=A B`, 3 tries each, as the log implies. `/data/rpi-ap-update` holds only `failed` (`0.10.2`, `0.10.3`, `0.10.5`) and the last `install.log`: no bundle left. One `rpi-ap-updater` process.
17. `netstat -ltn`: no TCP port listening; `netstat -tn`: no connection either, the updater's being short and outgoing. Iteration 5's checks: `hostapd_cli -i wlan0 status`: `state=ENABLED`, `channel=36`; `MASQUERADE` for `192.168.4.0/24` out of `eth0` in place; `FORWARD` policy `DROP` with its two rules; `ip_forward` is `1`; `ping -c 3 1.1.1.1` from the Pi: 0% packet loss.
18. Joined `RPi-WiFi-BSP` from the phone; it loaded a web page. On the Pi: one station (130 Mbit/s sent, 58.5 received); `MASQUERADE` at 337 packets; `FORWARD`: 13312 packets (2.9 MB) `wlan0` to `eth0`, and 22861 packets (37 MB) of replies back. Stopped the recorder; then **Problem 2**.
19. Started the recorder again, `killall -USR1 udhcpd`, and `dumpleases -f /var/run/udhcpd.leases`: one lease, `192.168.4.10`. Stopped the recorder; nothing has `/dev/ttyUSB0` open.
20. Built the committed tree once more (`build/kas-build-16.log`), so the build folder does not end on a test version: no warnings, `VERSION_ID=0.10`, and the manifest iteration 9's plus `rpi-ap-updater` (saved as `build/manifest-10.txt`).

Result: the image builds with no errors and no warnings, and its manifest is iteration 9's plus `rpi-ap-updater`; the six tests give the results the plan describes, each shown by the serial log alone (U-Boot's choice of slot, the health check's lines and the updater's), and nothing was typed on the Pi from power-on to the end of the last test; the Pi found and installed two good versions by itself, logged a stopped server and carried on, and installed neither the refused version nor the rolled-back one a second time; afterwards, over serial, `rauc status` and `fw_printenv` agree with the log; the Pi runs 0.10.4 from a slot marked good, `/data` holds no leftover bundle, no TCP port is listening, the laptop's HTTP server is stopped, the `MASQUERADE` rule is in place, and the phone joined, got an address and loaded a web page.

Found in this iteration, for later ones:

- The update server is plain HTTP on the laptop, and its address is fixed in the image at build time. A product would use HTTPS, so the `.latest` file cannot be swapped on the way (today that can only stop updates or point at a bundle that will be refused), and a name rather than an address.
- The Pi reboots as soon as an update is installed, so the access point's clients lose Wi-Fi for about 40 s at any hour. A product would install at a set time of day, or wait until no client is joined.
- Every Pi installs a new version at its next check. Rolling a version out to some devices first (staged rollout) needs a server that knows the devices, such as hawkBit.
- A version on the failed list is skipped for good, even if what failed was outside the bundle (a power cut during the checks, say). Publishing a newer version is the way past it.
- The interval in `kas.yml` is 2 minutes for development; a product build leaves that block out and gets 1 hour.
- From earlier iterations, unchanged: no NTP, both slots failing loops forever, slot root filesystems not resized, the boot partition never updated, the version check a policy without secure boot, the signing key a file on the laptop, udhcpd's 2-hour lease file writes, the `down` lines that leave `FORWARD` at `DROP`, clients on IPv4 only, and root with an empty password (development only).

### 11. Update over Wi-Fi

Started and done Dec 16, 2026

Plan: until now the updates came in through `eth0`. Here the same mechanism works over Wi-Fi, for a device whose only network is the Pi's Wi-Fi as a client of another network. The access point does not run in this iteration: its job is taken by a second, made-up product on the same board, a Wi-Fi client whose only task here is to stay updatable. It is built as a second distro and image next to the access point's, the way a company builds two products on one board, so the access point's build does not change. Five pieces:
- **A second product: distro `rpi-wifi-client`.** It requires the `rpi-ap` distro and changes only what differs, with its own `DISTRO_VERSION` (0.11). Its image, `rpi-wifi-client-image`, has the boot packages, `os-release`, the Wi-Fi tools, the update packages, and `wpa_supplicant`; not hostapd, the DHCP server or iptables. It is built from its own kas file, `kas-wifi-client.yml`, which includes `kas.yml` and changes the distro, the target and the build's temporary folder (`tmp-wifi-client`, so the two products do not share one). Where a file differs between the two products, the client's version sits in a folder named after its distro next to the access point's (`files/rpi-wifi-client/`), which BitBake picks for that distro by itself (`FILESOVERRIDES` includes the distro).
- **Wi-Fi as the only network.** The client's `/etc/network/interfaces` has `lo` and `wlan0` only, no `eth0`: `wlan0` gets its address by DHCP (busybox `udhcpc`), after `wpa_supplicant` (2.10, from poky) has started on it to join the network. Only `wpa_supplicant` itself goes into the image, not the extras poky's recipe recommends (`wpa_cli`, `wpa_passphrase`, plugins). The network's name and passphrase are not committed: kas passes them from the environment (`WIFI_CLIENT_SSID`, `WIFI_CLIENT_PSK`), and a bbappend writes `/etc/wpa_supplicant.conf`, readable only by root, with the passphrase turned into its 256-bit key at build time (as `wpa_passphrase` does), so the passphrase itself is not on the Pi. The build stops if they are not set. The network is the home Wi-Fi, where the laptop's update server is; the log names neither.
- **Its own compatible.** An access point bundle must not install on the client, nor the other way round. RAUC's compatible becomes a variable: `rpi4-ap` for the access point, as now, and `rpi4-wifi-client` for the client. The bundle recipe takes the same variable, and the client gets its own bundle recipe, `rpi-wifi-client-bundle`. The updater reads the compatible from `/etc/rauc/system.conf` instead of its own configuration, so the client asks for `rpi4-wifi-client.latest`.
- **Its own health check.** For a device updated over Wi-Fi, the one thing an update must never break is the Wi-Fi: a slot that cannot join the network can never be updated again. So the client's `rauc-mark-good` keeps a new slot only if, within 60 s and still 5 s later, `wlan0` is joined to a network (`iw dev wlan0 link`) and has an IPv4 address; otherwise it marks the slot bad and reboots, as the access point's does.
- **The update interval** stays 1 hour, 2 minutes in development.

Expected trouble: busybox `ifup` does not know `wpa_supplicant`'s options in `interfaces`, so it is started with `pre-up` and stopped with `post-down` lines; `udhcpc` may give up if the network is not joined yet when it starts. The home Wi-Fi may be on a channel the Pi's regulatory settings do not allow a client on. Each would be logged as a problem and its cause found.

The tests, in this order, with the `eth0` cable unplugged throughout, so Wi-Fi is the only way in, the serial console recorded and nothing typed into it until the last check, the laptop on the home Wi-Fi with the update server on it, starting from the client image as flashed (0.11, slot A):
- **It joins and checks:** the Pi boots, joins the home Wi-Fi, the health check marks slot A good, and the updater logs that it is up to date. The server's log shows its requests.
- **A good update over Wi-Fi:** 0.11.1 is published. The Pi downloads it over Wi-Fi, installs it into slot B, reboots, joins again, and B is marked good.
- **An update that breaks the Wi-Fi:** 0.11.2, built with a wrong Wi-Fi passphrase (a local change to the environment, not committed), is published. The Pi installs it into slot A and reboots; slot A cannot join, so the health check marks it bad after 60 s and the Pi goes back to B (0.11.1), which joins again. The updater then puts 0.11.2 on its failed list and skips it.
- **Moving past it:** 0.11.3 (good) is published, and the Pi installs it into slot A and keeps it.

Done when: the client image and its bundle build with no errors and no warnings, its package manifest is the access point's (iteration 10's) less hostapd, the DHCP server's script and iptables with what they alone need, plus `wpa-supplicant`, every difference explained; the access point's image still builds, with iteration 10's manifest; `/etc/wpa_supplicant.conf` is readable only by root and holds no passphrase, and neither the network's name nor its passphrase is in any committed file; the tests above give the results described, shown by the serial log and the server's log, with nothing typed on the Pi until after the last one; after the last test the Pi runs 0.11.3 from a slot marked good, `netstat -ltn` shows no TCP port listening, and the laptop's HTTP server is stopped.

#### Problems encountered

Two problems, both small: one in the image, found by comparing manifests before anything ran on the Pi, and one in the test set-up.

| # | Step | Symptom | Cause | Fix |
|---|------|---------|-------|-----|
| 1 | 6 | The client's first manifest had, besides `wpa-supplicant` and its libraries, `dbus-1`, `dbus-common`, `dbus-tools`, `shadow`, `shadow-base`, `shadow-securetty`, `util-linux-sulogin`, `libcrypt2`, `libattr1` and `libexpat1`. The D-Bus daemon would have started at boot | `wpa_supplicant` links to libdbus (`dbus-lib`, poky builds it with its D-Bus interface), and `dbus-lib` recommends `dbus`, the daemon, which needs `shadow` to add its user. `wpa_supplicant` here is started without `-u`, so it never uses D-Bus | `dbus-1` added to the client image's `BAD_RECOMMENDATIONS`, with a comment. The manifest then differs from the access point's only as planned (step 7) |
| 2 | 12 | Before the client had booted, the server's log had four requests for `rpi4-ap.latest`, answered 404, and the serial log one line, `rpi-ap-updater: cannot reach the update server` | The Pi was still running iteration 10's system, 0.10.4, from memory after its card had been taken out to be flashed: its updater asked for the access point's file over `eth0` until the cable was unplugged, and then could not reach the server. Not a problem with the image | The Pi was powered off, the new card put in and the Pi powered on, with the recorder already running (step 13). The client's requests come from a third address, its own on the home Wi-Fi |

Commands, in the order run, and why:

1. Made RAUC's compatible a variable, so two products on one machine can each have their own: `RAUC_SYSTEM_COMPATIBLE ?= "${MACHINE}"` in the `rpi4-ap` machine; `system.conf` has `compatible=@RAUC_SYSTEM_COMPATIBLE@`, filled in by the `rauc-conf` bbappend (with `vardeps`, so a change rebuilds it); `rpi-ap-bundle` takes `RAUC_BUNDLE_COMPATIBLE` from it. The updater now reads the compatible from `/etc/rauc/system.conf`, and asks for `<compatible>.latest`, so its configuration lost `MACHINE` and the recipe its `PACKAGE_ARCH = "${MACHINE_ARCH}"`.
2. Wrote the second product in meta-ap:
   - `conf/distro/rpi-wifi-client.conf`: `require conf/distro/rpi-ap.conf`, then `DISTRO = "rpi-wifi-client"`, `DISTRO_NAME = "RPi Wi-Fi client"`, `DISTRO_VERSION = "0.11"` and `RAUC_SYSTEM_COMPATIBLE = "rpi4-wifi-client"`. The machine's `?=` is read before the distro, so the distro's value wins;
   - `recipes-core/images/rpi-wifi-client-image.bb`: `packagegroup-core-boot`, `os-release`, `packagegroup-rpi-ap-wifi` (`iw`), `wpa-supplicant` and `packagegroup-rpi-ap-update`; the same `wifi-test` image feature as the access point's, so `kas.yml`'s development block is valid for both; `BAD_RECOMMENDATIONS` for `shared-mime-info` and for `wpa_supplicant`'s `cli`, `passphrase` and `plugins` packages;
   - `recipes-core/init-ifupdown/files/rpi-wifi-client/interfaces`: `lo` and `wlan0` only. `wlan0` is `inet manual`, with `up` lines that start `wpa_supplicant -B -D nl80211` and `udhcpc -b -R`, and `down` lines that stop both. `-b` makes `udhcpc` go to the background if it has no lease after its first tries, and keep asking, so a network that is not there at boot neither holds the boot up nor leaves the Pi without an address for good;
   - `recipes-core/rauc/files/rpi-wifi-client/rauc-mark-good.init`: the access point's check with `ap_up` replaced by `wifi_up`: `iw dev wlan0 link` says `Connected to`, and `ip -4 addr show dev wlan0` has an address; within 60 s, and still 5 s later. In `rauc_%.bbappend`, `rauc-mark-good`'s extra runtime dependencies became `MARK_GOOD_RDEPENDS`: `iw iptables`, or `iw` for the client (`MARK_GOOD_RDEPENDS:rpi-wifi-client`);
   - `recipes-core/bundles/rpi-wifi-client-bundle.bb`: `rpi-ap-bundle` with `RAUC_SLOT_rootfs = "rpi-wifi-client-image"`.

   The two folders named `rpi-wifi-client` are found by BitBake for that distro alone: `FILESOVERRIDES` (bitbake.conf) includes `DISTROOVERRIDES`, which is the distro's name, so `files/rpi-wifi-client/interfaces` is used before `files/interfaces` in the client's build and never in the access point's.
3. Wrote `recipes-connectivity/wpa-supplicant/wpa-supplicant_%.bbappend`: after `do_install` it replaces poky's sample `/etc/wpa_supplicant.conf` with one network, from `WIFI_CLIENT_SSID` and `WIFI_CLIENT_PSK`. It stops the build unless the name is 1 to 32 bytes and the passphrase 8 to 63 printable ASCII characters. It writes the name in hex (`ssid=<hex>`, which `wpa_supplicant` accepts for any name) and, in place of the passphrase, the 256-bit key WPA2 uses (`psk=<64 hex digits>`): PBKDF2-HMAC-SHA1 over the passphrase with the name as salt and 4096 rounds, as `wpa_passphrase` computes it, with Python's `hashlib`. Also `country=US`, as the access point's `hostapd.conf`, and `key_mgmt=WPA-PSK`. Mode `0600`. Wrote `kas-wifi-client.yml`: includes `kas.yml`, sets `distro: rpi-wifi-client`, `target: rpi-wifi-client-image`, `TMPDIR = "${TOPDIR}/tmp-wifi-client"` (downloads and shared state stay shared), and `WIFI_CLIENT_SSID` and `WIFI_CLIENT_PSK` in `env`.
4. Built the access point (`kas.yml`, `rpi-ap-image rpi-ap-bundle`): 60 of 3273 tasks run, no warnings. Its manifest is iteration 10's but for one line, `rpi-ap-updater` now built for `cortexa72` rather than `rpi4_ap`, since its configuration no longer names the machine (step 1); its `system.conf` still has `compatible=rpi4-ap`.
5. Saved the home Wi-Fi's name and passphrase in two files on the laptop, readable only by their owner, typed into a script's prompts (the passphrase not shown) and never seen here; the docker command of the earlier iterations passes them to kas as `WIFI_CLIENT_SSID` and `WIFI_CLIENT_PSK`. Neither is written in this log.
6. Built the client (`kas-wifi-client.yml`, `rpi-wifi-client-image rpi-wifi-client-bundle`): 150 of 3291 tasks run, no warnings. Its manifest against the access point's: **Problem 1**.
7. Built it again: no warnings. The manifest is the access point's less `hostapd`, `busybox-udhcpd`, `iptables` and its extension packages (`iptables-module-*`), the 12 NAT kernel modules and `packagegroup-rpi-ap-ap` and `-nat`, plus `wpa-supplicant`, `libdbus-1-3` (it links to it) and `libnl-route-3-200` (as `libnl` and `libnl-genl` already in the image for `iw`). Saved as `build/manifest-11-client.txt`. In its root filesystem: `/etc/wpa_supplicant.conf` mode `-rw-------`, and `grep -F -f` with each of the two files finds neither the passphrase nor the name in it; recomputing the key from the two files (Python, as in step 3) gives the `ssid` and `psk` lines in it; `VERSION_ID=0.11`; `compatible=rpi4-wifi-client`; `rc5.d` has `S01networking`, `S99rauc-mark-good` and `S99rpi-ap-updater`, and no `dbus`; `interfaces` as in step 2.
8. Built the test bundles from local changes, each reverted after its build, and copied them to `build/ota-11/`: `v0.11.1`; `v0.11.2-wrongpsk`, with the client's passphrase taken from a file holding a wrong one (its build ran `wpa-supplicant`'s `do_install` again, which the other two took from shared state); `v0.11.3`. No warnings. `rauc info` (through the publish script) shows each with its version and `Compatible: 'rpi4-wifi-client'`.
9. Changed `scripts/publish-update.sh` to name a published bundle `<compatible>-<version>.raucb`, not `rpi-ap-bundle-<version>.raucb`, which would have been wrong for the client.
10. Committed and pushed (`8d8a41e`), after checking that the diff has no laptop path, no address but the access point's own, and neither the network's name nor its passphrase (`grep -F -f` with each file: 0 lines).
11. Published 0.11 alone in `build/updates-11` and served it with `python3 -m http.server 8000 --bind <laptop>`, the laptop's address on the home Wi-Fi (`ip -o -4 addr`: it is on the laptop's Wi-Fi interface); its log in `build/http-11.log`. Flashed the card (`bmaptool copy`, 9.9 s); slot A has `VERSION_ID=0.11`, `compatible=rpi4-wifi-client` and `/etc/wpa_supplicant.conf` at `600 root`. Started the serial recorder (`build/serial-11.log`).
12. **Problem 2**.
13. With the `eth0` cable unplugged, the new card in and the Pi powered on, test 1, it joins and checks: U-Boot `Found valid RAUC slot A`; `Successfully initialized wpa_supplicant`; `udhcpc: lease of <address> obtained` from the home network's router; `rauc-mark-good: Wi-Fi joined with an address after 0 s and 5 s later; marking this slot good`; `rpi-ap-updater: up to date: running 0.11, the server has 0.11` (12:55:18 in the server's log); prompt `RPi Wi-Fi client 0.11`. From here until step 17 nothing was typed on the Pi. Test 1 passes.
14. Test 2, a good update over Wi-Fi: published 0.11.1 at 12:55:24. At 12:57:18 the Pi fetched `rpi4-wifi-client-0.11.1.raucb`; `installed 0.11.1; rebooting into it`; `Found valid RAUC slot B`; a lease again; `Wi-Fi joined with an address after 0 s and 5 s later; marking this slot good`; `update to 0.11.1 worked: running it from slot B`; `up to date: running 0.11.1, the server has 0.11.1` (12:57:54). Test 2 passes.
15. Test 3, an update that breaks the Wi-Fi: published 0.11.2 (the wrong passphrase) at 12:58:04. At 12:59:55 the Pi downloaded it, installed it into slot A and rebooted: `Found valid RAUC slot A`; `Successfully initialized wpa_supplicant`, then `udhcpc: broadcasting discover` three times and `no lease, forking to background`, since the network was never joined; after 60 s `rauc-mark-good: Wi-Fi not joined, or no address, or not steady, after 60 s; marking this slot bad and rebooting`; `Found valid RAUC slot B`; a lease; slot B kept; `update to 0.11.2 was rolled back (running 0.11.1); not trying it again`; then `skipping 0.11.2: it failed before; running 0.11.1` at the next two checks (13:02:01, 13:04:01). One request for the bundle. Test 3 passes.
16. Test 4, moving past it: published 0.11.3 just after 13:04:01. At 13:06:01 the Pi downloaded it, installed it into slot A and rebooted: `Found valid RAUC slot A`, Wi-Fi joined, slot kept, `update to 0.11.3 worked: running it from slot A`, then `up to date: running 0.11.3, the server has 0.11.3` (13:06:38). Test 4 passes. `grep -c 'login: root'` on the serial log: 0. The server's log has requests from three addresses: the laptop (one `curl` check), the old system's (**Problem 2**) and the client's, which made 11 requests for `rpi4-wifi-client.latest` and one for each bundle.
17. Stopped the server (`kill` on its process ID), then logged in over serial. `VERSION_ID=0.11.3`; `rauc status`: `Compatible: rpi4-wifi-client`, booted and activated `rootfs.0 (A)`, both slots `good` (B holds 0.11.1); `fw_printenv`: `BOOT_ORDER=A B`, 3 tries each; `/data/rpi-ap-update` holds `failed` (`0.11.2`) and the last `install.log`, no bundle; `netstat -ltn`: no TCP port listening; running: `wpa_supplicant`, `udhcpc` and `rpi-ap-updater`, no D-Bus daemon; `eth0` has no IPv4 address; `iw dev wlan0 link`: connected, 5180 MHz (channel 36), −27 dBm; the default route is through `wlan0`; `/etc/wpa_supplicant.conf` is `-rw-------`; `ping -c 3 1.1.1.1`: 0% packet loss. Stopped the recorder.
18. Built the committed tree once more (`build/kas-build-11-client-final.log`), so the build folder does not end on a test version: no warnings, `VERSION_ID=0.11`, the manifest as in step 7.

Result: the client image and its bundle build with no errors and no warnings, and its manifest is the access point's less the access point, its DHCP server and NAT, plus `wpa-supplicant` and the two libraries it links to; the access point's image still builds, its manifest iteration 10's but for the updater's architecture; `/etc/wpa_supplicant.conf` is readable only by root and holds neither the passphrase nor the name in plain text, and neither is in a committed file; with `eth0` unplugged, the Pi joined the home Wi-Fi, found and installed two good versions over it by itself, rejected and rolled back the version that could not join, recorded it and skipped it, shown by the serial log and the server's log with nothing typed on the Pi; afterwards it runs 0.11.3 from a slot marked good, no TCP port is listening, and the laptop's HTTP server is stopped.

Found in this iteration, for later ones:

- The client's host name is still `rpi4-ap`, the machine's (`hostname` in poky's `base-files` defaults to `MACHINE`). Each product would set its own.
- A slot that cannot join its network is rejected, but so is a good slot booted while the network is down (a router restarting, say): the health check cannot tell the two apart, and the version goes on the failed list. A product would wait longer, or check the new slot against something the old one could reach.
- The client knows one network, fixed at build time. A product would let its owner set it on the device (a setup mode, Bluetooth, or a button that starts WPS) and keep it in `/data`, so an update cannot lose it either.
- `wpa_supplicant` is built with its D-Bus interface, which brings `libdbus` though nothing uses it. A `defconfig` without it would drop the library.
- From earlier iterations, unchanged: plain HTTP and a fixed server address, no staged rollouts, no NTP, both slots failing loops forever, slot root filesystems not resized, the boot partition never updated, the version check a policy without secure boot, the signing key a file on the laptop, and root with an empty password (development only).

### 12. Judge only a new slot, and do not blame it for a missing network

Started and done Dec 16, 2026

Plan: iteration 11's health check on the Wi-Fi client runs at every boot and needs the network: `wlan0` joined, with an address, within 60 s. That catches an update that breaks the Wi-Fi, but it cannot tell it from a network that is not there. A router takes a minute or two to start, so after a power cut that takes out both, the Pi boots first, marks its running slot bad (a good slot, perhaps used for months), reboots into the other one, marks that bad too if the router is still not up, and is left with no slot to boot. And a good update booted while the router restarts is rejected and never tried again. Two changes:
- **Only a new slot is judged.** A slot is new from its installation until its first boot has decided on it. RAUC's post-install handler, a new script `/usr/lib/rauc/post-install` in `system.conf`'s `[handlers]` (beside iteration 9's pre-install), writes the boot name of the slot just installed (`A` or `B`, from `RAUC_TARGET_SLOTS` and `RAUC_SLOT_BOOTNAME_<N>`) to `/data/rauc/new-slot`, whoever ran `rauc install`. At boot, `rauc-mark-good` reads it and the booted slot (`rauc.slot=` on the kernel command line): if they differ, or there is no such file, the slot is not new, and it is marked good at once, with no check, which also gives it its tries back in U-Boot (without that, three ordinary boots would use them up); a slot that names the other one means the new slot was rolled back, so the file is removed. If they are the same, the slot is new and is checked; the file is removed once the check has decided. This is for both products, through one script in the shared layer: the access point's check stays as it is, but it too then runs only on a new slot.
- **A new slot is not blamed for a missing network** (Wi-Fi client). The check sorts what it sees every 10 s: joined with an address, still so 5 s later: good. The network is seen in a scan (`iw dev wlan0 scan`; the name compared with `/etc/wpa_supplicant.conf`'s, in hex) but not joined within 120 s of first being seen: bad, since the new slot cannot join a network that is there, as with a wrong passphrase. Scanning does not work at all (no `wlan0`, or every scan fails) for 120 s: bad, as the update has broken the Wi-Fi itself. Scanning works but the network is not among what it finds: the network is away, which is not the slot's fault, so the check waits, with no limit, logging every minute. The wait runs in the background, so the boot finishes. While the booted slot is new and undecided, the updater does not check for updates: installing into the other slot then would overwrite the only slot known to work. If the Pi is power cycled during the wait, U-Boot takes one of the new slot's tries each time, and after three it boots the old slot, as before.

The Wi-Fi client's version becomes 0.12; the access point's distro is not changed, but its image is built and its manifest compared. The test network is a phone's hotspot, not the home Wi-Fi, so it can be switched off and on without taking the house offline: the client image is built with the hotspot's name and passphrase (in the same two files as in iteration 11, changed for the tests and changed back afterwards), and the laptop, with the update server, joins the hotspot too.

The tests, in this order, with the serial console recorded and the `eth0` cable unplugged; the updater's own path (tests 3 and 5) with nothing typed on the Pi, and test 2 with commands typed, since it needs the hotspot switched off at one exact point:
- **Ordinary boots without the network:** the Pi runs 0.12 from slot A, as flashed; the hotspot is switched off and the Pi power cycled four times. Each time it boots slot A, `rauc-mark-good` logs that the slot is not new and keeps it, and the updater logs that it cannot reach the server. Iteration 11's image would have marked slot A bad at the first of these boots.
- **A new slot while the network is away:** with the hotspot on, 0.12.1 is downloaded and installed by hand over serial (`wget`, then `rauc install`); `/data/rauc/new-slot` names B. The hotspot is switched off, then `reboot`: slot B boots, the check logs that scanning works and the network is not there, and waits, and the updater logs that it is waiting for the slot to be decided. After at least 3 minutes the hotspot is switched on again: B joins, is marked good, and the updater starts checking.
- **A new slot that cannot join a network that is there:** 0.12.2, built with a wrong passphrase, is published, with the hotspot on. The Pi installs it into slot A; A boots, sees the network but cannot join it, and after 120 s is marked bad; the Pi goes back to B, which is not new and is kept at once, and the updater records 0.12.2 as rolled back and skips it.
- **Moving past it:** 0.12.3 (good) is published, installed into slot A by the updater and kept.

Done when: the client image and its bundle build with no errors and no warnings, and its manifest is iteration 11's; the access point's image builds with no warnings and its manifest is iteration 11's; the tests above give the results described, shown by the serial log and the server's log; after the last test the Pi runs 0.12.3 from a slot marked good, with both slots' tries at 3, no `/data/rauc/new-slot`, no TCP port listening, the laptop's HTTP server stopped, and the client image built again with the home Wi-Fi.

#### Problems encountered

Three problems: one in the new check, found on the Pi and fixed, and two in the test set-up.

| # | Step | Symptom | Cause | Fix |
|---|------|---------|-------|-----|
| 1 | 15 | Slot A, with 0.12.2 (wrong passphrase), never decided: for more than 10 minutes it logged `scanning works, but the network is not there`, while the laptop was joined to the hotspot and the Pi's own `iw dev wlan0 scan` listed it (step 13) | `network_seen` gave awk the name as iw prints it, `\xNN` escapes and all, with `awk -v want=...`. POSIX awk turns escapes in a `-v` value into the bytes they stand for, so `want` held the real name and could never equal iw's escaped text. The hotspot's name has a curly apostrophe (three bytes in UTF-8) and ends with a space, so it is printed with escapes. The test on the laptop (step 5) used a name without any. In test 2 the slot was kept anyway, because the join (`wifi_up`) does not use the name | The name goes to awk through the environment (`want="$ssid_iw" awk '... ENVIRON["want"]'`), which awk does not unescape. Checked on the laptop with the hotspot's name in the stubs, committed (`ed47878`), and built into two new bundles, 0.12.3 (wrong passphrase) and 0.12.4. Slot A was left to U-Boot's limit of three tries (step 16) |
| 2 | 13 | During test 2 the Pi stopped printing at 14:08:52 and did not answer on the serial console; it had no LED lit | The Pi had lost power (its supply or cable), not frozen: a frozen Pi keeps its red LED on. Not the image | Power restored (step 13). It made test 2 also a power cut during the wait |
| 3 | 13 | After the hotspot was switched on again, neither the Pi nor, at first, the laptop saw it for minutes, though the phone said it was on | The phone (an iPhone) stops advertising its hotspot while the phone is locked: it keeps serving devices joined to it, but new ones cannot find it | The phone's screen kept awake, on its hotspot settings page, for the rest of the tests |

Commands, in the order run, and why:

1. Wrote `files/new-slot.sh` in meta-ap's `recipes-core/rauc`, installed as `/usr/lib/rauc/new-slot.sh` by the `rauc-conf` bbappend: `booted_slot` (from `rauc.slot=` on the kernel command line), `new_slot` (the contents of `/data/rauc/new-slot`), `booted_slot_is_new` and `forget_new_slot`. Wrote `files/post-install`, installed as `/usr/lib/rauc/post-install` and named in `system.conf`'s `[handlers]`: for each slot in `RAUC_TARGET_SLOTS` whose `RAUC_SLOT_CLASS_<N>` is `rootfs`, it writes `RAUC_SLOT_BOOTNAME_<N>` to `/data/rauc/new-slot` (RAUC's documentation lists those variables for handlers).
2. Gave both `rauc-mark-good` scripts the same start: if the booted slot is not the new one, it is kept at once (`rauc status mark-good`), and if the file names the other slot, that slot was rolled back and the file is removed. A decision either way removes the file. The access point's check is otherwise unchanged.
3. Rewrote the client's check, `files/rpi-wifi-client/rauc-mark-good.init`, as the plan describes: every 10 s, joined with an address and still so 5 s later keeps the slot; the network seen in a scan but not joined within 120 s of first being seen rejects it; scanning failing for 120 s rejects it; scanning working without the network waits, logging every minute. The network's name is read from `/etc/wpa_supplicant.conf`, in hex, and turned by awk into the form iw prints, which iw's source (`print_ssid_escaped` in `util.c`) defines: a byte as itself if it is printable and not a space or backslash, a space as itself unless first or last, anything else as `\xNN`. When `iw dev wlan0 scan` fails with `-16` (busy, `wpa_supplicant` scanning), scanning works, and the last results are read with `iw dev wlan0 scan dump`. Time is from `/proc/uptime`. The check runs in the background, with its lines written to `/dev/console`.
4. Made `rpi-ap-updater` wait, before anything else, while the booted slot is new, logging it once. `rauc` only recommends its configuration (`virtual-rauc-conf`), so `rauc-mark-good` and `rpi-ap-updater` now depend on it, for `new-slot.sh`. Set the client's `DISTRO_VERSION` to 0.12.
5. Checked the client's check on the laptop: a copy with its paths pointed at a scratch folder, run by `/bin/sh` with stubs for `iw`, `ip`, `rauc`, `reboot` and `sleep`, the last moving a fake clock. Joined at once: kept at 5 s. Network away for 200 s, then seen and joined at 230 s: a line a minute, kept at 235 s. Seen and never joined: rejected at 120 s. Scanning failing: rejected at 120 s. Scanning busy (results from the dump) and joined at 150 s: kept. Not new, and the file naming the other slot: kept at once, the file removed. The name in these stubs had no escapes (**Problem 1**).
6. Built the access point: no warnings, the same packages as in iteration 11, and `/usr/lib/rauc` holds `new-slot.sh`, `post-install` and `pre-install`. Built the client with the home Wi-Fi: no warnings, the same packages as in iteration 11. Committed and pushed (`4f11f38`).
7. For the tests, the client's network became the phone's hotspot: the home network's two files were copied aside, unread; the hotspot's name was written to the name file from the bytes `nmcli` reports (it has a curly apostrophe and a trailing space, hard to type), and its passphrase typed into a script's prompt, not shown. `cmp` of that file with the passphrase NetworkManager joined the hotspot with: the same. The laptop joined the hotspot (`nmcli --ask device wifi connect <BSSID>`), and the update server bound to its address there.
8. Built the client image, 0.12, and bundles 0.12.1, 0.12.2 (the wrong passphrase file, as in iteration 11) and 0.12.3, all with no warnings. In the image, recomputing the key from the two files gives `/etc/wpa_supplicant.conf`'s lines, and the update URL is the laptop on the hotspot. Flashed the card (9.9 s); slot A has `VERSION_ID=0.12` and the `post-install=` line. Published 0.12 alone in `build/updates-12`, served it, and started the serial recorder (`build/serial-12.log`).
9. With `eth0` unplugged and the hotspot on, the first boot: `Found valid RAUC slot A`; a lease; `rauc-mark-good: slot A is not new; keeping it` (a freshly flashed slot was never installed by RAUC); `up to date: running 0.12, the server has 0.12`.
10. Test 1, ordinary boots without the network: the hotspot switched off, the Pi power cycled four times. Each boot: `Found valid RAUC slot A`, no lease, `slot A is not new; keeping it`, `cannot reach the update server`. Test 1 passes; iteration 11's check would have marked slot A bad at the first.
11. The hotspot on again, and the laptop back on it: the Pi rejoined by itself and was up to date. Test 2, a new slot while the network is away, by hand over serial: 0.12.1 copied into the server's folder as `manual-0.12.1.raucb`, not named in `rpi4-wifi-client.latest`, so the updater did not take it; `wget` to `/data`, then `rauc install`: `Starting post install handler: /usr/lib/rauc/post-install`, `Slot B is new: its first boot will decide whether it is kept`, `Installation ... succeeded`; `/data/rauc/new-slot` is `B` and `BOOT_ORDER=B A`.
12. The hotspot switched off, then `reboot` typed at 13:59:22: `Found valid RAUC slot B`; `slot B is new; checking that it can join the Wi-Fi network`; `scanning works, but the network is not there after 0 s: not the slot's fault; waiting for it`; `rpi-ap-updater: slot B is new and not yet kept; waiting for rauc-mark-good before checking for updates`; then the same line every minute.
13. After about 5 minutes the hotspot was switched on, but the Pi did not see it (**Problem 3**), and at 541 s the Pi went silent (**Problem 2**). Power restored: U-Boot booted slot B again, on its second try, and the check started over and waited. With the phone's screen woken, the hotspot appeared; `iw dev wlan0 scan` on the Pi (busy at first, then the dump and a fresh scan) listed it, its name in iw's escaped form (`\xe2\x80\x99` for the apostrophe, `\x20` for the last space), on 2437 MHz. At 283 s: `Wi-Fi joined with an address after 283 s and 5 s later; marking slot B good`. `fw_printenv`: `BOOT_B_LEFT=3`; `/data/rauc` holds no `new-slot`; the updater went back to its checks. Test 2 passes: slot B waited, through a power cut, for about 15 minutes without the network, and was kept once it could join.
14. The laptop back on the hotspot. Test 3, from here with nothing typed: published 0.12.2 at 14:39:03. At 14:41:02 the Pi downloaded it, installed it into slot A and rebooted: `slot A is new`; the updater waiting; then only `the network is not there`, for more than 10 minutes, with the hotspot visible: **Problem 1**.
15. Fixed **Problem 1** (`ed47878`) and built 0.12.3 (wrong passphrase) and 0.12.4, both with no warnings and the fix.
16. Slot A, holding 0.12.2 with the old check, would wait for ever, which is what U-Boot's tries are for: three more power cycles. The first two booted slot A, which waited again; on the third its tries were used up: `Found valid RAUC slot B`, `new slot A was not kept (rolled back)`, `slot B is not new; keeping it`, `update to 0.12.2 was rolled back (running 0.12.1); not trying it again`, `skipping 0.12.2`.
17. Test 3 again: published 0.12.3 at 14:56:06. At 14:57:17 the Pi downloaded it, installed it into slot A and rebooted: `the network is there (seen after 0 s); it must be joined within 120 s`; at 61 s one scan failed with an error other than busy (`Wi-Fi scanning does not work`), which started the count again; `the network is there (seen after 71 s)`; then `the network has been there for 120 s but was not joined; marking slot A bad and rebooting`; `Found valid RAUC slot B`; `slot B is not new; keeping it`; `update to 0.12.3 was rolled back (running 0.12.1); not trying it again`. Test 3 passes.
18. Test 4: published 0.12.4 at 15:01:51. At 15:03:44 the Pi downloaded it, installed it into slot A and rebooted: `the network is there (seen after 0 s)`; `Wi-Fi joined with an address after 28 s and 5 s later; marking slot A good`; `update to 0.12.4 worked: running it from slot A`; `up to date: running 0.12.4, the server has 0.12.4`. Test 4 passes.
19. Stopped the server, then over serial: `VERSION_ID=0.12.4`; `rauc status`: booted and activated `rootfs.0 (A)`, both slots `good`; `fw_printenv`: `BOOT_ORDER=A B`, `BOOT_A_LEFT=3`, `BOOT_B_LEFT=3`; `/data/rauc` holds only RAUC's `central.raucs`, no `new-slot`; `failed` holds `0.12.2` and `0.12.3`; `netstat -ltn`: no TCP port listening. Stopped the recorder.
20. Put the home network's two files back, the laptop back on the home Wi-Fi, and built the client once more (`build/kas-build-12-client-final.log`): no warnings, `VERSION_ID=0.12`, the same packages as in iteration 11 (`build/manifest-12-client.txt`), and recomputing the key from the two files gives `/etc/wpa_supplicant.conf`'s lines.

Result: the client image and its bundle, and the access point's image, build with no errors and no warnings, with iteration 11's packages; only the first boot from a slot RAUC has just installed is judged, and every other boot keeps its slot, so four boots without the network kept slot A; a new slot booted without the network waited for it, through a power cut, and was kept once it could join; a new slot that could see the network but not join it was rejected after 120 s, rolled back and skipped, and a good one was kept, by the updater with nothing typed; a new slot that never decided was given up by U-Boot after three tries; afterwards the Pi runs 0.12.4 from a slot marked good, both slots have their 3 tries, there is no `/data/rauc/new-slot`, no TCP port is listening, the laptop's HTTP server is stopped, and the client is built again with the home Wi-Fi.

Found in this iteration, for later ones:

- A network that is there but not advertised (a phone's hotspot while it is locked, or a hidden network) counts as away, so a new slot waits rather than being rejected. Waiting is the safe side; U-Boot's tries still end it at the next power cycles.
- One failed scan restarts the 120 s count, which delays a rejection; counting failures over a window would not.
- A new slot that waits a long time keeps the updater waiting too: no update can replace it until it joins or U-Boot gives it up.
- The access point's check is still the iteration 9 one on a new slot: 60 s for hostapd and NAT.
- From earlier iterations, unchanged: the client's host name `rpi4-ap`, one network fixed at build time, `libdbus` for an unused D-Bus interface, plain HTTP and a fixed server address, no staged rollouts, no NTP, slot root filesystems not resized, the boot partition never updated, the version check a policy without secure boot, the signing key a file on the laptop, and root with an empty password (development only).
