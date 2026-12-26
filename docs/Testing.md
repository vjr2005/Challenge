# Testing

## Test Types

| Type | Framework | Location |
|------|-----------|----------|
| Unit Tests | Swift Testing | `*/Tests/Unit/` |
| Snapshot Tests | ChallengeSnapshotTestKit | `*/Tests/Snapshots/` |
| UI Tests | Swift Testing + XCUIAutomation | `App/Tests/UI/` |

## Test Structure

Tests follow Given/When/Then structure:

```swift
@Test("Fetches characters from repository")
func fetchesCharacters() async throws {
    // Given
    let sut = GetCharactersPageUseCase(repository: repositoryMock)

    // When
    let result = try await sut.execute(page: 1)

    // Then
    #expect(result.characters.count == 2)
}
```

## Test Doubles

The project uses **Mocks** to isolate units under test. Mocks are located in:

| Location | Scope | Purpose |
|----------|-------|---------|
| `Libraries/Core/Mocks/` | Public | Shared mocks for Core protocols |
| `Libraries/Networking/Mocks/` | Public | Shared mocks for Networking protocols |
| `*/Tests/Shared/Mocks/` | Internal | Module-specific test mocks |

### Example Mock

```swift
nonisolated final class CharactersPageRepositoryMock: CharactersPageRepositoryContract, @unchecked Sendable {
    var charactersResult: Result<CharactersPage, CharactersPageError> = .failure(.loadFailed)

    @concurrent func getCharactersPage(page: Int, cachePolicy: CachePolicy) async throws(CharactersPageError) -> CharactersPage {
        try charactersResult.get()
    }

    @concurrent func searchCharactersPage(page: Int, filter: CharacterFilter) async throws(CharactersPageError) -> CharactersPage {
        try charactersResult.get()
    }
}
```

### Test Data

| Location | Purpose |
|----------|---------|
| `*/Tests/Shared/Stubs/` | Domain model test data (`.stub()` extensions) |
| `*/Tests/Shared/Fixtures/` | JSON files for DTO testing |

## UI Tests

