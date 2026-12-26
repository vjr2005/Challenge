#!/bin/bash

# Waits until a booted simulator is usable, or until a timeout, logging the state of the machine.
#
# Why: on the xcode-27 image a new simulator keeps the 3-vCPU runner at 0% idle CPU for about 15 minutes
# after it boots (actions/runner-images#15553 and #15374; measured on the iOS 27.0 and 27.2 runtimes).
# Starting the tests meanwhile makes them and the build compete with that load, and the log of every
# sample shows whether a slow run was the runner.
#
# Usable means: SpringBoard is running in the simulator AND the machine has CPU to spare (idle at least
# min-idle percent in two consecutive samples). The load average is not used: it lags by about a minute.
#
# Calibration: on iOS 27.2 (image 20261216) two jobs became usable about 890 s after the gate started
# (one passed with 10 s to spare, the other was still at 0% idle when a 900 s limit cut it, about 30 s
# short); on iOS 27.0 a new simulator took about 17 minutes. The default timeout is 20 minutes, a margin
# over those. Every sample is logged so the threshold can be tuned.
#
# This script only reads: it never shuts the simulator down and never fails a build by itself. On a
# timeout it exits 1 and the caller decides; the setup action warns and carries on, as it did before
# the gate existed, because a failed job on a slow but healthy runner is worse than a slow one.
#
# Usage: wait-for-simulator.sh <udid> [timeout-seconds=1200] [min-idle-percent=10]
# Exit status: 0 usable, 1 not usable in time, 2 invalid arguments.

set -u

cd "$(dirname "$0")/../.." || exit 1
# shellcheck source=../test-helpers.sh
source Scripts/test-helpers.sh

UDID="${1:-}"
TIMEOUT="${2:-1200}"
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

log "simulator NOT usable after ${TIMEOUT}s: SpringBoard is not running or the runner has no idle CPU left"
exit 1
