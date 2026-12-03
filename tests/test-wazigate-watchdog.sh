#!/bin/bash
# test-wazigate-watchdog.sh - end-to-end test of the WaziGate watchdog on a
# real gateway (3.1.0 with the fixes package, or the 3.2.0 trixie image).
#
# Breaks the gateway on purpose, one fault at a time, runs the watchdog and
# checks that it reacts as designed: waits one check, then repairs; leaves
# alone what it must leave alone; escalates without rebooting.
#
#   sudo ./test-wazigate-watchdog.sh            run all tests (asks first)
#   sudo ./test-wazigate-watchdog.sh -y         no question
#   sudo ./test-wazigate-watchdog.sh --list     list the tests
#   sudo ./test-wazigate-watchdog.sh --only=stopped,container
#   sudo ./test-wazigate-watchdog.sh --skip=docker,killed
#   sudo ./test-wazigate-watchdog.sh --timeout=1200   max wait for recovery (s)
#
# What it does to the gateway:
#   - The dashboard and the containers are down several times; all tests take
#     about 15-40 min, mostly waiting for start.sh after each repair.
#   - wazigate-watchdog.timer is stopped for the run, so the timer's own checks
#     do not interfere, and started again at the end.
#   - The watchdog is run directly (not through the timer) with
#     REBOOT_ENABLED=0. The only test that enables reboots (uptime-guard) sets
#     a minimum uptime no gateway reaches, so it does not reboot either.
#   - On exit, also on Ctrl+C, everything the script changed is put back
#     (docker and wazigate started, wazigate enabled, markers removed).
#
# Not covered, check by hand:
#   - read-only root filesystem: "mount -o remount,ro /" fails on a live
#     system (EBUSY). A UPS standby is the real-world case.
#   - a real watchdog reboot: see the end of the output.
#   - "container could not be started" (.State.Error): needs a broken overlay
#     on the SD card.
#
# Log: /var/tmp/wazigate-watchdog-test-<date>.log

set -u

WATCHDOG=${WATCHDOG:-/usr/local/bin/wazigate-watchdog.sh}
WAZIGATE_DIR=${WAZIGATE_DIR:-/var/lib/wazigate}
RUN_DIR=${RUN_DIR:-/run/wazigate-watchdog}
UPS_STANDBY_MARKER=${UPS_STANDBY_MARKER:-/run/wazigate-ups-standby}
WAIT_TIMEOUT=${WAIT_TIMEOUT:-900}
LOG_FILE=${LOG_FILE:-/var/tmp/wazigate-watchdog-test-$(date +%Y%m%d-%H%M%S).log}
# Compose service whose container is removed in the "container" test, and one
# that is stopped in the "exited" test.
MISSING_SERVICE=${MISSING_SERVICE:-wazigate-lora}
EXITED_SERVICE=${EXITED_SERVICE:-wazigate-lora-forwarders}

TESTS=(healthy unit stopped killed container exited docker disabled ups starting update escalation uptime-guard)
declare -A DESC=(
  [healthy]="healthy gateway: the watchdog does nothing"
  [unit]="systemd unit runs, timer is enabled"
  [stopped]="wazigate.service stopped: 1st check waits, 2nd restarts"
  [killed]="edge killed (service failed): restarted"
  [container]="container of $MISSING_SERVICE removed: start.sh recreates it"
  [exited]="container $EXITED_SERVICE exited normally: ignored"
  [docker]="docker daemon stopped: docker and wazigate restarted"
  [disabled]="wazigate.service disabled: watchdog stays out"
  [ups]="UPS standby marker present: watchdog stays out"
  [starting]="wazigate.service starting (start.sh running): watchdog waits"
  [update]="update running (docker pull): watchdog stays out"
  [escalation]="3 restarts within 1 h: escalates to reboot (disabled here)"
  [uptime-guard]="reboot enabled but uptime too short: no reboot"
)

YES=0 ONLY="" SKIPLIST=""

usage () { sed -n '2,/^$/p' "$0" | sed 's/^# \{0,1\}//'; }

