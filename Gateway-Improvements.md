# WaziGate: open issues and improvements

As of 2026-12-02, after the trixie update (3.2.0). Priorities:
- **P1:** before rolling out to the field
- **P2:** next release
- **P3:** when there is time

Marked "unverified" where it comes from the code only and was not checked on a gateway.

---

## P1: before rollout

### 1. Same credentials on every gateway
- `pi` / `loragateway` (Jenkinsfile `FIRST_USER_PASS`), with SSH and password login enabled.
- Dashboard `admin` / `loragateway`; the login page even shows "Default Password: loragateway".
- The Jenkins server's public key (`jenkins@cdupont-server`) is in `~/.ssh/authorized_keys` of **every** gateway. Whoever has that private key gets into every gateway.
- ChirpStack runs with `admin` / `admin` (wazigate-lora `chirpstack.go`), and its UI is open on port 8080 on all interfaces.

Anyone on the same LAN or the gateway's access point can log in. Fix:
- a password per device, or forced password change on first login (dashboard + `pi`)
- remove the Jenkins key from the image, or use a dedicated maintenance key
- bind ChirpStack 8080/8090 to 127.0.0.1, or change its password

### 2. VPN watchdog in the fixes package (old gateways)
The package ships the original `vpn-watchdog.sh`, which pings 8.8.8.8 through `tun0` every minute. If the VPN server does not forward internet traffic, the VPN is restarted every minute and maintenance sessions drop. Check on one gateway with an active VPN: `ping -I tun0 -c 1 -W 3 8.8.8.8`.

### 3. Things in the trixie image not yet tested on hardware
- **Boot and setup:** first-boot resize via initramfs on different card sizes; SSH host keys on a fresh card.
- **Buttons and power:** WiFi/power buttons and blackout input with GPIO polling; UPS standby/shutdown with MongoDB as a container (`docker-compose down` before going read-only).
- **Services:** shellinabox login; wazi-config intro on the HDMI console (block characters, 16 colours).
- **Changes from today:** memory usage from `/proc/meminfo` and the gauge, `on_chroot` with `HOME=/root` and the `/home` check, pip with `--no-cache-dir`.

### 4. No upgrade path for gateways in the field
Bullseye/buster → trixie needs a reflash, and there is no documented procedure. The parts are there: export/import (3.2.0), the database layout is unchanged (MongoDB 4.4, same `/var/lib/mongodb`), and the ChirpStack Postgres volume. Missing: a tested step-by-step, ideally a script, that saves data + ChirpStack devices, reflashes and restores.

---

## P2: next release

### 5. Components at end of life
| Component | Status | Note |
|---|---|---|
| MongoDB 4.4.18 | EOL since 2024 | Cannot go higher on the CM4/Pi 4 CPU (ARMv8.0). Alternatives: Percona/self-built for ARMv8.0, or a different database. |
| `globalsign/mgo` (edge) | Unmaintained since 2018 | Ignores timeouts (dial hung 56 min). Move to `mongo-go-driver`; the newer drivers still support MongoDB 4.4. |
| PostgreSQL 14 (ChirpStack) | EOL Nov 2026 | Upgrade needs `pg_upgrade` or dump/restore of the volume. |
| Mosquitto 1.6 | No longer maintained | Comment says the bridge only works with 1.6; worth finding out why. |
| ChirpStack 4.6 | Pinned, newer 4.x available | Bundle with the Postgres upgrade. |
| shellinabox 2.20 | Upstream dead since 2016, self-built | Alternative: ttyd (maintained, in Debian). |

### 6. Unencrypted access
Dashboard over HTTP (HTTPS only with certificates), shellinabox with `-t` (no TLS, so the SSH login goes over the network in plain text), MQTT 1883/1884 without TLS. On the gateway's own WLAN AP this is readable by everyone connected.

### 7. Dashboard bug on old gateways
The blank page when eth0/wlan0 has no IPv4 address (`Addresses[0]`) is in the dashboard code, so 3.1.0 gateways can be affected too. It was taken out of the fixes package. Option: a fixes package with only the dashboard build (no edge).

### 8. Tests and CI
- `go test` runs nowhere in CI (wazigate-edge, wazigate-system, wazigate-lora).
- `TestRouting` in wazigate-system fails, independent of today's changes.
- Dashboard: `tsc` and build are not checked in CI.

Run `go test` + `tsc --noEmit` in the Jenkinsfile, and fix or skip `TestRouting`.

### 9. Other unchecked list accesses in the dashboard
Same bug pattern as the IPv4 crash (`x[0].y` without a check), e.g. `c.Names[0]` in `LogsTab.maintenance.tsx`. Enabling `noUncheckedIndexedAccess` in tsconfig finds all of them.

### 10. Old gateways: MongoDB without journal
`/etc/mongod.conf` there has `journal.enabled: false`; a power cut can corrupt the database. Deliberately left out of the fixes package (compatibility). The UPS reduces the risk; gateways without a UPS keep it.

---

## P3: when there is time

11. **Journal noise from timers:** `vpn-watchdog.timer` (every 60 s) writes "Starting/Finished" twice a minute, about 2,900 lines a day; the wazigate-watchdog adds a bit more. Reduce with `LogLevelMax=` in the units or a longer interval.
12. **Dashboard bundle 1.9 MB in one file:** slow over GSM/VPN. Code-split per page (`React.lazy`) and load the material-icons fonts only in the variants used.
13. **wazigate-system:** `go 1.16` in go.mod, periph.io v3.6.7. GPIO polling is a workaround; the character-device interface (`/dev/gpiochip`, e.g. go-gpiocdev) gives real edges without polling.
14. **wazi-config:** the root check only runs after the intro and the wait for wazigate-system. Without root (and without docker access) the wait loops forever. Move the root check to the top.
15. **Image size:** `python3-pip` pulls in `python3-dev` (about 28 MB) as a recommendation. `--no-install-recommends` for pip would save it, but compiling Python packages on the gateway would then no longer work.
16. **Pi 5 / CM5** do not boot (second kernel removed for build time). Document it, or offer it as a build option.
17. **Data backup:** start.sh backs up the images, but not MongoDB/Postgres data. An SD card failure loses the measurements if WaziCloud sync is off. Optional: periodic export to USB/cloud.
18. **Build environment:** `sudo -E ./build.sh` passes the whole Jenkins environment into the build. `HOME` is fixed now; better to pass only the variables that are needed explicitly (`sudo VAR=… ./build.sh`).
19. **Release bookkeeping:** `debian/changelog` 3.2.0 is still `UNRELEASED`. Release notes for 3.2.0 should mention the reflash requirement (item 4) and Pi 5.
