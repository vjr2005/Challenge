# Continuous Integration

The project uses [GitHub Actions](https://github.com/features/actions) to run quality checks on every pull request targeting `main` and on-demand via manual trigger.

## Workflow Overview

### Triggers

| Trigger | Workflow | When |
|---------|----------|------|
| `pull_request` | Quality Checks | Automatically on every PR targeting `main` |
| `workflow_dispatch` | Quality Checks | Manually from **Actions** > **Quality Checks** > **Run workflow** |
| `workflow_dispatch` | [Run Single Test](#run-single-test) | Manually — runs a specific test N times to reproduce flaky failures |
| `workflow_dispatch` | [Diagnose Runner](#diagnose-runner) | Manually — boots a simulator on the runner and samples its load, with no build and no tests |
| `workflow_dispatch` | [Clear Caches](#clear-caches) | Manually — deletes the selected GitHub Actions caches |

### Jobs

The CI workflow (`.github/workflows/quality-checks.yml`) first decides whether the change touches code, then runs the test jobs in parallel:

| Job | Runner | Description |
|-----|--------|-------------|
| **Detect Changes** | `ubuntu-latest` | Lists the files changed by the PR and decides whether anything other than documentation changed (`Scripts/CI/detect-code-changes.sh`) |
| **Unit & Snapshot Tests** | `xcode-27` | Runs SwiftLint in strict mode, then unit and snapshot tests, then Periphery dead code detection |
| **UI Tests** | `xcode-27` | Runs UI tests with SwiftMockServer |
| **Quality Gate** | `xcode-27` (`ubuntu-latest` for documentation-only changes) | Verifies both test jobs passed, merges coverage data, enforces coverage threshold |

The **Lint** step of the Unit & Snapshot Tests job runs `swiftlint lint --strict` on every module (`included` in `.swiftlint.yml`: `App`, `AppKit`, `Features`, `Libraries`, `Shared`) before the tests, so any SwiftLint warning fails the job and, through the Quality Gate, the PR. Violations are reported as GitHub annotations.

Unit & Snapshot Tests and UI Tests run **in parallel** on separate macOS runners. The Quality Gate job waits for both to complete before reporting the final status.

### Documentation-only Changes

When a pull request only changes documentation (`*.md`, `docs/**` and `.claude/**`), the Unit & Snapshot Tests and UI Tests jobs are skipped and the Quality Gate reports success on an `ubuntu-latest` runner without merging coverage, so the required check is still reported in seconds instead of ~30 minutes. Everything else counts as code, including `.github/**`, `.swiftlint.yml`, `.mise.toml`, `Tuist/**` and `Scripts/**`, so changes to the CI itself or to the tool configuration always run the full pipeline.

The Detect Changes job also keeps a **single comment on the PR** explaining that the tests were skipped because only documentation changed. The comment is updated on every push and removed as soon as a commit touches code, so it never describes a stale state. The Quality Gate also writes the same notice to the Actions Summary.

The decision fails safe: manual runs (`workflow_dispatch`), an empty or unreadable file list, or a failure of the detection API call all run the full pipeline. If the Detect Changes job itself fails, the Quality Gate fails.

### Composite Actions

Both test jobs share common steps extracted into reusable composite actions:

| Action | Path | Description |
|--------|------|-------------|
| **Setup** | `.github/actions/setup/` | Select Xcode, install mise tools, cache and install SPM dependencies, generate Xcode project, create the simulator if the runtime does not ship the device (English locale), boot simulator |
| **Test Report** | `.github/actions/test-report/` | Upload `.xcresult` artifact, parse failures and retried tests into combined markdown summary, comment on PR |

### Unit & Snapshot Tests Steps

| Step | Description |
|------|-------------|
| Checkout | Clone the repository |
| Setup environment | Composite action: Xcode, mise, caching, SPM, project generation, simulator boot |
| Lint | `mise x -- swiftlint lint --strict --reporter github-actions-logging` over every module (`included` in `.swiftlint.yml`); any warning fails the job before the tests run |
| Run unit and snapshot tests | Sources `Scripts/test-helpers.sh` and calls `run_tests` with `Challenge (Dev)` scheme, retry-on-failure (35 min step timeout) |
| Upload coverage data | Uploads `.xcresult` bundle as artifact for coverage merging (1-day retention) |
| Test report | Always: composite action that uploads `.xcresult` artifact (on failure), parses failures and retried tests, writes combined summary to Actions Summary and PR comment |
| Detect dead code | `mise x -- periphery scan --skip-build` reusing the test build index (informational, never blocks CI) |
| Periphery summary | Parses Periphery output and writes markdown to Actions Summary |
| Comment PR (Periphery) | PR only: posts the Periphery summary as a PR comment |

### UI Tests Steps

| Step | Description |
|------|-------------|
| Checkout | Clone the repository |
| Setup environment | Composite action: Xcode, mise, caching, SPM, project generation, simulator boot |
| Run UI tests | Sources `Scripts/test-helpers.sh` and calls `run_tests` with `ChallengeUITests` scheme, retry-on-failure and app relaunch (35 min timeout) |
| Upload coverage data | Uploads `.xcresult` bundle as artifact for coverage merging (1-day retention) |
| Test report | Always: composite action that uploads `.xcresult` artifact (on failure), parses failures and retried tests, writes combined summary to Actions Summary and PR comment |

### Quality Gate

The Quality Gate job always runs, so the required status check is always reported. For documentation-only changes it only confirms that the change detection succeeded. Otherwise it runs on `xcode-27` (requires Xcode tools for coverage merging) and:

1. **Verifies** both test jobs succeeded
2. **Downloads** coverage artifacts from both test jobs
3. **Merges** the `.xcresult` bundles using `xcrun xcresulttool merge`
4. **Extracts** coverage data using `xcrun xccov view --report --json`
5. **Generates** a coverage report table (per module + total)
6. **Writes** to `GITHUB_STEP_SUMMARY` (visible on every run, including manual triggers)
7. **Comments on PR** (PR trigger only) with the same coverage table
8. **Enforces** a minimum coverage threshold (80%) — the job fails if total coverage is below

This is the required status check for branch protection.

## Feedback Output

Test failures, Periphery results, retry summaries, and code coverage are always written to **`GITHUB_STEP_SUMMARY`**, which is visible in the **Actions** > run > **Summary** tab regardless of the trigger. When the workflow is triggered by a pull request, the same content is also posted as a PR comment.

| Output | Trigger | Where |
|--------|---------|-------|
| `GITHUB_STEP_SUMMARY` | PR + Manual | Actions > run > Summary |
| PR comment | PR only | Pull request conversation |

## Code Coverage

Coverage data is collected from both test jobs and merged in the Quality Gate job to produce a unified report. The report includes per-module line coverage and a total. Only source framework targets are included (test bundles and mocks are excluded).

The minimum coverage threshold is **80%**. If total coverage falls below this value, the Quality Gate fails and the PR cannot be merged.

| Config | Value |
|--------|-------|
| Threshold | 80% (configurable via `COVERAGE_THRESHOLD` env var in workflow) |
| Merge tool | `xcrun xcresulttool merge` |
| Report tool | `xcrun xccov view --report --json` |
| Included targets | All source targets (excluding `*Mock*`, `*Test*`, `SnapshotTestKit`, `SnapshotTesting`) |

## Test Failure Artifacts

When tests fail, the corresponding job:

1. **Uploads the `.xcresult` bundle** as a GitHub artifact (`unit-snapshot-results` or `ui-test-results`), retained for 7 days
2. **Writes a summary** to the Actions Summary tab with a table of failed tests and a download link
3. **Posts a PR comment** (PR trigger only) with the same content

<img src="screenshots/test-failure-comment.png" width="100%">

The artifact also contains the full xcodebuild logs (`unit_snapshot.log`, `ui.log`) and `runner-monitor.log`. The artifact uploads the `test_output` directory (not the bundle itself) so that the `.xcresult` directory name is preserved when extracted from the zip. To inspect failures, download the artifact, extract it, and open the `.xcresult` file in Xcode.

## Periphery Results

Periphery runs with `continue-on-error: true` in the Unit & Snapshot Tests job so it never blocks the pipeline. After execution, the workflow parses the output and writes a summary to the Actions Summary tab with:

- A table of unused code occurrences (file, line, description)
- If no issues are found, a success message

When triggered by a PR, the same summary is posted as a PR comment.

<img src="screenshots/periphery-comment.png" width="100%">

## Manual Trigger

Additionally, you can run the workflow manually from **Actions** > **Quality Checks** > **Run workflow**.

<img src="screenshots/manual-trigger.png" width="100%">

## Run Single Test

A separate workflow (`.github/workflows/run-single-test.yml`) allows running a specific test N times on CI. This is useful for reproducing flaky tests that only fail on CI runners.

### Trigger

Manual only: **Actions** > **Run Single Test** > **Run workflow**.

### Inputs

| Input | Required | Default | Description |
|-------|----------|---------|-------------|
| `test-target` | Yes | — | Test identifier in `TestTarget/TestClass/testMethod` format (e.g., `ChallengeUITests/CharacterDetailUITests/testCharacterDetailErrorRetryRefreshEpisodesAndBack`) |
| `repeat-count` | No | `1` | Number of times to run the test |

### Behavior

- Each run uses `run_tests` from `Scripts/test-helpers.sh` with `-only-testing:` to target a specific test.
- The scheme is auto-detected from the test target (`ChallengeUITests` for UI tests, `Challenge (Dev)` otherwise).
- The workflow logs a pass/fail result per run and prints a summary at the end.
- If **any** run fails, the workflow fails.
- All `.xcresult` bundles, the xcodebuild logs and `runner-monitor.log` are uploaded as a single artifact (`test-results`, 7-day retention) for post-mortem inspection.
- The job allows 60 minutes (setup up to 20, test step up to 35) so the step limit fires before the job limit and the results are still uploaded.

## Diagnose Runner

A separate workflow (`.github/workflows/diagnose-runner.yml`) checks whether a slow or stuck run comes from the runner image or from this project. It builds nothing and runs no tests: it selects Xcode, creates its own throwaway simulator, boots it and samples the machine with `Scripts/CI/diagnose-runner.sh`. It always ends by itself, so its job log is kept.

### Trigger

**Actions** > **Diagnose Runner** > **Run workflow**.

### Inputs

| Input | Default | Description |
|-------|---------|-------------|
| `xcode-version` | `27.3` | Xcode to select (`/Applications/Xcode_<version>.app`); `27.1` is the image default, useful to compare |
| `device-name` | empty | Name of an existing simulator to boot (e.g. `iPhone 17`); empty creates a new one. An existing device is never deleted, and one that is already booted is refused |
| `ios-version` | `27.0` | iOS simulator runtime |
| `boots` | `1` | `2` boots the simulator a second time after the first shutdown and stops observing each boot as soon as the machine is idle again (at least 10% idle CPU in two consecutive samples) |
| `sample-minutes` | `10` | Minutes to observe the first boot |
| `host-idle-wait-minutes` | `0` | Minutes to wait for the runner itself to be idle (at least 80% idle CPU in two consecutive samples) before touching any simulator; `0` does not wait. A control: at the start of a job the runner is busy with its own start-up work (its load average was 74-120 and its CPU 10-35% idle at the first samples) |

### Behavior

Phases, in order: `baseline`, `prewait` (only with `host-idle-wait-minutes`), `create` (or `select` for an existing device), `boot`, `booted`, `shutdown`, `settled` (2 minutes after shutting down) and, with `boots` = 2, `boot2`, `booted2`, `shutdown2`, `settled2`. Before the first boot it also logs the language of the machine and the one stored in the new device: a new device starts with the machine's language, so on an English runner the setup action's extra "boot, set English, shut down" cycle may be unnecessary (not yet confirmed on CI). The summary also says, per boot, whether SpringBoard came up, how long the machine took to be idle again (or that it never was) and how long each shutdown took. Every sample prints the 1-minute load average, the CPU usage at that moment (the load average lags by about a minute), the time to reach `api.github.com` (to tell a loaded machine from a stalled network) and the processes using the most CPU. The end of the log summarizes the load per phase. The same files are uploaded as the `runner-diagnostic` artifact.

The script always ends by itself: it has an overall deadline (`MAX_TOTAL_SECONDS`) and a time limit for every `simctl boot` and `simctl shutdown` (`COMMAND_TIMEOUT`), because under saturation a shutdown took from 14 s to almost 10 minutes, and a job cancelled by its time limit loses its log. If the deadline is reached the summary is still printed and the script exits with status 3.

The workflow also has a temporary `push` trigger (this branch, only when the diagnostic changes) because a workflow that is not on the default branch cannot be dispatched by hand. A push runs the current control experiment (Xcode 27.3, wait up to 20 minutes for the runner to be idle, then a new simulator observed for up to 30 minutes). Remove that trigger before merging.

How to read it: a load that stays very high while the simulator is booted and does not settle after the shutdown points to the image (actions/runner-images#15553); a load that settles points elsewhere. With two boots, compare the time each boot took to be idle again. In the first two-boot run (one sample) the first boot of a new simulator took about 17 minutes from `simctl boot` to an idle machine and the second boot of the same simulator about 5, but the second one also happened 20 minutes later, when the runner's own start-up work was over, so that run does not tell the device's first-boot cost from the runner's start-up cost. The `prewait` control separates them: if a new simulator booted on an idle runner is light, the cost was the runner's start-up; if it still takes about 17 minutes, it is the simulator's first boot. Booting a fresh simulator raises the load a lot (in a local test it went from about 5 to over 250 on an 8-CPU Mac), so compare the `booted` and `settled` phases against `baseline` and look at whether it settles, not at the peak alone.

## Clear Caches

A separate workflow (`.github/workflows/clear-caches.yml`) deletes GitHub Actions caches on demand, for example when a stale DerivedData or Tuist cache causes build failures that do not reproduce locally.

### Trigger

Manual only: **Actions** > **Clear Caches** > **Run workflow**.

### Inputs

| Input | Required | Options | Description |
|-------|----------|---------|-------------|
| `scope` | Yes | `all`, `derived-data`, `tuist`, `mise` | Which caches to delete, matched by key prefix (`derived-data-`, `tuist-`, `mise-`); `all` clears the three |

The job lists up to 100 caches with `gh cache list` and deletes the ones that match, logging each deletion.

## GitHub Configuration

After pushing the workflow file, configure the repository:

### 1. Workflow Permissions (required for private repos)

1. Go to **Settings** > **Actions** > **General**
2. Under **Workflow permissions**, select **Read and write permissions**
3. Save

### 2. Branch Ruleset

1. Go to **Settings** > **Rules** > **Rulesets**
2. Click **New ruleset** > **New branch ruleset**
3. Configure:

| Field | Value |
|-------|-------|
| Ruleset name | `Protect main` |
| Enforcement status | `Active` |
| Target branches | **Add a target** > **Include default branch** |

4. Enable the following rules:

| Rule | Setting |
|------|---------|
| **Restrict deletions** | Enabled |
| **Require a pull request before merging** | Enabled |
| -- Required approvals | `1` |
| -- Dismiss stale approvals on new commits | Enabled |
| -- Require conversation resolution | Enabled |
| **Require status checks to pass** | Enabled |
| -- Status check | `Quality Gate` (type the name and click **+**) |
| -- Require branches to be up to date | Enabled |
| **Block force pushes** | Enabled |

5. Click **Create**

> **Note:** The `Quality Gate` status check will only appear after the workflow has run at least once. Create a test PR to trigger the first execution before configuring the ruleset.

> **Note:** The current `Protect main` ruleset also has one bypass actor, the repository **Admin** role (always), so an administrator can merge without waiting for the required check or the approval. Without the bypass, the rules above apply to everyone.

## Design Decisions

- **Composite actions**: Shared steps are extracted into reusable composite actions (`.github/actions/setup/` and `.github/actions/test-report/`). Both test jobs invoke the test-report action with `if: always()` so it runs regardless of test outcome. The action handles artifact upload (on failure only), failure/retry detection, Actions Summary, and PR comments. This eliminates duplication between the unit+snapshot and UI test jobs.
- **Xcode 27.3, simulator runtime iOS 27.0**: the `xcode-27` runner image (`xcode-27-arm64`, 20261216) installs Xcode 27.3 under `/Applications/Xcode_27.3.app` (`/Applications/Xcode.app` is the image default, 27.1) but its toolset sets `install_runtimes: none` for it, so there is no iOS 27.3 simulator runtime. Runtimes 27.0, 27.1 and 27.2 are installed. Tests therefore build with Xcode 27.3 and run on the iOS 27.0 runtime, where the committed snapshots were recorded (checked locally: the full module tests pass with Xcode 27.3 on iOS 27.0 with the original references; the iOS 27.3 runtime renders 7 Character snapshots differently). Do not raise `TUIST_TEST_OS` until the image ships the matching runtime and the snapshots are re-recorded.
- **Parallel jobs**: Unit+snapshot tests and UI tests run in separate macOS jobs to reduce total CI time. Total time = `max(unit+snapshot, UI)` instead of `sum()`.
- **No `paths-ignore`**: skipping the whole workflow for documentation PRs would leave the required `Quality Gate` check unreported and block the merge. The workflow always runs; only the expensive jobs are skipped.
- **Quality Gate**: A `xcode-27` job aggregates results from both test jobs, merges coverage data, and enforces the coverage threshold. It uses macOS because `xcresulttool merge` and `xccov` require Xcode tools. This is the single required status check for branch protection.
- **Coverage merging**: Both test jobs upload their `.xcresult` bundles as artifacts (1-day retention). The Quality Gate downloads and merges them with `xcresulttool merge` to produce accurate line-level coverage union, then extracts the report with `xccov`.
- **Periphery in unit tests job**: Periphery reuses the index store from the test build, so it runs in the same job as unit+snapshot tests.
- **Concurrency group**: Concurrent runs on the same branch are cancelled automatically, saving CI minutes.
- **Step summaries**: Test failures and Periphery results write to `GITHUB_STEP_SUMMARY` so feedback is visible on every run. PR comment steps reuse the summary output instead of duplicating markdown generation logic.
- **Manual trigger**: `workflow_dispatch` allows running the full pipeline without creating a PR. PR-specific steps (comments) are skipped automatically.
- **Test timeout**: Both test jobs have a 35-minute step timeout, a 30-minute setup timeout (the simulator readiness gate alone can wait up to 15), 5-minute limits on the cleanup, upload and report steps, and an 85-minute job timeout, to prevent frozen tests from blocking the pipeline. Every step limit must stay below the job limit (30 + 35 + 5 + 5 + 5 < 85): when the job limit fires first, the `always()` steps never run and the run leaves no log. On runs cancelled by the job limit, the logs of the cancelled jobs could not be retrieved afterwards (empty `gh run view --log`, 404 from the logs API) and no artifact was uploaded.
- **Runner monitor**: the test steps call `start_runner_monitor` (see `Scripts/test-helpers.sh`) before `run_tests`. It prints a heartbeat every 60 s (load average, booted simulators, the processes using the most CPU and the last xcodebuild line) to the live log and to `test_output/runner-monitor.log`, because `run_tests` only shows the last lines of xcodebuild and a hang otherwise looks like silence. The log is uploaded with the results when a job fails.
- **Runner cleanup**: right after the test step, an `always()` step runs `cleanup_runner`, which kills leftover `xcodebuild`/`xcresulttool` processes and shuts down the simulators. A timed-out test step otherwise leaves the runner loaded, and the report, upload and post-job steps that follow crawl until the job limit cancels the job. It only acts on CI (it checks `CI`).
- **Test retry**: Both test jobs use `-retry-tests-on-failure` to automatically retry failed tests once. Only the failed tests are re-executed, not the entire suite. UI tests additionally use `-test-repetition-relaunch-enabled YES` to relaunch the app between retries (necessary when a test crashes). This handles transient failures caused by CI resource pressure (e.g., timeouts, background assertion errors).
- **Extracted report scripts**: Report generation logic (test results, coverage, Periphery) lives in standalone scripts under `Scripts/CI/`. Workflow YAML is a thin orchestration layer that captures stdout and writes to `GITHUB_STEP_SUMMARY` / `GITHUB_OUTPUT`. This enables local testing, proper IDE support (syntax highlighting, linting), and clean separation between report computation and GitHub Actions plumbing. See [Scripts](Scripts.md#ci-scripts) for details.
- **Simulator readiness**: the setup action fails the job when the booted simulator is not usable in time, and the test steps retry transient failures. See [Simulator Readiness](#simulator-readiness).

## Simulator Readiness

Simulator stability on CI needs two layers because no single mechanism guarantees readiness:

- **Layer 1: readiness gate** (setup action). After booting the simulator, `Scripts/CI/wait-for-simulator.sh` waits until SpringBoard is running inside it **and** the machine is at least 10% idle (two consecutive samples, every 15 s). SpringBoard is detected with `launchctl list` (`simulator_springboard_running` in `Scripts/test-helpers.sh`). The CPU idle percentage is used instead of the load average, which lags by about a minute.
  - If the simulator is not usable within `simulator-ready-timeout` (default 900 s), **the job fails right there**, with every sample in the log, and the simulator is shut down. Before, the step warned and continued, and the job then burned all its time limit on a saturated runner (a job cancelled by its time limit loses its log).
  - The default is calibrated with data: in a healthy run (October, tests then ran normally) about 11 minutes passed between creating the simulator and starting the tests: about 5 min creating and configuring it and about 6 min in the old wait loop, whose probe could never match, so how long the simulator really needed is unknown. A saturated runner showed 0.0% idle CPU in every sample for more than 10 minutes. 15 minutes is therefore a margin over what a healthy run was seen to spend, not a measured boot time; the gate logs every sample so it can be tuned.
  - The previous probe, `launchctl print system`, never matches on iOS 27 (checked on the 27.0 and 27.3 simulator runtimes: SpringBoard is not listed there), so the old 60-second wait could not succeed and only spent time.
- **Layer 2: test retry** (both jobs). If a test still fails due to a transient simulator issue, xcodebuild retries it once (see *Test retry* above).

Why not `xcrun simctl bootstatus`: it blocks until the simulator reports "fully booted", but on CI runners it can hang indefinitely. Why not `sleep N`: a fixed delay is a guess; polling adapts to the actual boot time.

Known runner issue: on the `xcode-27` image (20261216) a booted simulator can keep the 3-vCPU runner at 0% idle CPU for more than 10 minutes (actions/runner-images#15553). The gate turns that into a fast failure with a log; [Diagnose Runner](#diagnose-runner) measures it. The setup action creates the simulator when the image lacks it: it boots it once to set English, shuts it down and boots it again, so a new device pays its first-boot work before the gate even starts. That was not changed.

For local development, if the simulator becomes corrupted, use `./Scripts/reset-simulators.sh` (see [Scripts](Scripts.md#reset-simulators-script)).

## Production Tooling

This project uses a lightweight GitHub Actions setup suited for a challenge project. In a production iOS application, consider integrating industry-standard tools for automation, quality, and distribution:

| Tool | Purpose |
|------|---------|
| [Fastlane](https://fastlane.tools/) | Automates code signing (`match`), screenshots, TestFlight uploads, and App Store releases |
| [Bitrise](https://bitrise.io/) | Mobile-specialized CI/CD platform with managed macOS runners and Xcode pre-installed |
| [SonarQube / SonarCloud](https://www.sonarsource.com/) | Static code analysis that detects bugs, vulnerabilities, code smells, and tracks technical debt in Swift code |
| [Firebase App Distribution](https://firebase.google.com/products/app-distribution) | Distributes ad-hoc builds to testers without requiring TestFlight or App Store Connect |
| [Danger](https://danger.systems/swift/) | Automates code review conventions (PR size, changelog enforcement, SwiftLint violations) by commenting on PRs |
