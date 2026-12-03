# Changelog Gateway Update: Debian Trixie / arm64

As of 2026-12-01. Covers everything since release **V3.1.0** (2026-08-25).

| Repo | Branch | Range |
|---|---|---|
| WaziGate | v3 | `2a567d0..eef2287` |
| wazigate-edge (submodule) | v3 | `bb71542..bb5b656` |
| wazigate-system (submodule) | master | `f6b52ec..87b8395` |
| wazigate-lora (submodule) | main | `9f66aad..15c5b81` |
| wazigate-dashboard (submodule of edge) | main | `5e66771..d92ea52` |
| wazigate-gen_arm64 (ISO) | master | `8070c2f..c991902` and uncommitted changes |

Every item names its commit. **[uncommitted]** means local only, not committed yet. **[superseded]** marks an intermediate step whose end state is different; these items are listed only for completeness.

---

## 1. Base system: bullseye → trixie (ISO, wazigate-gen_arm64)

### Release and build environment
1. `build.sh`: default `RELEASE` changed from `bullseye` to `trixie` (`76d6b2f`).
2. `Dockerfile` (build container): base `debian:trixie` (`76d6b2f`).
3. `build-docker.sh`: base images `i386/debian:trixie` and `debian:trixie` (`76d6b2f`).
4. `scripts/common`: debootstrap also pulls the `non-free-firmware` component, which has been split out of `main` since bookworm (`76d6b2f`).
5. `scripts/dependencies_check`: checks that the installed debootstrap knows the target release (`def79da`).
6. `scripts/common`: clear error messages with a hint on how to fix it when debootstrap is too old (`718a9cc`).

### APT sources and signatures
7. [superseded] `sources.list`: security suite pointed at `archive.debian.org`, a workaround for bullseye (`ff50b74`).
8. `sources.list`: security back on `security.debian.org`, and `non-free-firmware` added to the main, security and updates lines (`2d5ce4f`).
9. `raspi.list`: Raspberry Pi archive moved to its canonical host `archive.raspberrypi.com` (`2d5ce4f`).
10. `stage0/00-configure-apt`: policy override in `/etc/crypto-policies/back-ends/apt-sequoia.config`. Trixie's apt uses the Sequoia verifier, which accepts SHA-1 signatures only until 2026, and the Raspberry Pi archive is SHA-1 signed. Signatures are still verified; only the list of allowed hash algorithms is widened (`0ebb9b4`).
11. `raspi.list`: `trusted=yes` removed, so normal signature verification is active again (`0ebb9b4`).
12. `stage3/02-install-docker`: version mapping 13 → `trixie` and 12 → `bookworm` for the Docker apt repo (`bffd90d`).
13. `stage3/03-wazigate`: removed the buster-backports repo, the `apt-key` keyserver call and the `libseccomp2` pin. Trixie ships `libseccomp2 >= 2.5` itself (`bffd90d`).

### Kernel, firmware, packages
14. `raspberrypi-bootloader` → `raspi-firmware` (`e0d66f5`).
15. `raspberrypi-kernel` → `linux-image-rpi-v8` (`e0d66f5`).
16. `libraspberrypi-bin`/`libraspberrypi0` → `raspi-utils` (`e0d66f5`).
17. `libraspberrypi-dev`/`-doc` → `raspi-utils-core` (`e0d66f5`, `9637602`).
18. `libfreetype6-dev` → `libfreetype-dev` (`e0d66f5`).
19. `policykit-1` → `polkitd` + `pkexec` (`e0d66f5`).
20. `rng-tools` → `rng-tools5` (`e0d66f5`).
21. `crda` removed; the kernel has handled this itself since 4.20. `hardlink` removed; it is part of util-linux now (`e0d66f5`).
22. `ntp` → `ntpsec`. Classic ntp no longer exists in Debian (`1b35aab`).
23. `stage2/02-net-tweaks`: `raspi-config nonint do_boot_wait` no longer exists in trixie. `boot_delay=1` is written directly to `/boot/firmware/config.txt` instead, with a grep guard against duplicate entries (`4609f38`).

### Pi 5 dropped, image trimmed
24. `linux-image-rpi-2712` (Pi 5 / CM5) is no longer installed. The reason is build time: with the second kernel the build took about 1 h 43 instead of about 22 min. **Pi 5 / CM5 does not boot with this image.** (`9637602`)
25. `linux-headers-rpi-*` are not installed. They are about 150 MB each and only needed for DKMS (`9637602`).
26. `config.txt`: explanatory comment in the `[pi5]` block that `kernel_2712.img` is missing (`9637602`).
27. `libcamera-apps-lite` and `mkvtoolnix` removed, together 48 packages or about 127 MB (`20384ef`).
28. `firmware-atheros` (38 MB) and `firmware-libertas` (3.6 MB) removed. `firmware-brcm80211`, `firmware-realtek` and `firmware-misc-nonfree` stay (`20384ef`).

