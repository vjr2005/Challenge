#!/bin/bash

# Diagnoses a slow or overloaded macOS runner: boots a simulator on its own and samples the machine.
#
# Why: actions/runner-images#15553 reports that on the xcode-27 image a booted simulator keeps the
# runner at a very high load, so everything on it crawls. This script builds nothing and runs no
# tests, so its result does not depend on this project, and it always ends by itself: the log of a job
# cancelled by its time limit is lost, the log of a job that finishes is kept.
#
# By default it creates its own throwaway simulator ("runner-diagnostic") and deletes it at the end, so
# it is also safe to run on a developer machine: no existing simulator is touched. With SIM_DEVICE_NAME
# it boots and shuts down an existing simulator of that name instead (never deleting it), to tell the
# cost of a fresh device from the cost of any boot; it refuses to use one that is already booted.
#
# Usage: diagnose-runner.sh [sample-seconds=600] [interval-seconds=30] [settle-seconds=120]
# (sample-seconds is how long the first boot is observed.)
# Environment:
#   SIM_OS           iOS runtime version (default 27.0)
#   SIM_DEVICE_TYPE  CoreSimulator device type suffix (default iPhone-17-Pro)
#   SIM_DEVICE_NAME  name of an existing simulator to use instead of creating one (default: create)
#   OUTPUT_DIR       where runner-diagnostic.log is written (default test_output)
#   BOOTS            1 (default) or 2: with 2, boot the same simulator a second time after the first
#                    shutdown, to tell the cost of a first boot from the cost of any boot
#   STOP_WHEN_SETTLED  1 stops observing a boot as soon as the machine is idle again (at least 10% idle
#                    CPU in two consecutive samples); 0 (default) observes for the whole time
#   SECOND_BOOT_SECONDS  how long the second boot is observed (default 600)
#   MAX_TOTAL_SECONDS  overall deadline, 0 = none (default). When it is reached the script stops
#                    starting phases, cleans up, prints the summary and exits 3, so the log is kept
#                    even when a simulator command is stuck
#   COMMAND_TIMEOUT  seconds to wait for each `simctl boot` / `simctl shutdown` (default 900)
#   WAIT_HOST_IDLE_SECONDS  before touching any simulator, wait up to this long until the machine itself
#                    is idle (at least 80% idle CPU in two consecutive samples), 0 = do not wait
#                    (default). A control: the runner is busy with its own start-up work at the
#                    beginning of a job, which can be confused with the cost of the simulator's first boot
#
# Phases, in order: baseline, prewait (only with WAIT_HOST_IDLE_SECONDS), create (or select), boot,
# booted, shutdown, settled and, with BOOTS=2,
# boot2, booted2, shutdown2, settled2.
# Every sample line shows the phase, the 1-minute load, the CPU usage right now, the time to reach
# api.github.com and the processes using the most CPU. The end of the output summarizes the load per phase.

set -u

cd "$(dirname "$0")/../.." || exit 1
# shellcheck source=../test-helpers.sh
source Scripts/test-helpers.sh

SAMPLE_SECONDS="${1:-600}"
INTERVAL="${2:-30}"
SETTLE_SECONDS="${3:-120}"
SIM_OS="${SIM_OS:-27.0}"
SIM_DEVICE_TYPE="${SIM_DEVICE_TYPE:-iPhone-17-Pro}"
SIM_DEVICE_NAME="${SIM_DEVICE_NAME:-}"
OUTPUT_DIR="${OUTPUT_DIR:-test_output}"
BOOTS="${BOOTS:-1}"
STOP_WHEN_SETTLED="${STOP_WHEN_SETTLED:-0}"
SECOND_BOOT_SECONDS="${SECOND_BOOT_SECONDS:-600}"
MAX_TOTAL_SECONDS="${MAX_TOTAL_SECONDS:-0}"
COMMAND_TIMEOUT="${COMMAND_TIMEOUT:-900}"
WAIT_HOST_IDLE_SECONDS="${WAIT_HOST_IDLE_SECONDS:-0}"

