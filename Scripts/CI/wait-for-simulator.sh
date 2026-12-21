#!/bin/bash

# Waits until a booted simulator is usable, or fails with diagnostics instead of letting a saturated
# runner burn the whole job.
#
# Why: on the xcode-27 image a booted simulator can keep the 3-vCPU runner at 0% idle CPU for more than
# 10 minutes (actions/runner-images#15553, measured with Scripts/CI/diagnose-runner.sh). The tests then
# hit their time limit, every following step crawls and the job is cancelled by its limit, which loses
# its log. Failing here ends the job in minutes and keeps the log.
#
# Usable means: SpringBoard is running in the simulator AND the machine has CPU to spare (idle at least
# min-idle percent in two consecutive samples). The load average is not used: it lags by about a minute.
#
# Calibration: in a healthy run about 11 minutes passed between creating the simulator and starting the
# tests (about 5 min creating and configuring it, about 6 min in a wait loop whose SpringBoard probe
# could never match, so the real boot time is unknown), and its tests then ran normally. The default
# timeout is 15 minutes, a margin over that; a saturated runner showed 0.0% idle in every sample for
# more than 10 minutes. Every sample is logged so the threshold can be tuned.
#
# This script only reads: it never shuts the simulator down, so the caller decides what to do on failure.
#
# Usage: wait-for-simulator.sh <udid> [timeout-seconds=900] [min-idle-percent=10]
# Exit status: 0 usable, 1 not usable in time, 2 invalid arguments.

set -u

cd "$(dirname "$0")/../.." || exit 1
# shellcheck source=../test-helpers.sh
source Scripts/test-helpers.sh

UDID="${1:-}"
TIMEOUT="${2:-900}"
MIN_IDLE="${3:-10}"
POLL_SECONDS=15

if ! [[ "$UDID" =~ ^[0-9A-Fa-f-]{36}$ ]] || ! [[ "$TIMEOUT" =~ ^[0-9]+$ ]] || ! [[ "$MIN_IDLE" =~ ^[0-9]+$ ]]; then
    echo "Usage: $0 <simulator-udid> [timeout-seconds] [min-idle-percent]" >&2
    exit 2
fi

log() {
    echo "[simulator-gate $(date -u +%H:%M:%S)] $*"
}

springboard_ready() {
    simulator_springboard_running "$UDID"
}

# macOS has no `timeout`: run the command in the background and give up after $1 seconds.
# Under saturation even `simctl spawn` can take minutes, which would stall the whole loop.
run_with_timeout() {
    local limit="$1"
    shift
    "$@" >/dev/null 2>&1 &
    local pid=$!
    local waited=0
    while kill -0 "$pid" 2>/dev/null; do
        if [[ $waited -ge $limit ]]; then
            kill "$pid" 2>/dev/null
            wait "$pid" 2>/dev/null
            return 124
        fi
        sleep 1
        waited=$((waited + 1))
    done
    wait "$pid"
}

# CPU idle percent right now ("?" when it cannot be read).
cpu_idle() {
    local idle
    idle=$(LC_ALL=C top -l 2 -n 0 -s 1 2>/dev/null | grep "CPU usage" | tail -n 1 | awk '{print $7}' | tr -d '%')
    if [[ "$idle" =~ ^[0-9]+(\.[0-9]+)?$ ]]; then
        echo "$idle"
    else
        echo "?"
    fi
}

has_idle() {
    [[ "$1" == "?" ]] || awk -v idle="$1" -v min="$MIN_IDLE" 'BEGIN { exit !(idle >= min) }'
}

log "waiting up to ${TIMEOUT}s for simulator $UDID (SpringBoard running and at least ${MIN_IDLE}% idle CPU)"
START=$SECONDS
STREAK=0
while [[ $((SECONDS - START)) -lt $TIMEOUT ]]; do
    SPRINGBOARD="no"
    run_with_timeout 20 springboard_ready && SPRINGBOARD="yes"
    IDLE=$(cpu_idle)
    log "elapsed=$((SECONDS - START))s springboard=$SPRINGBOARD idle=${IDLE}% load1=$(LC_ALL=C uptime | sed 's/.*load averages*: *//' | awk '{gsub(",", "", $1); print $1}') top: $(runner_top_processes)"

    if [[ "$SPRINGBOARD" == "yes" ]] && has_idle "$IDLE"; then
        STREAK=$((STREAK + 1))
    else
        STREAK=0
    fi
    if [[ $STREAK -ge 2 ]]; then
        log "simulator usable after $((SECONDS - START))s"
        exit 0
    fi
    sleep "$POLL_SECONDS"
done

log "simulator NOT usable after ${TIMEOUT}s"
echo "::error::Simulator not usable after ${TIMEOUT}s: SpringBoard is not running or the runner has no idle CPU left (see docs/CI.md#simulator-readiness and actions/runner-images#15553)"
exit 1
