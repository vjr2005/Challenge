#!/bin/zsh

# Generic test helper functions.
# Compatible with both bash (CI) and zsh (local).
#
# Environment variables:
#   DESTINATION        — xcodebuild destination (required)
#   OUTPUT_DIR         — base directory for logs and results (required)
#   DERIVED_DATA_PATH  — override DerivedData path (optional, defaults to $OUTPUT_DIR/<name>_derived_data)

# Runs tests and sets XCRESULT_PATH to the -resultBundlePath value.
# Returns the xcodebuild exit code.
# Usage: run_tests <name> <workspace> <scheme> [extra xcodebuild flags...]
run_tests() {
    local name="$1"
    local workspace="$2"
    local scheme="$3"
    shift 3
    local derived_data="${DERIVED_DATA_PATH:-$OUTPUT_DIR/${name}_derived_data}"

    # Detect -resultBundlePath in extra args
    local result_bundle_path=""
    local args=("$@")
    for ((i=0; i<${#args[@]}; i++)); do
        if [[ "${args[$i]}" == "-resultBundlePath" ]]; then
            result_bundle_path="${args[$((i+1))]}"
            break
        fi
    done

    mkdir -p "$OUTPUT_DIR"

    echo "Running tests for scheme '$scheme'..."
    xcodebuild test \
        -workspace "$workspace" \
        -scheme "$scheme" \
        -destination "$DESTINATION" \
        -derivedDataPath "$derived_data" \
        -enableCodeCoverage YES \
        "$@" \
        2>&1 | tee "$OUTPUT_DIR/${name}.log" | tail -5
    # Read xcodebuild's exit code in the SAME statement that declares the variable, right after
    # the pipeline: any command in between (`local test_exit`, `[[ ... ]]`) resets the pipeline
    # status, which made this always 0 and hid failing runs. bash exposes PIPESTATUS (0-based),
    # zsh exposes pipestatus (1-based); the unset one expands empty, so the other is used.
    local test_exit="${PIPESTATUS[0]:-${pipestatus[1]}}"

    XCRESULT_PATH="$result_bundle_path"

    return $test_exit
}

# True when SpringBoard is running inside the simulator given as $1 (its UDID).
# `launchctl print system` does not list SpringBoard on iOS 27, so a probe based on it never matches;
# `launchctl list` shows it with its PID ("-" in the first column when it is not running).
simulator_springboard_running() {
    xcrun simctl spawn "$1" launchctl list 2>/dev/null \
        | awk '$3 == "com.apple.SpringBoard" && $1 ~ /^[0-9]+$/ { found = 1 } END { exit !found }'
}

# Runs "$@" in the background and gives up after $1 seconds (exit status 124); otherwise returns its
# exit status. macOS has no `timeout`, and on a saturated runner even `simctl` can take minutes.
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

# Prints the 5 processes using the most CPU as "12.3%name 4.5%name ...".
runner_top_processes() {
    ps -Ao pcpu=,comm= -r | head -n 5 | awk '{c=$1; $1=""; sub(/^ /, ""); n=split($0, p, "/"); printf "%s%%%s ", c, p[n]}'
}

# Prints a heartbeat while tests run, so a stuck or overloaded runner is visible in the live
# log and kept in "$OUTPUT_DIR/runner-monitor.log" (uploaded with the test results).
# run_tests only shows the last lines of xcodebuild, so without this a hang looks like silence.
# Each tick: load average, booted simulators, the processes using the most CPU and the last line of
# the newest xcodebuild log.
# The monitor stops on its own when the shell exits (EXIT trap), including after `set -e` failures.
# Usage: start_runner_monitor [interval-seconds]   (needs OUTPUT_DIR; stop with stop_runner_monitor)
start_runner_monitor() {
    local interval="${1:-60}"
    local monitor_log="$OUTPUT_DIR/runner-monitor.log"
    mkdir -p "$OUTPUT_DIR"

    (
        # Stop the sleeping child together with the loop, or it would keep the step's output open
        local sleep_pid=""
        trap '[[ -n "$sleep_pid" ]] && kill "$sleep_pid" 2>/dev/null; exit 0' TERM
        while true; do
            local newest_log
            # find, not a glob: zsh aborts on a glob without matches
            newest_log=$(find "$OUTPUT_DIR" -maxdepth 1 -name '*.log' ! -name 'runner-monitor.log' -exec ls -t {} + 2>/dev/null | head -n 1)
            {
                echo "[monitor $(date -u +%H:%M:%S)] load: $(uptime | sed 's/.*load averages*: //')" \
                    "| booted simulators: $(xcrun simctl list devices booted 2>/dev/null | grep -c Booted)" \
                    "| top: $(runner_top_processes)"
                if [[ -n "$newest_log" ]]; then
                    echo "[monitor] $(basename "$newest_log"): $(wc -l < "$newest_log" | tr -d ' ') lines," \
                        "last: $(tail -n 1 "$newest_log" | cut -c1-150)"
                fi
            } | tee -a "$monitor_log"
            sleep "$interval" &
            sleep_pid=$!
            wait "$sleep_pid"
        done
    ) < /dev/null &
    RUNNER_MONITOR_PID=$!
    # zsh runs an EXIT trap set inside a function when that function returns, not when the shell
    # exits, which would stop the monitor immediately; zsh has its own shell-exit hook.
    if [[ -n "${ZSH_VERSION:-}" ]]; then
        zshexit_functions+=(stop_runner_monitor)
    else
        trap stop_runner_monitor EXIT
    fi
}

stop_runner_monitor() {
    if [[ -n "${RUNNER_MONITOR_PID:-}" ]]; then
        kill "$RUNNER_MONITOR_PID" 2>/dev/null
        wait "$RUNNER_MONITOR_PID" 2>/dev/null
        RUNNER_MONITOR_PID=""
    fi
    return 0
}

# Frees the runner after a test step that failed or timed out. Leftover xcodebuild processes and
# booted simulators keep the machine loaded, and the steps that follow (test report, artifact upload,
# post-job cache) then crawl until the job limit cancels the job, which also loses its log.
# CI only: it kills processes, so it does nothing outside GitHub Actions (which sets CI).
cleanup_runner() {
    if [[ -z "${CI:-}" ]]; then
        echo "cleanup_runner: skipped (not running on CI)"
        return 0
    fi
    echo "cleanup_runner: before: $(pgrep -x xcodebuild | wc -l | tr -d ' ') xcodebuild," \
        "$(xcrun simctl list devices booted 2>/dev/null | grep -c Booted) booted simulators"
    # `|| true`: pkill exits 1 when nothing matches, which would abort this function under `bash -e`
    # (the shell GitHub uses) before the simulators are shut down
    pkill -x xcodebuild 2>/dev/null || true
    pkill -x xcresulttool 2>/dev/null || true
    xcrun simctl shutdown all 2>/dev/null || true
    echo "cleanup_runner: after: $(pgrep -x xcodebuild | wc -l | tr -d ' ') xcodebuild," \
        "$(xcrun simctl list devices booted 2>/dev/null | grep -c Booted) booted simulators"
    return 0
}

# Merges two xcresult bundles.
# Usage: merge_xcresults <xcresult_a> <xcresult_b>
# Sets MERGED_XCRESULT_PATH to the result.
merge_xcresults() {
    local xcresult_a="$1"
    local xcresult_b="$2"
    MERGED_XCRESULT_PATH="$OUTPUT_DIR/merged/AllTests.xcresult"

    mkdir -p "$OUTPUT_DIR/merged"

    echo "Merging xcresult bundles..."
    if ! xcrun xcresulttool merge "$xcresult_a" "$xcresult_b" \
        --output-path "$MERGED_XCRESULT_PATH"; then
        echo "Warning: merge failed"
        MERGED_XCRESULT_PATH=""
    fi
}

# Cleans previous output and default DerivedData to prevent stale coverage artifacts.
# Usage: clean <project_name>
clean() {
    local project_name="$1"
    rm -rf "$OUTPUT_DIR" 2>/dev/null
    if [[ -d "$OUTPUT_DIR" ]]; then
        echo "Warning: could not fully remove $OUTPUT_DIR (Xcode may have it open). Retrying..."
        sleep 1
        rm -rf "$OUTPUT_DIR" 2>/dev/null
    fi
    echo "Cleaning default DerivedData..."
    find ~/Library/Developer/Xcode/DerivedData -maxdepth 1 -name "${project_name}-*" -exec rm -rf {} + 2>/dev/null
}

# Creates or reuses a cloned simulator for parallel test execution.
# Usage: setup_parallel_simulator <device> <os>
# Sets: CLONE_UDID, CREATED_SIMULATOR, UI_DESTINATION
CLONE_UDID=""
CREATED_SIMULATOR=false

setup_parallel_simulator() {
    local device="$1"
    local os="$2"
    local clone_name="${device} (Tests Clone)"
    local device_id="com.apple.CoreSimulator.SimDeviceType.${device// /-}"
    local runtime_id="com.apple.CoreSimulator.SimRuntime.iOS-${os//./-}"

    # Find existing simulator, preferring booted over shutdown
    local clone_line
    clone_line=$(xcrun simctl list devices "iOS $os" | grep "$clone_name" | grep "Booted" | head -1)
    if [[ -z "$clone_line" ]]; then
        clone_line=$(xcrun simctl list devices "iOS $os" | grep "$clone_name" | head -1)
    fi

    if [[ -n "$clone_line" ]]; then
        CLONE_UDID=$(echo "$clone_line" | grep -oE '[0-9A-Fa-f]{8}-([0-9A-Fa-f]{4}-){3}[0-9A-Fa-f]{12}')
        echo "Reusing existing simulator: $clone_name ($CLONE_UDID)"
    else
        echo "Creating simulator for parallel execution..."
        CLONE_UDID=$(xcrun simctl create "$clone_name" "$device_id" "$runtime_id")
        CREATED_SIMULATOR=true
        echo "Created simulator: $clone_name ($CLONE_UDID)"
    fi

    # Ensure English locale (boot → configure → shutdown)
    # xcodebuild will boot it again with the correct language applied
    xcrun simctl boot "$CLONE_UDID" 2>/dev/null || true
    xcrun simctl spawn "$CLONE_UDID" defaults write "Apple Global Domain" AppleLanguages -array en
    xcrun simctl spawn "$CLONE_UDID" defaults write "Apple Global Domain" AppleLocale -string en_US
    xcrun simctl shutdown "$CLONE_UDID" 2>/dev/null || true

    UI_DESTINATION="platform=iOS Simulator,id=$CLONE_UDID"
}

# Cleans up a cloned simulator created by setup_parallel_simulator.
# Use with: trap cleanup_simulator EXIT
cleanup_simulator() {
    if $CREATED_SIMULATOR && [[ -n "$CLONE_UDID" ]]; then
        echo "Cleaning up test simulator..."
        xcrun simctl delete "$CLONE_UDID" 2>/dev/null || true
    fi
}