for value in "$SAMPLE_SECONDS" "$INTERVAL" "$SETTLE_SECONDS"; do
    if ! [[ "$value" =~ ^[0-9]+$ ]]; then
        echo "Usage: $0 [sample-seconds] [interval-seconds] [settle-seconds] (whole numbers)" >&2
        exit 2
    fi
done
# An interval of 0 would sample in a loop without pausing
if [[ "$INTERVAL" -lt 1 ]]; then
    echo "interval-seconds must be at least 1" >&2
    exit 2
fi
if ! [[ "$SIM_OS" =~ ^[0-9]+(\.[0-9]+)*$ ]] || ! [[ "$SIM_DEVICE_TYPE" =~ ^[A-Za-z0-9-]+$ ]] \
    || ! [[ "$SIM_DEVICE_NAME" =~ ^[A-Za-z0-9\ ()-]*$ ]]; then
    echo "Invalid SIM_OS, SIM_DEVICE_TYPE or SIM_DEVICE_NAME" >&2
    exit 2
fi

if ! [[ "$BOOTS" =~ ^[12]$ ]] || ! [[ "$STOP_WHEN_SETTLED" =~ ^[01]$ ]] \
    || ! [[ "$SECOND_BOOT_SECONDS" =~ ^[0-9]+$ ]] || ! [[ "$MAX_TOTAL_SECONDS" =~ ^[0-9]+$ ]] \
    || ! [[ "$COMMAND_TIMEOUT" =~ ^[1-9][0-9]*$ ]] || ! [[ "$WAIT_HOST_IDLE_SECONDS" =~ ^[0-9]+$ ]]; then
    echo "Invalid BOOTS (1|2), STOP_WHEN_SETTLED (0|1), SECOND_BOOT_SECONDS, MAX_TOTAL_SECONDS, COMMAND_TIMEOUT or WAIT_HOST_IDLE_SECONDS" >&2
    exit 2
fi

RUNTIME_ID="com.apple.CoreSimulator.SimRuntime.iOS-${SIM_OS//./-}"
DEVICE_TYPE_ID="com.apple.CoreSimulator.SimDeviceType.${SIM_DEVICE_TYPE}"
LOG_FILE="$OUTPUT_DIR/runner-diagnostic.log"
LOADS_FILE="$OUTPUT_DIR/runner-diagnostic-loads.txt"
DEVICE_UDID=""
DEVICE_CREATED="no"
PHASE="baseline"
LAST_IDLE=""
SETTLED_AFTER=""
RESULTS_TEXT=""


mkdir -p "$OUTPUT_DIR"
: > "$LOG_FILE"
: > "$LOADS_FILE"

log() {
    echo "[diagnose $(date -u +%H:%M:%S)] $*" | tee -a "$LOG_FILE"
}

# 1-minute load average. LC_ALL=C keeps a dot as the decimal separator.
load1() {
    LC_ALL=C uptime | sed 's/.*load averages*: *//' | awk '{gsub(",", "", $1); print $1}'
}

# CPU usage right now. The load average lags by about a minute, so it cannot show how fast a
# runner settles; this can.
cpu_usage() {
    LC_ALL=C top -l 2 -n 0 -s 1 2>/dev/null | grep "CPU usage" | tail -n 1 | sed 's/CPU usage: *//; s/%//g' \
        | awk '{print "user " $1 "% sys " $3 "% idle " $5 "%"}'
}

# Seconds to reach GitHub, or "fail": tells apart a loaded machine from a stalled network.
network_probe() {
    curl -s -o /dev/null --max-time 10 -w '%{time_total}s' https://api.github.com 2>/dev/null || echo "fail"
}

# True once the overall deadline (MAX_TOTAL_SECONDS, 0 = none) has passed.
deadline_reached() {
    [[ "$MAX_TOTAL_SECONDS" -gt 0 && $SECONDS -ge "$MAX_TOTAL_SECONDS" ]]
}