---

## 2. Boot and filesystem (ISO)

29. The boot partition now lives at `/boot/firmware` (the layout since bookworm): `fstab`, `stage1/00-boot-files`, export-image, NOOBS export and `qcow2_handling` adapted (`7659064`).
30. `config.txt`: kernel selection `kernel8.img` for Pi 3/4/CM4, `kernel_2712.img` in the `[pi5]` block (`7659064`).
31. `config.txt`: `arm_64bit=1` (`7659064`).
32. The ext4 **journal** is enabled again. `^has_journal` is removed from `ROOT_FEATURES` in `export-image/prerun.sh`, from `mkfs.ext4` in `qcow2_handling` and from NOOBS `partitions.json`. The build also no longer strips `has_journal` from `/etc/mke2fs.conf`. Reason: without a journal, power cuts corrupt the metadata, which caused e.g. broken Docker overlays (`1902f6f`).
33. [superseded] `cmdline.txt`: `init=/usr/lib/raspberrypi-sys-mods/firstboot` instead of `init_resize.sh`, plus a build check that the init target exists (`062afab`, `2d0681f`).
34. The partition is now resized on first boot by the **initramfs**: `cmdline.txt` has no `init=` any more, but carries the word `resize`. The script `local-premount/resize_early` grows partition 2 (`e7a7dd3`).
35. `config.txt`: `auto_initramfs=1`, otherwise the firmware does not load `initramfs8` (`e7a7dd3`).
36. `resize2fs_once`: removes the word ` resize` from `cmdline.txt` after the resize, so the partition table is not rewritten on every boot (`e7a7dd3`).
37. Build checks in `stage3/03-wazigate/00-run.sh`: no `init=` in cmdline, the word `resize` is present, `auto_initramfs` is in config.txt, and `resize_early` is in the image. Otherwise the build fails (`e7a7dd3`).
38. Build time only: `update-initramfs` is disabled with `dpkg-divert` and run exactly once at the end of stage3. The build fails if `/boot/firmware/initramfs8` is missing (`0b4c325`).
39. **[uncommitted]** `cmdline.txt`: `quiet` removed. The boot messages (`[  OK  ]`/`[FAILED]` per service) show up again on an attached screen. `init_resize.sh` used to remove `quiet` on first boot; the initramfs resize no longer does.

---

## 3. MongoDB

40. [superseded] MongoDB 4.4 → 6.0.30 from the jammy repo, with a keyring + `signed-by`, without `storage.journal.enabled`, with `RuntimeDirectory` and the directories created (`1b35aab`). After that only `mongodb-org-server` was installed and put on hold (`20384ef`). Reason it was replaced: from 4.4.19 on, MongoDB needs ARMv8.2-A atomics (LSE). The CM4's Cortex-A72 only supports ARMv8.0-A, so mongod 6.0 was killed with SIGILL.
41. MongoDB now runs as the **container** `wazigate-mongo` with image `mongo:4.4.18` (the last version that runs on the A72, with its own OpenSSL 1.1) (WaziGate `0195d61`):
    - `network_mode: host`, binds to `127.0.0.1:27017`, the address where `wazigate` expects the database
    - bind mount `/var/lib/mongodb:/data/db`, so existing databases are kept
    - `--journal --quiet`, json-file log capped at 200k × 2
    - healthcheck `db.stats().ok`, `restart: unless-stopped`
42. ISO: the MongoDB apt repo, the packages, `mongod.service`, `mongod.conf` and `systemctl enable mongod` are removed. Only `/var/lib/mongodb` is still created (`c35100d`).
43. ISO: comments on the SHA-1 policy updated; only the Raspberry Pi archive is affected now (`c35100d`).
44. `start.sh`: waits up to 180 s before starting `wazigate` until `127.0.0.1:27017` accepts connections (via `/dev/tcp`). If that time runs out, it prints the container status and logs and exits with 1. Reason: the mgo dial against a dead database used to hang for up to 56 min (WaziGate `0195d61`).
45. `wazigate.service`: `After=docker.service` instead of `mongodb.service`, plus `Wants=docker.service` (WaziGate `0195d61`).
46. Jenkins (WaziGate): `docker pull --platform linux/arm64 mongo:4.4.18`, so the image ends up in the image tar (`0195d61`).
47. `ups_monitor.service`: `mongod.service` removed from `QUIESCE_UNITS`. mongod is now stopped cleanly by `docker-compose down` (`c35100d`).
48. `ups_monitor.py`: default value of `QUIESCE_UNITS` aligned with the service file, without mongod (`c991902`).