for a in "$@"; do
  case $a in
    -y|--yes) YES=1 ;;
    --only=*) ONLY=${a#*=} ;;
    --skip=*) SKIPLIST=${a#*=} ;;
    --timeout=*) WAIT_TIMEOUT=${a#*=} ;;
    --list) for t in "${TESTS[@]}"; do printf '  %-13s %s\n' "$t" "${DESC[$t]}"; done; exit 0 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $a (see --help)" >&2; exit 2 ;;
  esac
done

for t in ${ONLY//,/ } ${SKIPLIST//,/ }; do
  [ -n "${DESC[$t]+x}" ] || { echo "Unknown test: $t (see --list)" >&2; exit 2; }
done

selected () {
  { [ -z "$ONLY" ] || [[ ",$ONLY," == *",$1,"* ]]; } && [[ ",$SKIPLIST," != *",$1,"* ]]
}

################################################################################
# Helpers

say () { echo "[$(date +%H:%M:%S)] $*"; }
die () { say "ERROR: $*"; exit 1; }

compose () { (cd "$WAZIGATE_DIR" && timeout 60 docker-compose "$@" 2>/dev/null); }
container_id () { compose ps -a -q "$1" | head -n1; }  # -a: compose v2 lists only running ones otherwise
container_status () {
  local id
  id=$(container_id "$1")
  if [ -z "$id" ]; then echo missing; return; fi
  docker inspect -f '{{.State.Status}}' "$id" 2>/dev/null || echo missing
}
unit_state () { systemctl is-active "$1" 2>/dev/null; }
edge_answers () { [ "$(curl -s -o /dev/null -m 5 -w '%{http_code}' http://localhost/ 2>/dev/null)" != "000" ]; }

# Healthy = docker and wazigate active, edge answers, and every container that
# was running before the tests runs again.
BASELINE=()
is_healthy () {
  [ "$(unit_state docker)" = active ] || return 1
  [ "$(unit_state wazigate)" = active ] || return 1
  edge_answers || return 1
  local s
  for s in "${BASELINE[@]}"; do
    [ "$(container_status "$s")" = running ] || return 1
  done
}

wait_healthy () {
  local end=$((SECONDS + ${1:-$WAIT_TIMEOUT}))
  while [ $SECONDS -lt $end ]; do
    is_healthy && return 0
    sleep 5
  done
  return 1
}

wait_state () {  # unit, state regex, timeout in s
  local end=$((SECONDS + $3))
  while [ $SECONDS -lt $end ]; do
    [[ "$(unit_state "$1")" =~ ^($2)$ ]] && return 0
    sleep 0.5
  done
  return 1
}

reset_state () { rm -rf "$RUN_DIR"; }

# Runs one watchdog check with fixed settings and REBOOT_ENABLED=0.
# Extra VAR=value arguments override them. Output in $OUT.
OUT=""
run_wd () {
  OUT=$(env WAZIGATE_DIR="$WAZIGATE_DIR" RUN_DIR="$RUN_DIR" \
    UPS_STANDBY_MARKER="$UPS_STANDBY_MARKER" FAIL_THRESHOLD=2 MAX_RESTARTS=3 \
    RESTART_WINDOW=3600 REBOOT_ENABLED=0 "$@" "$WATCHDOG" 2>&1)
  if [ -n "$OUT" ]; then
    sed 's/^/             watchdog | /' <<<"$OUT"
  else
    echo "             watchdog | (no output)"
  fi
}

CUR_FAIL=0 CUR_SKIP=""
check () {  # description, command...
  local d=$1; shift
  if "$@"; then
    echo "             ok   $d"
  else
    echo "             FAIL $d"
    CUR_FAIL=1
  fi
}
out_has () { grep -qE -- "$1" <<<"$OUT"; }
out_empty () { [ -z "$OUT" ]; }
state_is () { [ "$(unit_state "$1")" = "$2" ]; }
state_not_running () { [[ "$(unit_state wazigate)" =~ ^(inactive|failed)$ ]]; }
skip () { CUR_SKIP=$1; }

expect_recovery () {
  local t0=$SECONDS
  say "Waiting for the gateway to recover (max ${WAIT_TIMEOUT}s) ..."
  if wait_healthy; then
    check "gateway healthy again after $((SECONDS - t0))s" true
  else
    check "gateway healthy again within ${WAIT_TIMEOUT}s" false
  fi
}

################################################################################
# Tests

t_healthy () {
  run_wd
  check "no output" out_empty
  check "wazigate still active" state_is wazigate active
}

t_unit () {
  systemctl start wazigate-watchdog.service
  check "unit result is success" \
    test "$(systemctl show -p Result --value wazigate-watchdog.service)" = success
  echo "             Description: $(systemctl show -p Description --value wazigate-watchdog.service)"
  check "wazigate-watchdog.timer is enabled" \
    test "$(systemctl is-enabled wazigate-watchdog.timer 2>/dev/null)" = enabled
}

t_stopped () {
  systemctl stop wazigate
  run_wd
  check "problem reported" out_has 'wazigate\.service is inactive'
  check "waits for the 2nd check" out_has 'Check failed \(1/2\)'
  check "no action yet" state_is wazigate inactive
  run_wd
  check "restarts wazigate.service" out_has 'Restarting wazigate\.service \(restart 1/3\)'
  expect_recovery
}

t_killed () {
  systemctl kill -s KILL wazigate
  if ! wait_state wazigate 'failed|inactive' 30; then
    skip "wazigate.service did not stay down (systemd restarts it itself, state $(unit_state wazigate))"
    return
  fi
  local st
  st=$(unit_state wazigate)
  run_wd
  check "problem reported (wazigate.service is $st)" out_has "wazigate\.service is $st"
  run_wd
  check "restarts wazigate.service" out_has 'Restarting wazigate\.service'
  expect_recovery
}

t_container () {
  local id
  id=$(container_id "$MISSING_SERVICE")
  [ -n "$id" ] || { skip "no container for service $MISSING_SERVICE"; return; }
  docker rm -f "$id" >/dev/null
  check "container removed" test "$(container_status "$MISSING_SERVICE")" = missing
  run_wd
  check "problem reported" out_has "container of service $MISSING_SERVICE is missing"
  check "waits for the 2nd check" out_has 'Check failed \(1/2\)'
  run_wd
  check "restarts wazigate.service" out_has 'Restarting wazigate\.service'
  expect_recovery
  check "container of $MISSING_SERVICE running again" \
    test "$(container_status "$MISSING_SERVICE")" = running
}

EXITED_RESTORE=""
t_exited () {
  local id before
  id=$(container_id "$EXITED_SERVICE")
  [ -n "$id" ] || { skip "no container for service $EXITED_SERVICE"; return; }
  before=$(container_status "$EXITED_SERVICE")
  docker stop "$id" >/dev/null
  [ "$before" != exited ] && EXITED_RESTORE=$id
  check "container exited" test "$(container_status "$EXITED_SERVICE")" = exited
  run_wd
  check "no output (an exited container is not a problem)" out_empty
  run_wd
  check "still nothing on the 2nd check" out_empty
  if [ -n "$EXITED_RESTORE" ]; then
    docker start "$EXITED_RESTORE" >/dev/null && EXITED_RESTORE=""
  fi
}

t_docker () {
  systemctl stop docker.socket docker
  check "docker stopped" state_is docker inactive
  run_wd
  check "problem reported" out_has 'docker daemon is not running'
  check "waits for the 2nd check" out_has 'Check failed \(1/2\)'
  run_wd
  check "restarts docker" out_has 'Restarting docker'
  check "restarts wazigate.service" out_has 'Restarting wazigate\.service'
  expect_recovery
}

t_disabled () {
  systemctl stop wazigate
  systemctl disable wazigate 2>/dev/null
  run_wd
  run_wd
  check "no output on 2 checks" out_empty
  check "wazigate left stopped" state_not_running
  systemctl enable wazigate 2>/dev/null
  systemctl start --no-block wazigate
}

MARKER_CREATED=0
t_ups () {
  touch "$UPS_STANDBY_MARKER" && MARKER_CREATED=1
  systemctl stop wazigate
  run_wd
  run_wd
  check "no output on 2 checks" out_empty
  check "wazigate left stopped" state_not_running
  rm -f "$UPS_STANDBY_MARKER" && MARKER_CREATED=0
  systemctl start --no-block wazigate
}

t_starting () {
  systemctl restart --no-block wazigate
  if ! wait_state wazigate activating 30; then
    skip "never saw wazigate.service activating (start.sh too fast)"
    return
  fi
  run_wd
  check "no output while start.sh runs" out_empty
  expect_recovery
}

FAKE_PID=""
t_update () {
  # A process that looks like "docker pull" to the watchdog's pgrep
  bash -c 'exec -a "docker pull watchdog-test" sleep 900' &
  FAKE_PID=$!
  sleep 1
  systemctl stop wazigate
  run_wd
  run_wd
  check "no output on 2 checks" out_empty
  check "wazigate left stopped" state_not_running
  kill "$FAKE_PID" 2>/dev/null; wait "$FAKE_PID" 2>/dev/null; FAKE_PID=""
  systemctl start --no-block wazigate
}

prefill_restarts () {
  local n
  n=$(date +%s)
  mkdir -p "$RUN_DIR"
  printf '%s\n' "$n" "$n" "$n" > "$RUN_DIR/restarts"
}

t_escalation () {
  prefill_restarts
  systemctl stop wazigate
  run_wd
  check "waits for the 2nd check" out_has 'Check failed \(1/2\)'
  run_wd
  check "escalates" out_has 'Already 3 restarts within the last 60 min'
  check "reboot blocked by REBOOT_ENABLED=0" out_has 'Reboot is disabled'
  check "no restart attempted" state_not_running
  reset_state
  systemctl start --no-block wazigate
}

t_uptime_guard () {
  prefill_restarts
  systemctl stop wazigate
  run_wd REBOOT_ENABLED=1 REBOOT_MIN_UPTIME=999999999
  run_wd REBOOT_ENABLED=1 REBOOT_MIN_UPTIME=999999999
  check "escalates" out_has 'Already 3 restarts'
  check "reboot blocked by the uptime guard" out_has 'below 999999999s, not rebooting yet'
  reset_state
  systemctl start --no-block wazigate
}

################################################################################
# Run

TIMER_WAS_ACTIVE=0
cleanup () {
  trap - EXIT INT TERM
  say "Cleaning up ..."
  [ -n "$FAKE_PID" ] && kill "$FAKE_PID" 2>/dev/null
  [ "$MARKER_CREATED" = 1 ] && rm -f "$UPS_STANDBY_MARKER"
  rm -rf "$RUN_DIR"
  [ "$(unit_state docker)" = active ] || systemctl start docker
  [ "$(systemctl is-enabled wazigate 2>/dev/null)" = enabled ] || systemctl enable wazigate 2>/dev/null
  [[ "$(unit_state wazigate)" =~ ^(active|activating)$ ]] || systemctl start --no-block wazigate
  [ -n "$EXITED_RESTORE" ] && docker start "$EXITED_RESTORE" >/dev/null 2>&1
  [ "$TIMER_WAS_ACTIVE" = 1 ] && systemctl start wazigate-watchdog.timer
  say "Log: $LOG_FILE"
}

[ "$(id -u)" = 0 ] || die "run as root: sudo $0"
[ -x "$WATCHDOG" ] || die "$WATCHDOG not found, is the watchdog installed?"
command -v docker-compose >/dev/null || die "docker-compose not found"
[ -e "$UPS_STANDBY_MARKER" ] && die "the gateway is in UPS standby ($UPS_STANDBY_MARKER), test when mains is back"
pgrep -f 'update_containers\.sh|/update\.sh|docker (load|save|pull)|docker-compose (pull|down)' >/dev/null \
  && die "an update is running, test later"
[ "$(systemctl is-enabled wazigate 2>/dev/null)" = enabled ] || die "wazigate.service is not enabled"

if [ "$YES" != 1 ]; then
  echo "This test stops and breaks wazigate, docker and containers several times."
  echo "The dashboard is unavailable for about 15-40 min. Tests:"
  for t in "${TESTS[@]}"; do selected "$t" && printf '  %-13s %s\n' "$t" "${DESC[$t]}"; done
  read -r -p "Continue? [y/N] " ans
  [[ "$ans" =~ ^[yYjJ] ]] || exit 0
fi

exec > >(tee -a "$LOG_FILE") 2>&1
trap cleanup EXIT
trap 'exit 130' INT TERM

say "WaziGate watchdog test on $(hostname), $(. /etc/os-release 2>/dev/null; echo "${PRETTY_NAME:-unknown OS}")"
say "Uptime $(cut -d. -f1 /proc/uptime)s, watchdog $WATCHDOG"

if systemctl is-active --quiet wazigate-watchdog.timer; then
  TIMER_WAS_ACTIVE=1
  systemctl stop wazigate-watchdog.timer
  say "Stopped wazigate-watchdog.timer for the test run."
fi
reset_state

say "Waiting for a healthy gateway before starting (max 300s) ..."
wait_state wazigate active 300 || die "wazigate.service is $(unit_state wazigate), fix that first"
for s in $(compose config --services); do
  st=$(container_status "$s")
  printf '             %-28s %s\n' "$s" "$st"
  [ "$st" = running ] && BASELINE+=("$s")
done
[ ${#BASELINE[@]} -gt 0 ] || die "no running containers found in $WAZIGATE_DIR"
wait_healthy 300 || die "gateway not healthy (edge on http://localhost/ or a container not running)"

PASSED=() FAILED=() SKIPPED=()
for t in "${TESTS[@]}"; do
  selected "$t" || continue
  echo
  say "=== [$t] ${DESC[$t]}"
  CUR_FAIL=0 CUR_SKIP=""
  reset_state
  t0=$SECONDS
  "t_${t//-/_}"
  if [ -n "$CUR_SKIP" ]; then
    SKIPPED+=("$t ($CUR_SKIP)")
    say "SKIP $t: $CUR_SKIP"
  elif [ "$CUR_FAIL" = 0 ]; then
    PASSED+=("$t")
    say "PASS $t ($((SECONDS - t0))s)"
  else
    FAILED+=("$t")
    say "FAIL $t ($((SECONDS - t0))s)"
  fi

  # Back to a healthy gateway before the next test, repairing by hand if the
  # test (or the watchdog) did not.
  if ! wait_healthy 10; then
    say "Restoring the gateway for the next test ..."
    [ "$(unit_state docker)" = active ] || systemctl start docker
    [ "$(systemctl is-enabled wazigate 2>/dev/null)" = enabled ] || systemctl enable wazigate 2>/dev/null
    [[ "$(unit_state wazigate)" =~ ^(active|activating)$ ]] || systemctl start --no-block wazigate
    if ! wait_healthy; then
      say "Gateway did not recover within ${WAIT_TIMEOUT}s, stopping the test run."
      FAILED+=("(aborted after $t)")
      break
    fi
  fi
done
reset_state

echo
say "=== Summary"
say "passed:  ${#PASSED[@]}  ${PASSED[*]:-}"
say "failed:  ${#FAILED[@]}  ${FAILED[*]:-}"
for s in "${SKIPPED[@]}"; do say "skipped: $s"; done
cat <<'EOF'

Not tested automatically:
  - read-only root filesystem (a UPS standby is the real-world case)
  - a real reboot. Only on a gateway that may reboot now, with uptime > 1 h:
      sudo mkdir -p /run/wazigate-watchdog
      n=$(date +%s); printf '%s\n' $n $n $n | sudo tee /run/wazigate-watchdog/restarts
      sudo systemctl stop wazigate
      sudo /usr/local/bin/wazigate-watchdog.sh; sudo /usr/local/bin/wazigate-watchdog.sh
    After the reboot: journalctl -b -1 -u wazigate-watchdog -o cat
    (blocks further watchdog reboots for 6 h: /var/lib/wazigate/watchdog-last-reboot)
EOF

[ ${#FAILED[@]} -eq 0 ]