# One sample; also leaves the idle CPU percent in LAST_IDLE ("" when it could not be read).
sample() {
    local load usage
    load=$(load1)
    usage=$(cpu_usage)
    LAST_IDLE=$(echo "$usage" | awk '{gsub("%", "", $6); print $6}')
    log "phase=$PHASE load1=$load cpu: $usage net=$(network_probe) top: $(runner_top_processes)"
    echo "$PHASE $load" >> "$LOADS_FILE"
}

sample_for() {
    local end=$((SECONDS + $1))
    while [[ $SECONDS -lt $end ]] && ! deadline_reached; do
        sample
        sleep "$INTERVAL"
    done
}

# Samples for up to $1 seconds and records when the machine got idle again (at least 10% idle CPU in two
# consecutive samples) in SETTLED_AFTER, or "" if it never did. With STOP_WHEN_SETTLED=1 it stops there.
observe() {
    local started=$SECONDS
    local end=$((SECONDS + $1))
    local streak=0
    SETTLED_AFTER=""
    while [[ $SECONDS -lt $end ]] && ! deadline_reached; do
        sample
        if [[ -n "$LAST_IDLE" ]] && awk -v idle="$LAST_IDLE" 'BEGIN { exit !(idle >= 10) }'; then
            streak=$((streak + 1))
        else
            streak=0
        fi
        if [[ $streak -ge 2 && -z "$SETTLED_AFTER" ]]; then
            SETTLED_AFTER=$((SECONDS - started))
            log "machine idle again ($LAST_IDLE% idle CPU) after ${SETTLED_AFTER}s of observation"
            [[ "$STOP_WHEN_SETTLED" == "1" ]] && return 0
        fi
        sleep "$INTERVAL"
    done
    return 0
}

# simctl with a time limit: a saturated runner can make boot or shutdown take minutes.
simctl_timed() {
    local label="$1"
    shift
    local start=$SECONDS
    run_with_timeout "$COMMAND_TIMEOUT" xcrun simctl "$@"
    local status=$?
    if [[ $status -eq 124 ]]; then
        log "simctl $label gave up after ${COMMAND_TIMEOUT}s (abandoned while still running)"
    else
        log "simctl $label took $((SECONDS - start))s (exit $status)"
    fi
    return $status
}

# Max and last 1-minute load per phase, in the order the phases ran.
summary() {
    log "===== SUMMARY (1-minute load average; CPUs: $(sysctl -n hw.ncpu 2>/dev/null)) ====="
    awk '
        !($1 in seen) { seen[$1] = 1; order[++n] = $1; max[$1] = $2 }
        { if ($2 + 0 > max[$1] + 0) max[$1] = $2; last[$1] = $2 }
        END { for (i = 1; i <= n; i++) printf "phase %-9s max load1 %s, last %s\n", order[i], max[order[i]], last[order[i]] }
    ' "$LOADS_FILE" | while IFS= read -r line; do log "$line"; done
    if [[ -n "$RESULTS_TEXT" ]]; then
        printf '%s' "$RESULTS_TEXT" | while IFS= read -r line; do log "$line"; done
    fi
}

cleanup() {
    if [[ -n "$DEVICE_UDID" ]]; then
        # Short limits: this runs when the script is ending, possibly right after the deadline
        run_with_timeout 120 xcrun simctl shutdown "$DEVICE_UDID"
        if [[ "$DEVICE_CREATED" == "yes" ]]; then
            run_with_timeout 60 xcrun simctl delete "$DEVICE_UDID"
            log "deleted simulator $DEVICE_UDID"
        else
            log "left simulator $DEVICE_UDID shut down (it was not created by this script)"
        fi
    fi
}
trap cleanup EXIT