---

## 4. Containers and Docker images (WaziGate and submodules)

49. `docker-compose.yml`: `wazigate-system` is built for `linux/arm64` instead of `linux/arm/v7` (`ddc2b7f`).
50. wazigate-lora: switched to arm64. `scripts/buildx_armv7_load.sh` → `buildx_arm64_load.sh` with `--platform=linux/arm64` (lora `82e517d`, `15c5b81`, WaziGate `05ac187`).
51. wazigate-lora `forwarders/Dockerfile`: base pinned to `golang:1.26.6-trixie` instead of the moving `golang:trixie` tag (lora `a54848f`).
52. wazigate-lora (both Dockerfiles): `GODEBUG=asyncpreemptoff=1`, which prevents a livelock of the Go compiler under qemu (lora `a54848f`).
53. wazigate-system `Dockerfile`: builder `golang:1.25-bookworm` → `golang:1.26.6-trixie`, also with `GODEBUG=asyncpreemptoff=1` (system `9cfb9b5`).
54. wazigate-system `Dockerfile`: runtime `ubuntu:22.04` → `debian:trixie-slim` (system `9cfb9b5`).
55. wazigate-system `scripts/deploy.sh`: `--platform=linux/arm64` (system `9cfb9b5`).

---

## 5. wazigate-system: GPIO on the trixie kernel

56. The buttons, the blackout input (power cut) and the power button now poll their pins every 50 ms (`api/gpiopoll.go`, `watchEdge`) instead of waiting for an edge (`WaitForEdge`). Reason: periph.io uses the legacy sysfs GPIO for edges, and under kernel 6.x that numbers the pins differently. This caused "pin 23 is not exported by sysfs" and a restart loop of the container (system `87b8395`).
57. `blackout.go`: `In(PullDown, NoEdge)`, reacts to a change to Low (`87b8395`).
58. `buttons.go`: WiFi and power buttons with `NoEdge`, polling for High. After a triggered shutdown the polling stops (`87b8395`).
59. `main.go`: the LED, blackout, buttons, OLED and fan managers are optional. A failure only logs a warning and no longer takes down the whole container (`87b8395`).

---

## 6. Self-healing and watchdog

60. `start.sh`: containers are started in three stages: `up -d` → on failure `rm -f -s` + `up -d --force-recreate` → on failure `down --rmi all` + load the images from `wazigate_images.backup.tar` + `up -d`. Volumes are always kept, no `-v` (WaziGate `b52b375`).
61. `start.sh`: `wazigate_images.tar` is no longer deleted after `docker load`; it is renamed to `wazigate_images.backup.tar` (`b52b375`).
62. `start.sh`: `wazigate_images.backup.ids` stores the sorted image IDs. The backup is only rewritten when the images have changed, first to a `.tmp` file and then moved with `mv` (`b52b375`, `ba3ab87`).
63. `start.sh`: if `docker save` fails with the containerd image store, it is retried with `--platform`. The image list is kept in an array because `IFS=''` is set (`ba3ab87`).
64. ISO: new **wazigate-watchdog** (`/usr/local/bin/wazigate-watchdog.sh`, service and timer, every 5 min, first run 5 min after boot) (`05b455a`):
    - detects: wazigate.service failed or stopped, Docker stopped, a missing container, a container with `.State.Error`, root filesystem read-only
    - reacts: `restart wazigate` after 2 failed checks. After 3 restarts within an hour it reboots, but not earlier than 1 h after boot and at most every 6 h.
    - state in `/run`, configuration in `/etc/default/wazigate-watchdog`
    - pauses while `/run/wazigate-ups-standby` exists
    - only in the ISO, not in the Debian package
65. `ups_monitor.py`: creates the marker file `/run/wazigate-ups-standby` on shutdown and standby. It is removed when standby ends and when the monitor starts (`05b455a`).

---

## 7. UPS monitor

66. `ups_monitor.service`: `StartLimitIntervalSec=1h` and `StartLimitBurst=10` instead of endless restarts, e.g. when no UPS HAT is fitted (`b768892`).
67. `ups_monitor.service`: `TRACE_DIR` and `WARN_LOG_INTERVAL` commented out, which saves writes to the SD card (`b768892`).

