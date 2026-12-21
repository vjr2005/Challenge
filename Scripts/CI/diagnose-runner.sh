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
# Environment:
#   SIM_OS           iOS runtime version (default 27.0)
#   SIM_DEVICE_TYPE  CoreSimulator device type suffix (default iPhone-17-Pro)
#   SIM_DEVICE_NAME  name of an existing simulator to use instead of creating one (default: create)
#   OUTPUT_DIR       where runner-diagnostic.log is written (default test_output)
#
# Phases, in order: baseline, create (or select), boot, booted, shutdown, settled.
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

RUNTIME_ID="com.apple.CoreSimulator.SimRuntime.iOS-${SIM_OS//./-}"
DEVICE_TYPE_ID="com.apple.CoreSimulator.SimDeviceType.${SIM_DEVICE_TYPE}"
LOG_FILE="$OUTPUT_DIR/runner-diagnostic.log"
LOADS_FILE="$OUTPUT_DIR/runner-diagnostic-loads.txt"
DEVICE_UDID=""
DEVICE_CREATED="no"
PHASE="baseline"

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

sample() {
    local load
    load=$(load1)
    log "phase=$PHASE load1=$load cpu: $(cpu_usage) net=$(network_probe) top: $(runner_top_processes)"
    echo "$PHASE $load" >> "$LOADS_FILE"
}

sample_for() {
    local end=$((SECONDS + $1))
    while [[ $SECONDS -lt $end ]]; do
        sample
        sleep "$INTERVAL"
    done
}

# Max and last 1-minute load per phase, in the order the phases ran.
summary() {
    log "===== SUMMARY (1-minute load average; CPUs: $(sysctl -n hw.ncpu 2>/dev/null)) ====="
    awk '
        !($1 in seen) { seen[$1] = 1; order[++n] = $1; max[$1] = $2 }
        { if ($2 + 0 > max[$1] + 0) max[$1] = $2; last[$1] = $2 }
        END { for (i = 1; i <= n; i++) printf "phase %-9s max load1 %s, last %s\n", order[i], max[order[i]], last[order[i]] }
    ' "$LOADS_FILE" | while IFS= read -r line; do log "$line"; done
}

cleanup() {
    if [[ -n "$DEVICE_UDID" ]]; then
        xcrun simctl shutdown "$DEVICE_UDID" >/dev/null 2>&1
        if [[ "$DEVICE_CREATED" == "yes" ]]; then
            xcrun simctl delete "$DEVICE_UDID" >/dev/null 2>&1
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
log "parameters: iOS $SIM_OS, sample ${SAMPLE_SECONDS}s every ${INTERVAL}s, settle ${SETTLE_SECONDS}s"

PHASE="baseline"
sample
sleep "$INTERVAL"
sample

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

PHASE="boot"
START=$SECONDS
xcrun simctl boot "$DEVICE_UDID" 2>&1 | tee -a "$LOG_FILE"
log "simctl boot took $((SECONDS - START))s"
START=$SECONDS
SPRINGBOARD="no"
while [[ $((SECONDS - START)) -lt 180 ]]; do
    if simulator_springboard_running "$DEVICE_UDID"; then
        SPRINGBOARD="yes"
        break
    fi
    sleep 2
done
log "SpringBoard ready: $SPRINGBOARD after $((SECONDS - START))s"
sample

PHASE="booted"
sample_for "$SAMPLE_SECONDS"

PHASE="shutdown"
START=$SECONDS
xcrun simctl shutdown "$DEVICE_UDID" 2>&1 | tee -a "$LOG_FILE"
log "simctl shutdown took $((SECONDS - START))s"

PHASE="settled"
sample_for "$SETTLE_SECONDS"

summary