log "machine: $(sw_vers -productName) $(sw_vers -productVersion), $(sysctl -n hw.ncpu) CPUs, $(($(sysctl -n hw.memsize) / 1073741824)) GB RAM"
log "$(xcodebuild -version | tr '\n' ' ')"
log "disk free: $(df -h / | awk 'NR==2 {print $4}')"
log "parameters: iOS $SIM_OS, boots $BOOTS, first boot observed ${SAMPLE_SECONDS}s every ${INTERVAL}s (stop when settled: $STOP_WHEN_SETTLED), second boot ${SECOND_BOOT_SECONDS}s, settle ${SETTLE_SECONDS}s, deadline ${MAX_TOTAL_SECONDS}s, command timeout ${COMMAND_TIMEOUT}s, wait for idle host ${WAIT_HOST_IDLE_SECONDS}s"

PHASE="baseline"
sample
sleep "$INTERVAL"
sample

# Control: let the machine finish its own start-up work before any simulator is touched
if [[ "$WAIT_HOST_IDLE_SECONDS" -gt 0 ]]; then
    PHASE="prewait"
    WAIT_START=$SECONDS
    HOST_STREAK=0
    HOST_IDLE_AFTER=""
    while [[ $((SECONDS - WAIT_START)) -lt "$WAIT_HOST_IDLE_SECONDS" ]] && ! deadline_reached; do
        sample
        if [[ -n "$LAST_IDLE" ]] && awk -v idle="$LAST_IDLE" 'BEGIN { exit !(idle >= 80) }'; then
            HOST_STREAK=$((HOST_STREAK + 1))
        else
            HOST_STREAK=0
        fi
        if [[ $HOST_STREAK -ge 2 ]]; then
            HOST_IDLE_AFTER=$((SECONDS - WAIT_START))
            break
        fi
        sleep "$INTERVAL"
    done
    if [[ -n "$HOST_IDLE_AFTER" ]]; then
        log "host idle (at least 80% idle CPU) after ${HOST_IDLE_AFTER}s of waiting, before touching any simulator"
        RESULTS_TEXT="${RESULTS_TEXT}host: idle after ${HOST_IDLE_AFTER}s of waiting, before any simulator"$'\n'
    else
        log "host NOT idle after $((SECONDS - WAIT_START))s of waiting; continuing anyway"
        RESULTS_TEXT="${RESULTS_TEXT}host: NOT idle after $((SECONDS - WAIT_START))s of waiting (planned ${WAIT_HOST_IDLE_SECONDS}s)"$'\n'
    fi
fi

if [[ -z "$SIM_DEVICE_NAME" ]]; then
    PHASE="create"
    START=$SECONDS
    CREATE_OUTPUT=$(xcrun simctl create "runner-diagnostic" "$DEVICE_TYPE_ID" "$RUNTIME_ID" 2>&1)
    CREATE_STATUS=$?
    log "simctl create took $((SECONDS - START))s (exit $CREATE_STATUS)"
    if [[ $CREATE_STATUS -ne 0 ]]; then
        log "create failed: $CREATE_OUTPUT"
        summary
        exit 1
    fi
    DEVICE_UDID="$CREATE_OUTPUT"
    DEVICE_CREATED="yes"