---

## 8. VPN

68. `vpn-helper.sh` (NetworkManager dispatcher script) is now only a thin trigger: it filters interfaces and events, waits briefly and calls the watchdog (`20087e1`).
69. New `vpn-watchdog.sh`: takes a lock, looks for an uplink with internet, detects a dead tunnel and rebuilds it, gets the profile via the gateway ID, and retries over whichever uplink is active (`20087e1`). **[uncommitted]** While the VPN is up and `tun0` exists, it now exits without sending anything. OpenVPN's own keepalive (`ping=10, ping-restart=60`) already detects a dead tunnel. The old check pinged 8.8.8.8 through `tun0` every minute, which cost about 20 MB a month on GSM and would restart a working VPN every minute if the VPN server does not forward internet traffic. Uplink pings now only happen while the VPN is down.
70. New: `vpn-watchdog.service` + `vpn-watchdog.timer`, first run 15 s after boot, then every 60 s (`c9e3f49`).
71. `20-connectivity.conf`: NetworkManager connectivity check every 60 s (`c9e3f49`: 30 s, `b29d9e2`: 2 h). Set to 60 s, the same value as in the fixes package and on the test gateway.

---

## 9. SSH, Shell In A Box, sudo

72. `ssh.service.d/ssh-hostkeys.conf`: missing host keys are generated with `ssh-keygen -A` before every sshd start. Reason: `regenerate_ssh_host_keys` only runs on the very first boot (`c35100d`).
73. `ssh-hostkeys.conf`: `ExecStartPre=` is cleared first, then the order is `ssh-keygen -A` → `sshd -t`. Before, Debian's `sshd -t` ran first and failed with "no hostkeys available" (`c991902`).
74. shellinaboxd rebuilt for trixie/arm64 with `--disable-ssl`, without libssl 1.1 (`714f25e`).
75. New script `tools/build-shellinaboxd.sh`: builds in `debian:trixie-slim` under qemu. It patches `sslGetNextBIO` for the BIO types of OpenSSL 1.1 and later and sets GCC 14 flags. It fails if the result still links OpenSSL or libraries are missing (`c35100d`).
76. Build script: `launcher.c` loads PAM as `libpam.so.0`/`libpam_misc.so.0` instead of the `.so` names, which only exist with the `-dev` packages. Afterwards it checks which PAM names are in the binary and runs a start test with AUTH without the `-dev` symlinks. The unknown flag `--disable-debug` is removed (`c991902`).
77. New binary with `libpam.so.0` (`d7ee1f1`).
78. ISO: installs `libpam0g zlib1g` instead of `libssl-dev libpam0g-dev zlib1g-dev` (`c35100d`).
79. ISO: a build check fails if `shellinaboxd` still references `libssl.so` (`c35100d`).
80. **[uncommitted]** `/etc/sudoers.d/020_wazigate`: `sudo wazi-config` runs at login without a password again. The cached sudo password applies to all of the user's sessions (`timestamp_type=global`) for 15 min. The file is checked with `visudo -c` during the build. Background: up to bullseye `raspberrypi-sys-mods` shipped `010_pi-nopasswd`; under trixie it is missing.

---

## 10. wazigate-edge

81. New endpoint `POST /importtree?mode=merge|replace` accepts the ZIP from `GET /exporttree` as raw data or as a multipart upload. With `merge`, missing sensors, actuators and values are added, without duplicates at one-second resolution. With `replace`, devices are replaced. Errors are collected per device and reported (`api/import.go`, edge `2813c39`).
82. Unit tests for the import (`api/import_test.go`, `2813c39`).
83. `api/export.go`: removed a redundant `"\n"` in `Println`, which was a vet warning (`2813c39`).
84. Log reduction: successful `GET`s on `/apps/waziup.wazigate-system/internet` and `/sys/uptime` are no longer logged; errors still are. These were about 80 % of all log lines (edge `01ef360`).

---

## 11. wazigate-dashboard