UI tests use [SwiftMockServer](https://github.com/vjr2005/SwiftMockServer) to run a local HTTP mock server. The `.uiTest` trait manages the server lifecycle for each test, and `UITestContext.launch()` passes the base URL to the app via the `API_BASE_URL` environment variable.

### Scenarios

Mock server configurations are extracted into reusable methods on `UITestContext`:

| Type | Purpose | Example |
|------|---------|---------|
| **Initial** | Configure all routes before `launch()` | `givenCharacterListSucceeds()` |
| **Recovery** | Override specific routes mid-test for retry flows | `givenCharacterDetailRecovers()` |

Scenarios live in `App/Tests/Shared/Scenarios/UITestContext+Scenarios.swift`. See the `/ui-tests` skill for the full list and implementation details.

### Robot Pattern

Each screen has a Robot struct that encapsulates UI interactions and verifications:

```swift
@Test("Tapping a character opens its detail")
func navigationFlow() async throws {
    // Given
    await context.givenCharacterListSucceeds()

    // When
    try context.launch()

    // Then
    try context.characterList { robot in
        try robot.verifyIsVisible()
        try robot.tapCharacter(identifier: 1)
    }
}
```

See the `/ui-tests` skill for Robot implementation details.

## Test Parallelization

The project uses a **three-level parallelization strategy** to optimize test execution:

| Level | Mechanism | Status | Impact |
|-------|-----------|--------|--------|
| **Intra-target** | Swift Testing runs tests in parallel within each target | Active (`.swiftTestingOnly`) | Moderate — free parallelism within each target |
| **Inter-target** | Xcode clones simulators and distributes targets | Disabled | Negative at current volume (see benchmark below) |
| **CI-level** | Unit+snapshot and UI tests run in parallel GitHub Actions jobs | Active | **High** — total CI time = `max(unit+snapshot, UI)` instead of `sum()` |

### Intra-target Parallelism

Swift Testing runs tests in parallel within each target by default, for both unit and snapshot tests. Only the UI tests run serially.

To support safe parallel execution:
- **`HTTPClientTests`** uses unique hosts per test (e.g., `test-builds-url.example.com`) to prevent `URLProtocolMock` handler collisions.
- **`CachedImageLoaderTests`** uses unique hosts per test — no `.serialized` trait needed.
- **`CharacterListViewModelTests`** accepts an injectable `debounceInterval` (set to `.zero` in tests) to eliminate timing sensitivity.

### Inter-target Benchmark

A benchmark study found inter-target parallelization (simulator cloning) is **~49% slower** for the current test volume:

| Test Type | Serial | Parallel | Change |
|-----------|--------|----------|--------|
| Unit + Snapshot | 0:36 | 0:56 | +55.6% slower |
| UI Tests | 2:17 | 3:21 | +46.7% slower |
| **Total** | **2:53** | **4:17** | **+48.6% slower** |

> Measured on iPhone 17 Pro simulator, Tuist 4.129.0 (February 2026).

**Why inter-target parallelization is slower:**

- **Unit + Snapshot Tests:** 12 test targets (at measurement time; there are 14 now) compete for CPU/GPU when running concurrently on a cloned simulator. Simulator cloning overhead, cold caches, and rendering contention nearly double the time.
- **UI Tests:** Xcode distributes by class, using 4 clones. Booting each clone (~15s) costs more than it saves with only 5 tests.

### When to Re-evaluate Inter-target

- When unit/snapshot test execution exceeds **60-90s of real test time**
- When UI tests exceed **15-20 classes** to amortize simulator boot overhead
- When migrating to CI with more powerful runners (more CPU = less relative overhead)

## Troubleshooting

### Build and Test Failures

Fix the cause, never the symptom. A change is not done until the build has no errors or warnings and every test passes.

**Compilation errors and warnings**

1. Read the full diagnostic (file, line, message and notes). While developing, `XcodeRefreshCodeIssuesInFile` (Xcode MCP) returns a file's diagnostics without a full build; otherwise run `xcodebuild` and read the first error, since later ones are often consequences of it.
2. Fix the root cause. Warnings count as failures: do not leave them, and do not add `// swiftlint:disable` to production code (see [StyleGuide](StyleGuide.md)).
3. Rebuild. If a link error mentions a type from another module after switching module strategy, the DerivedData is stale: run `xcodebuild clean` (see [Scripts](Scripts.md#module-strategy-spm)).

**Failing tests**

1. Find the failing tests. Test output is long, so save it and filter it:

   ```bash
   xcodebuild test -workspace Challenge.xcworkspace -scheme "Challenge (Dev)" \
     -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=27.2' 2>&1 | tee /tmp/tests.txt
   grep -E "✘|TEST (SUCCEEDED|FAILED)" /tmp/tests.txt
   ```

   With the Xcode MCP, `RunSomeTests` returns the state and `errorMessages` of each test, plus the path to the console log and the `.xcresult`.
2. Decide what is wrong before changing anything:
   - The production code is wrong: fix the code.
   - The test describes behavior that changed on purpose: update the test and say why.
   - The test exercised code that was removed: delete the test.
   - A mock lacks a method that was added or removed: update the mock.
3. Never skip or disable a test, loosen an assertion or add a delay to make it pass. For timing issues, wait on the work itself (for example `await sut.searchTask?.value`) instead of `Task.sleep`.
4. Re-run until everything passes. Before a commit or PR, run the full module tests with `xcodebuild` (same as CI).

To reproduce a test that only fails intermittently or only on CI, use the *Run Single Test* workflow (see [CI](CI.md#run-single-test)).

**Run on the right simulator**

Snapshots are recorded on **iPhone 17 Pro** with the language set to **English**. Another device, OS version or language makes every snapshot fail. The Xcode MCP runs tests on Xcode's *active* run destination, so call `XcodeSwitchRunDestination` with `iPhone 17 Pro (27.2)` before running tests.

**Snapshot mismatches**

A mismatch (`Snapshot does not match reference`) is either a regression or a legitimate rendering change, for example after a new iOS or Xcode version. Do not re-record until you know which.

1. Compare the reference (`__Snapshots__/.../name.1.png`, committed) with the new image. The failure message prints both paths, but the new image lives in the simulator's temporary directory and disappears soon, so copy it right away.
2. If the difference is a visible change (layout, text, color, a missing element), it is a regression: fix the code and keep the reference.
3. If both images look identical and the difference is only sub-pixel rendering from a new runtime, re-record:

   ```bash
   # Keep the old references outside the repo so you can compare them
   cp -R Tests/Snapshots/Presentation/{Name}/__Snapshots__ /tmp/old-snapshots
   rm -rf Tests/Snapshots/Presentation/{Name}/__Snapshots__
   # Run the suite twice: the first run records the references and fails (expected), the second verifies
   ```

4. Look at the old and new image of every re-recorded file, and review the PNGs in `git diff`. Only commit references you have checked. Re-record only the suites that fail: unchanged references must not change.

The first run with a clean DerivedData also records and fails, so re-run it before investigating.

### Corrupted Simulator State

If UI tests fail with `Simulator device failed to launch` or `LaunchServicesDataMismatch` errors, the simulator data is likely corrupted. This typically manifests as apps crashing immediately after launch or tests timing out unexpectedly.

Run the reset script and restart Xcode:

```bash
./Scripts/reset-simulators.sh
```

See [Scripts](Scripts.md#reset-simulators-script) for details.

### CI Flaky Failures (Background Assertion Timeout)

If UI tests fail on CI with `Timed out while acquiring background assertion` or `Test crashed with signal trap`, this is a transient simulator issue caused by resource pressure on CI runners.

The CI workflow uses a **two-layer strategy** to handle this:

1. **SpringBoard polling** — The setup action polls the simulator until SpringBoard (the process that manages app launching) is running, confirming the simulator is ready. This catches most boot timing issues.
2. **Test retry** — UI tests use `-retry-tests-on-failure` with `-test-repetition-relaunch-enabled YES`. If a test still crashes, xcodebuild relaunches the app and retries, up to three attempts in total.

No local action is needed. If both layers fail and the test still crashes after retry, re-run the CI workflow. See [CI Documentation — Simulator readiness](CI.md#design-decisions) for implementation details.

## Coverage

Line coverage is close to 100% in every module (99.9% overall at the time of writing). The Quality Gate posts the per-module report on every PR.

<img src="screenshots/coverage.png" width="100%">

### Coverage Policy

- All production code must be tested
- Only source targets are measured (mocks and test helpers are excluded)
- CI enforces a minimum of 80% total line coverage (the Quality Gate fails below it); Use Cases require 100% (see the `/testing` skill)
