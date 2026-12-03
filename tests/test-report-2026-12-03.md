# Test report 2026-12-03: wazigate-watchdog and ups_monitor

| | |
|---|---|
| Gateway | `wazigate` (192.168.188.199), Raspberry Pi 4 Model B Rev 1.5, Waveshare UPS HAT (INA219 at 0x42), 2S Li-ion pack |
| OS | Debian GNU/Linux 11 (bullseye), WaziGate 3.1.0 with the fixes package `gateway-fixes-3.2.0-20261201` |
| Tested files | `wazigate-watchdog.sh` / `.service` / `.timer`, `ups_monitor.py` / `.service`, `tests/test-wazigate-watchdog.sh` (all as in the package, checked by SHA-256 on the gateway) |
| Changelog | items 123–128 |

## Result

| Area | Result |
|---|---|
| Watchdog, automated end-to-end test | **13/13 pass** (after a fix in the test script, see below) |
| ups_monitor, live on the gateway | **pass**: standby taken over after a restart, resume on charging current, no standby while charging at 6.47 V |
| ups_monitor, simulation | **9/9 scenarios pass** |
| log2ram save on standby | **pass** (0.9 s on the gateway) |

## 1. Watchdog: `tests/test-wazigate-watchdog.sh -y`

Run 11:36–11:38, 107 s after boot, gateway healthy at the start (8 containers running). The timer was stopped during the run and started again afterwards; the watchdog ran with `REBOOT_ENABLED=0`.

| Test | What is done | Expected | Result |
|---|---|---|---|
| healthy | nothing | no output, wazigate stays active | PASS |
| unit | check the systemd unit and timer | unit result success, description "WaziGate watchdog check", timer enabled | PASS |
| stopped | `systemctl stop wazigate` | 1st check: problem, waits (1/2). 2nd check: restart | PASS, healthy again after 7 s |
| killed | edge process killed (unit failed) | restarted on the 2nd check | PASS, healthy again after 7 s |
| container | container of `wazigate-lora` removed | start.sh recreates it | PASS, healthy again after 7 s |
| exited | `wazigate-lora-forwarders` stopped | ignored (exited is not a fault) | PASS in the rerun (see below) |
| docker | docker daemon stopped | docker restarted, then wazigate | PASS, healthy again after 7 s |
| disabled | wazigate disabled | watchdog stays out | PASS |
| ups | UPS standby marker present | watchdog stays out | PASS |
| starting | start.sh running | watchdog waits | PASS |
| update | fake `docker pull` running | watchdog stays out | PASS |
| escalation | 3 restarts within 1 h | escalates to reboot, blocked by `REBOOT_ENABLED=0` | PASS |
| uptime-guard | reboot enabled, uptime below the minimum | no reboot | PASS |

**exited failed in the first run (test bug, not a watchdog bug).** `container_id` in the test script used `docker-compose ps -q`. Compose v2 lists only running containers without `-a`, so right after the stop the container was taken for missing and the setup check "container exited" failed. The watchdog itself gave no output on both checks, as expected. Fixed in the script (`ps -a -q`); the rerun (`--only=exited,healthy`, 11:39) passed both tests.

Not covered by the script, check by hand: a read-only root (the UPS standby is the real-world case, see 2), a real watchdog reboot, and a container docker cannot start (`.State.Error`, needs a broken overlay).

## 2. ups_monitor live on the gateway

Bench thresholds at the time of the first two events: shutdown 6.50 V, floor 6.20 V, warn 7.00 V, resume 6.90 V. From 11:25 the new ones: shutdown 7.00 V, floor 6.80 V, warn 7.40 V, resume 7.40 V.

| Time | Event | Expected | Result |
|---|---|---|---|
| 09:26 | (old code) boot on mains with an empty pack, charging +10…+13 mV | no standby | **failed with the old code**: standby at 7.11 V, the voltage rose only +0.004 V in 120 s. This was the incident that led to the fix (item 123) |
| 10:19 | service restarted with the new code while in standby | take over the standby | PASS: "Standby marker found … taking over" |
| 10:26 | battery charging (+12.3 mV) at 7.46 V, below the old 7.80 V resume level | resume on current | PASS: units and containers started, "Normal operation resumed" |
| 10:29–11:21 | mains unplugged, discharging at about −700 mA | standby at the shutdown level | PASS: standby at 11:21, 6.47 V, root read-only |
| 11:25 | new thresholds installed during the standby, service restarted | take over the standby, root stays read-only | PASS |
| ~11:33 | pack empty (a power bank and a second Pi were drawing from the USB ports), HAT protection cut the power | filesystem intact | PASS: filesystem state clean, no fsck errors |
| ~11:34 | mains back, boot with an empty pack, charging +7 mV at 6.47 V (below shutdown 7.00 V and floor 6.80 V) | no standby | PASS: "below 7.00 V but the battery is charging … not shutting down". The stack came up |
| 11:39 | `systemctl reload log2ram` (the step the standby now runs) | RAM logs written to the SD card | PASS: 0.9 s, the journal in `/var/hdd.log` got the current time |

**Finding: logs lost on a hard cut.** The journal of the whole period 09:22–11:34 was lost: log2ram keeps `/var/log` in RAM and writes it to the SD card only daily at 23:55 and on a clean shutdown. Fixed in ups_monitor (item 128): the standby now runs `log2ram write` before the root goes read-only. Not yet seen in a real standby followed by a hard cut.

## 3. ups_monitor simulation

`ups_monitor.main()` on a virtual clock with a fake INA219, run against the repo and the package version (bench thresholds 7.60/6.50/8.00/7.80 V):

| Scenario | Result |
|---|---|
| 1. boot on mains, empty pack, charging plateau (today's incident) | old code: standby after 400 s. New code: stays up |
| 2. outage, discharging | standby at the shutdown level |
| 3. mains back below `RESUME_VOLTAGE` | resumes on the charging current |
| 4. weak mains (charges in standby, discharges under load) | one bounce, then the flap guard waits for `RESUME_VOLTAGE` |
| 5. restart during standby, on mains | takes over and resumes after 140 s |
| 5b. restart during standby, on battery | stays in standby |
| 6. no current reading | old voltage-only behaviour |
| 7a. below the hard floor, charging | no standby |
| 7b. below the hard floor, discharging | standby at once |

In every scenario that enters standby, the log2ram save runs right before the read-only remount.

## Open points

- A real standby that ends in a hard cut with the log2ram save in place: the logs of the standby should survive.
- A resume from standby without a power cut, on the new thresholds. The pack must last until mains returns; remove extra USB loads (power bank, second Pi) for this test, they shorten the standby runtime.
- On this gateway the CPU stays at 1.8 GHz while idle under the `ondemand` governor; minor, not investigated.

## Logs

- On the gateway: `/var/tmp/wazigate-watchdog-test-20261203-113603.log` (full run), `/var/tmp/wazigate-watchdog-test-20261203-113925.log` (rerun)
- `journalctl -u ups_monitor`, `journalctl -u wazigate-watchdog` on the gateway (this boot only; the earlier part of the day was lost, see 2)