85. The dashboard can be served from a sub-path (constants, router, export, docs) (`bd167ec`).
86. Build: `docs` are copied into `dist`, the Swagger spec is resolved relatively (`1297d12`).
87. nginx `custom.conf`: unknown paths fall back to `index.html` (`de46c78`).
88. The VPN link to the gateway opens over http (`bbb2319`).
89. `.env` is no longer tracked in git (`12da69e`).
90. API docs open inside the dashboard, the trailing slash of the app path is kept (`bf1a34e`).
91. Collapsible desktop sidebar with a page header (`baed377`).
92. App name in the header, the drawer closes on navigation (`5005524`).
93. Package manager switched from npm/pnpm to yarn (Dockerfile, README, husky) (`2c22d0b`).
94. Sidebar state shared through a context provider (`da5319c`).
95. Reusable `PageHeader` component with the sidebar toggle (`8450e22`).
96. The header now lives in each page instead of the layout (`c4e430d`).
97. Pages render the PageHeader, duplicate titles removed (`c15fbf2`).
98. Device detail and settings pages use the shared PageHeader (`f142ece`).
99. The sidebar shows the settings sub-pages while Settings is open (`c9486bf`).
100. New **Import tab** under Settings → Maintenance (ZIP upload, merge/replace mode). The Export tab is adapted, and `systemapi.ts` has new import functions (`393c557`).
101. `docs/openapi.json`: Swagger entries for import and export (`393c557`).
102. Fix for the blank page after about 1 s: the dashboard crashed when eth0 or wlan0 had no IPv4 address (`Addresses[0]` was undefined). The new helper `ip4AddressOf()` in `systemapi.ts` is used in Dashboard, MobileDashboard and Settings (`9b9918b`, `d92ea52`).
103. New `ErrorBoundary` component: catches render errors per page (in Layout, reset on route change) and for the whole app (`main.tsx`). Instead of a white page, an error card with "Try again" and "Reload page" is shown (`9b9918b`).

---

## 12. CI / Jenkins

### WaziGate
104. `timestamps()` on every console line (`3464783`).
105. binfmt registration: unregister `qemu-aarch64` first, then `tonistiigi/binfmt --install arm64` and print the active handler. Replaces `multiarch/qemu-user-static` (`3464783`, `ddc2b7f`).
106. `buildx create ... || true` instead of `; true` (`3464783`).
107. The Build stage has its own 60 min timeout (`3464783`).
108. Tests are evaluated **before** push and publish, `junit allowEmptyResults: true` (`3464783`).
109. Submodule pointers updated to the new states of edge, system and lora (`2c6a324`, `ba3ab87`, `3464783`, `ddc2b7f`, `05ac187`, `0195d61`, `eef2287`).

### wazigate-gen_arm64
110. The image ZIP is always created, even if flashing fails (`4f82a54`).
111. Pipeline timeout of 3 h and `timestamps()` (`20384ef`).
112. The SD card is addressed by its stable by-id path instead of `/dev/sda`. If no card reader is readable (`blockdev`), flashing is skipped (`20384ef`, `0b4c325`).
113. binfmt registration before `build.sh`: unregister, install, print the handler (`20384ef`, `062afab`).
114. debootstrap in one pass instead of `qemu-debootstrap` (`--foreign` + second stage). The build fails if no aarch64 binfmt handler is registered (`0b4c325`).
115. NOOBS export disabled (`stage3/EXPORT_NOOBS` removed) (`0b4c325`).

---

## 13. Repo maintenance (wazigate-gen_arm64)

116. `.gitignore`: `.vscode/` (`f4c0b42`).
117. `TRIXIE_MIGRATION.md` added and then taken out of tracking again; it is in `.gitignore` now (`60d6d0b`, `345bf13`).
118. Merge with the outdated state from origin (`accad06`). It was checked and caused no regressions.

---

## 14. Fixes after the first trixie test

119. **[uncommitted]** wazigate-system: memory usage (`GET /usage`) is read from `/proc/meminfo` instead of running `free`. The `debian:trixie-slim` base image has no `procps` (`ubuntu:22.04` had it), so `free` failed and the dashboard showed no memory. `/proc/meminfo` needs no extra package (`procps` would add about 3–4 MB to the image) and no extra process. "used" is MemTotal − MemAvailable, the same as `free` from procps 4. Unit test in `api/health_test.go`.
120. **[uncommitted]** Dashboard, Settings → Maintenance → Resources: the memory gauge now shows the scale 0 … total MB and the needle follows the used memory ("Memory: x of y MB"). The gauge reads its maximum only when it is first drawn, which happened before the first response arrived (maximum NaN), so the scale stayed empty and the needle never matched the value. This was also broken in 3.1.0.
121. **[uncommitted]** wazi-config clears the terminal on exit, so the shell prompt no longer lands inside the intro logo.
122. **[uncommitted]** ISO: no more root-owned `/home/jenkins` in the image. Jenkins runs `sudo -E ./build.sh`, which kept `HOME=/home/jenkins` inside the chroot, and `pip3 install smbus2` wrote its cache to `$HOME/.cache/pip`.
     - `on_chroot` sets `HOME=/root`, so no build step can write the build user's home into the image again.
     - `pip3 install` runs with `--no-cache-dir`, so no pip cache ends up in the image. pip, `python3-pip` and `python3-setuptools` stay as they were.
     - The build fails if `/home` in the image contains anything other than the gateway user.