else
    PHASE="select"
    # name<TAB>udid<TAB>state of the existing device, or nothing
    EXISTING=$(xcrun simctl list devices available -j | python3 -I -c '
import json, sys
runtime, name = sys.argv[1], sys.argv[2]
for d in json.load(sys.stdin)["devices"].get(runtime, []):
    if d["name"] == name and d["isAvailable"]:
        print(d["udid"] + "\t" + d["state"])
        break
' "$RUNTIME_ID" "$SIM_DEVICE_NAME")
    if [[ -z "$EXISTING" ]]; then
        log "no available simulator named '$SIM_DEVICE_NAME' on $RUNTIME_ID"
        summary
        exit 1
    fi
    EXISTING_UDID="${EXISTING%%$'\t'*}"
    EXISTING_STATE="${EXISTING##*$'\t'}"
    if [[ "$EXISTING_STATE" != "Shutdown" ]]; then
        # Never touch a simulator somebody may be using (also keeps this safe on a developer machine)
        log "simulator $EXISTING_UDID is $EXISTING_STATE, not Shutdown: refusing to use it"
        summary
        exit 1
    fi
    DEVICE_UDID="$EXISTING_UDID"
    log "using existing simulator '$SIM_DEVICE_NAME' ($DEVICE_UDID), state $EXISTING_STATE"
fi
sample

# Logs the language of the machine and the one stored in the device before it is ever booted. A new
# device starts with the machine's language, so on an English runner the setup action's extra
# "boot, set English, shut down" cycle may be unnecessary; this shows whether it is.
log_device_language() {
    local prefs="$HOME/Library/Developer/CoreSimulator/Devices/$DEVICE_UDID/data/Library/Preferences/.GlobalPreferences"
    local host_languages host_locale device_languages device_locale
    host_languages=$(defaults read -g AppleLanguages 2>/dev/null | tr -d '\n ')
    host_locale=$(defaults read -g AppleLocale 2>/dev/null)
    # Only read it when the file exists: for a missing path `defaults` falls back to the machine's own
    # values, which would be reported as the device's
    if [[ -f "$prefs.plist" ]]; then
        device_languages=$(defaults read "$prefs" AppleLanguages 2>/dev/null | tr -d '\n ')
        device_locale=$(defaults read "$prefs" AppleLocale 2>/dev/null)
    else
        device_languages="no-preferences-file"
        device_locale=""
    fi
    log "language before first boot: machine ${host_languages:-unknown} ${host_locale:-unknown}; device ${device_languages:-unknown} ${device_locale:-unknown}"
}

# Boots the device, waits for SpringBoard and observes the machine.
# $1 label, $2 boot phase, $3 observed phase, $4 seconds to observe
boot_cycle() {
    local label="$1" boot_phase="$2" booted_phase="$3" observe_seconds="$4"
    PHASE="$boot_phase"
    simctl_timed "boot ($label)" boot "$DEVICE_UDID"
    local start=$SECONDS
    local springboard="no"
    while [[ $((SECONDS - start)) -lt 180 ]] && ! deadline_reached; do
        if run_with_timeout 20 simulator_springboard_running "$DEVICE_UDID"; then
            springboard="yes"
            break
        fi
        sleep 2
    done
    log "$label: SpringBoard running: $springboard after $((SECONDS - start))s"
    sample
    PHASE="$booted_phase"
    local observe_start=$SECONDS
    observe "$observe_seconds"
    local observed=$((SECONDS - observe_start))
    if [[ -n "$SETTLED_AFTER" ]]; then
        RESULTS_TEXT="${RESULTS_TEXT}${label}: SpringBoard ${springboard}; idle CPU came back after ${SETTLED_AFTER}s of observation"$'\n'
    else
        RESULTS_TEXT="${RESULTS_TEXT}${label}: SpringBoard ${springboard}; the machine was NOT idle again in ${observed}s of observation (planned ${observe_seconds}s)"$'\n'
    fi
}

# $1 label, $2 shutdown phase, $3 settled phase
shutdown_cycle() {
    PHASE="$2"
    local start=$SECONDS
    simctl_timed "shutdown ($1)" shutdown "$DEVICE_UDID"
    RESULTS_TEXT="${RESULTS_TEXT}$1: shutdown took $((SECONDS - start))s"$'\n'
    PHASE="$3"
    sample_for "$SETTLE_SECONDS"
}

log_device_language
boot_cycle "first boot" boot booted "$SAMPLE_SECONDS"
shutdown_cycle "first boot" shutdown settled

if [[ "$BOOTS" == "2" ]] && ! deadline_reached; then
    boot_cycle "second boot" boot2 booted2 "$SECOND_BOOT_SECONDS"
    shutdown_cycle "second boot" shutdown2 settled2
fi

INCOMPLETE="no"
if deadline_reached; then
    INCOMPLETE="yes"
    log "DEADLINE of ${MAX_TOTAL_SECONDS}s reached: the diagnostic is INCOMPLETE"
fi
summary
if [[ "$INCOMPLETE" == "yes" ]]; then
    exit 3
fi