123. ups_monitor: the battery current decides whether mains is present. On 2026-12-03 a gateway booted on mains with an empty pack and went into standby 5 minutes later: on the flat middle of the Li-ion curve the charging pack rose only +0.004 V in 120 s (one 4 mV INA219 step), and the voltage trend took that for "not rising". The shunt read +10…+13 mV (charging) the whole time; on battery it reads about −6 mV.
     - Median shunt voltage over 2 min ≥ +2 mV (`CHARGE_SHUNT_MV`) counts as charging: no standby, whatever the voltage, also below the hard floor. The voltage trend stays as the fallback when the current cannot be read (`USE_SHUNT`, `SHUNT_CHARGE_SIGN`).
     - A standby ends as soon as the battery charges, not only above `RESUME_VOLTAGE`. A standby that comes within 15 min of a resume (`FLAP_WINDOW`: the charger cannot carry the full load) also waits for `RESUME_VOLTAGE` before the next resume.
     - A restart of the service during a standby takes the standby over (marker in `/run`). Before, the new instance removed the marker and remounted the root rw, but nothing restarted the stopped units and containers.
     - Checked with a simulation on a virtual clock: the old code reproduces the incident, the new code stays up; outage, mains back, weak mains, restart during standby, hard floor and no current reading behave as intended.
124. wazigate-watchdog: a check that overlaps the start of a UPS standby is discarded (marker checked again after the checks), and the fail count is reset while the standby lasts. docker's "no such object" for containers that vanish during the check is no longer logged.
125. `wazigate-watchdog.service`: description "WaziGate watchdog check", so the routine start line no longer reads like a recovery.
126. `WaziGate/tests/test-wazigate-watchdog.sh`: end-to-end test of the watchdog on a gateway (13 tests, restores the gateway afterwards). Also in the fixes package. Run on the bullseye test gateway on 2026-12-03: 13/13 pass, after fixing the test's container lookup (`docker-compose ps -a -q`: compose v2 lists only running containers without `-a`, so the stopped container in the `exited` test was taken for missing).
127. ups_monitor: more conservative thresholds for the 2S pack. Shutdown (standby) at 7.00 V (3.50 V/cell, was 6.50 V = 3.25 V/cell), hard floor 6.80 V (3.40 V/cell, was 6.20 V), warning below 7.40 V (was 7.00 V), `RESUME_VOLTAGE` 7.40 V (was 6.90 V). The INA219 only sees the sum of both cells: once they drift apart or one loses capacity, the weak cell reaches the HAT protection while the pack total still reads well above 6.50 V (2026-08-19: power cut at 7.18 V). Script defaults and `ups_monitor.service` in wazigate-gen and in the fixes package, applied on the test gateway.
128. ups_monitor: the standby saves the log2ram RAM disk to the SD card (`systemctl reload log2ram`, i.e. `log2ram write`) after closing the journal and before the root goes read-only. log2ram only saves daily at 23:55 and on a clean shutdown, so the hard cut that usually ends a standby lost every log since the last save: on 2026-12-03 everything from 09:22 to 11:34, including the standby itself. `LOG2RAM_UNIT=none` disables it; skipped when the unit is not active.

---

## Open / not part of the commits

- **[uncommitted]** Items 39 (`quiet` removed) and 80 (sudoers) in `wazigate-gen_arm64`. Neither has been built into an image yet.
- `stage3/03-wazigate/files/shellinaboxd_old` is untracked and should not be committed.
- `apply-gateway-fixes.sh` (WaziGate) is local only and excluded via `.git/info/exclude`. It is not part of the update.
- Release version bumped to 3.2.0: `.env` (`WAZIGATE_TAG`), `debian/changelog` and `ChangeLog.md` (not committed yet).
- Deployment note: the container uses the same `/var/lib/mongodb` and the same major version 4.4 as the old host mongod, so the data is compatible. The base system changes from bullseye to trixie, though. Updating only the Debian package does not replace that; existing gateways need the new image. An in-place upgrade has not been tested.
