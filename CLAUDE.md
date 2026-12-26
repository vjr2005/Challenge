# Project Guidelines

This document defines the coding standards, architecture patterns, and development practices for this iOS project. All code and documentation must be written in **English**.

## Target Configuration

- **Swift 6.4** with **complete strict concurrency**
- **iOS 17+**
- `SWIFT_APPROACHABLE_CONCURRENCY` = `YES`
- `SWIFT_DEFAULT_ACTOR_ISOLATION` = `MainActor`

> **Exception:** `ChallengeNetworking` overrides the default to `nonisolated` at the target level. See the Networking module README for details.

> **CRITICAL:** Never create git commits without explicit user permission. Always wait for the user to request a commit.
>
> **CRITICAL:** All generated code must compile without errors or warnings. Before writing code, carefully analyze for:
> - Unused variables, parameters, or imports
> - Missing protocol conformances
> - Type mismatches
> - Concurrency issues (Sendable, actor isolation)
> - **Never use force unwrap (`!`)** - use `guard let`, `if let`, or `try?` instead
>
> **Before generating Swift code**, always consult the `/concurrency` and `/style-guide` skills to ensure compliance with project standards. **After generating code**, use the `/testing` skill to create corresponding tests.
>
> **After writing code, always verify compilation.** While developing, prefer the Xcode MCP when Xcode is open and approved (`XcodeRefreshCodeIssuesInFile`, `BuildProject`, `RunSomeTests`; see *Xcode Agentic Tooling*), otherwise use `xcodebuild`. **Before any commit or PR, the full module tests via `xcodebuild` are mandatory** (same as CI): `xcodebuild test -workspace Challenge.xcworkspace -scheme "Challenge (Dev)" -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=27.2'`.
>
> **All code must pass SwiftLint validation.** It covers every module and CI runs it in strict mode. Suppress a rule only with a targeted `// swiftlint:disable:next` and only in tests, never in production code (see `docs/StyleGuide.md`).
>
> **Maximum test coverage is required.** When creating or modifying any component, all related changes must be fully tested.
>
> **Code coherence is mandatory.** The same logic must be used to solve the same problem throughout the project. When refactoring or adding new code, analyze the entire project to identify similar patterns and ensure consistency. Never implement the same solution in different ways.
>
> **Documentation coherence is mandatory.** After any logic or structural change, review all project documentation to detect inconsistencies and update it if needed. Documentation includes all `.md` files in the project (feature READMEs, module READMEs), this `CLAUDE.md` file, and all skills (`.claude/skills/`). If any inconsistency is found, ask the user whether to proceed with the documentation update before making changes.
>
> **All generated code must be as resilient as possible.** Anticipate and handle edge cases, invalid states, and unexpected inputs gracefully. Prefer safe defaults, defensive coding, and fail-safe behavior. Avoid assumptions about external data integrity — validate at system boundaries and degrade gracefully when conditions are not met.
>
> **All code must follow SOLID principles:**
> - **S**ingle Responsibility: Each class/struct should have only one reason to change
> - **O**pen/Closed: Open for extension, closed for modification
> - **L**iskov Substitution: Subtypes must be substitutable for their base types
> - **I**nterface Segregation: Prefer small, specific protocols over large, general ones
> - **D**ependency Inversion: Depend on abstractions (protocols), not concrete implementations

---

## Skills Reference

Use these skills for detailed implementation patterns:

| Skill | Description |
|-------|-------------|
| `/concurrency` | Swift 6 concurrency: async/await, actors, MainActor, Sendable |
| `/style-guide` | Code formatting, naming conventions, SwiftLint rules |
| `/testing` | Unit testing patterns, Given/When/Then, parameterized tests |
| `/ui-tests` | UI tests with Robot pattern |
| `/project-structure` | Directory organization, feature modules, extensions |
| `/resources` | Resources module: localization, String extensions |
| `/tuist` | Tuist configuration: xcframeworks, dependencies, Project.swift |
| `/datasource` | RemoteDataSource for APIs, MemoryDataSource for caching, DTOs |
| `/repository` | Repository pattern, DTO-to-Domain mapping, local-first caching |
| `/usecase` | UseCase pattern for business logic |
| `/viewmodel` | ViewModels with ViewState pattern |
| `/view` | SwiftUI Views, previews, accessibility identifiers |
| `/snapshot` | Snapshot tests with ChallengeSnapshotTestKit |
| `/navigator` | Navigation with Navigator pattern and Deep Links |
| `/dependency-injection` | Containers, feature entry points, dependency wiring |
| `/clean-code` | Dead code detection and removal using Periphery |
| `/design-system` | Atomic Design System: tokens, components, theming |
| `/feature` | Feature module scaffolding with Container and entry point |
| `/skill-creator` | Guide for creating new Claude Code skills |
| `/tuist-migration` | Tuist integration into existing Xcode projects with SPM local packages |

### Xcode Agentic Tooling

Xcode 27.3 ships an agent plugin for Claude Code (`xcode@claude-plugins-official`), enabled for the project in `.claude/settings.json`. It is generated by Xcode itself (`xcrun agent plugin path --plugin-format claude`), so **Xcode 27.3 must be installed locally**. It provides the `xcode` MCP server (`xcrun mcpbridge`), Apple's skills and a `PreToolUse` hook.

| Use | For |
|-----|-----|
| Xcode MCP (`BuildProject`, `XcodeRefreshCodeIssuesInFile`, `GetTestList`, `RunSomeTests`) | Fast iteration: build, live diagnostics and targeted test suites while writing code. Xcode must have the workspace open; call `XcodeOpenWorkspace` first to get its workspace identifier. The MCP uses Xcode's **active run destination**: switch it with `XcodeSwitchRunDestination` to `iPhone 17 Pro (27.2)` before running tests, or snapshot tests will fail |
| `xcodebuild test …OS=27.2` | Final verification and what CI runs. The plugin hook denies the **first** `xcodebuild` call of each session with a hint to prefer the MCP; this is expected, retry the command |
| Apple skills, namespaced `xcode-integration:` (`swiftui-specialist`, `swiftui-whats-new-27`, `modernize-tests`, `accessibility-*`, `localization`, `xctrace`, `device-interaction`) | Complement the project skills; the project skills and conventions in this file always take precedence |

---

## Architecture Overview

This project follows **MVVM + Clean Architecture** with feature-based modularization.

```
┌─────────────────────────────────────────────────────────────┐
│                    Presentation Layer                       │
│  ┌─────────────┐  ┌─────────────┐  ┌─────────────────────┐  │
│  │    View     │  │  ViewModel  │──│     Navigator       │  │
│  │  (SwiftUI)  │◄─┤ @Observable¹│  │ (NavigatorContract) │  │
│  └─────────────┘  │             │  └─────────────────────┘  │
│                   │             │  ┌─────────────────────┐  │
│                   │             │──│      Tracker        │  │
│                   └─────────────┘  │ (TrackerContract)   │  │
│                                    └─────────────────────┘  │
└─────────────────────────────────────────────────────────────┘
                            │
                            ▼
┌─────────────────────────────────────────────────────────────┐
│                      Domain Layer                           │
│  ┌─────────────────────┐  ┌─────────────────────────────┐   │
│  │      Use Case       │  │         Models              │   │
│  │  (Business Logic)   │  │    (Domain Models)          │   │
│  └─────────────────────┘  └─────────────────────────────┘   │
└─────────────────────────────────────────────────────────────┘
                            │
                            ▼
┌─────────────────────────────────────────────────────────────┐
│                       Data Layer                            │
│  ┌─────────────────────┐  ┌─────────────────────────────┐   │
│  │     Repository      │  │       Data Source           │   │
│  │  (Implementation)   │  │   (Remote/Memory)           │   │
│  └─────────────────────┘  └─────────────────────────────┘   │
└─────────────────────────────────────────────────────────────┘
```

¹ Only stateful ViewModels use `@Observable`; stateless ones are plain `final class`. See `/viewmodel` skill.

For detailed patterns, see skills: `/view`, `/viewmodel`, `/usecase`, `/repository`, `/datasource`

---

## Dependencies

### SPM Packages

| Package | Purpose |
|---------|---------|
| lottie-ios | Lottie animations (Airbnb) |
| swift-snapshot-testing | Snapshot testing (wrapped by `ChallengeSnapshotTestKit`) |
| SwiftMockServer | Mock HTTP server for UI tests |

### Tools (via mise)

| Tool | Purpose | Command |
|------|---------|---------|
| Tuist | Project generation | `mise x -- tuist` |
| SwiftLint | Code linting | `mise x -- swiftlint` |
| Periphery | Dead code detection | `mise x -- periphery scan` |

### Scripts

| Script | Purpose | Command |
|--------|---------|---------|
| `setup.sh` | Install Homebrew, mise and the project tools | `./Scripts/setup.sh` |
| `generate.sh` | Project generation (with optional `--clean`, `--focus`) | `./Scripts/generate.sh [--clean] [--focus <modules>]` |
| `reset-simulators.sh` | Deep simulator reset when corrupted data is suspected | `./Scripts/reset-simulators.sh` |
| `run-tests.sh` | Run unit, snapshot, and UI tests with merged xcresult | `./Scripts/run-tests.sh [--parallel] [--unit] [--ui]` |

> **Note:** After running `reset-simulators.sh`, restart Xcode before launching the app or running tests. See [Scripts](docs/Scripts.md) for details.

**Policy:** Prefer native implementations. No external dependencies unless strictly necessary.

---

## Testing Quick Reference

### Test Directory Structure

```
Module/Tests/
├── Unit/           → Unit tests (Swift Testing)
├── Snapshots/      → Snapshot tests (ChallengeSnapshotTestKit)
├── UI/             → UI tests (Swift Testing, App only)
└── Shared/         → Shared resources
    ├── Stubs/      → Domain model test data
    ├── Mocks/      → Internal test mocks
    ├── Fixtures/   → JSON files for DTOs
    ├── Extensions/ → Test helpers (Equatable, etc.)
    ├── Scenarios/  → Reusable SwiftMockServer configurations (UI tests)
    ├── Support/    → UI test context and trait (App only)
    └── Resources/  → Test images
```

### Testing Rules

| Rule | Description |
|------|-------------|
| **Test descriptions** | **All `@Test` must include a description: `@Test("Description")`** |
| SUT naming | Always name object under test as `sut` |
| Structure | Use `// Given`, `// When`, `// Then` comments |
| Assertions | Use `#expect`, `#require` for unwrapping |
| Comparison | Compare full objects, not individual properties |
| Mocks location | `Tests/Shared/Mocks/` (internal) or `Mocks/` (public) |
| Stubs location | `Tests/Shared/Stubs/` for Domain models and DTOs |
| Fixtures location | `Tests/Shared/Fixtures/` for JSON (Mapper and DataSource tests only) |
| Coverage scope | Only source targets (never mocks or external libraries) |
| Unit tests | Use Swift Testing (`@Test("description")`, `#expect`) |
| Snapshot tests | Import `ChallengeSnapshotTestKit` |
| UI tests | Use Swift Testing with `XCUIAutomation` (`@Suite(.uiTest)`, `XCUIApplication`) |
| **Previews** | All Views must have `#Preview` blocks (commented out with `/* */`) covering every visual state (`idle` is optional; the app-level containers in AppKit may omit them). Preview stubs wrapped in `#if DEBUG`. Code must compile and stay in sync with the View. |

| Simulator | Tests run on **iPhone 17 Pro** simulator. The simulator language must be set to **English** to prevent snapshot test failures. iOS 27 runtimes ship without iPhone 17 Pro: create it with `xcrun simctl create "iPhone 17 Pro" com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro com.apple.CoreSimulator.SimRuntime.iOS-27-2` and set English (`simctl spawn <udid> defaults write -g AppleLanguages -array en`). The runtime is **iOS 27.2** even though Xcode is 27.3: the CI image has no iOS 27.3 runtime and its iOS 27.0 runtime is broken (GitHub recommends 27.2); the snapshots are recorded on 27.3 and render the same on 27.2 (see [CI](docs/CI.md#design-decisions)) |

For details, see `/testing` skill. For compilation errors, failing tests and snapshot mismatches, follow [Build and Test Failures](docs/Testing.md#build-and-test-failures): fix the root cause, never skip or loosen a test, and re-record a snapshot only after confirming it is not a regression.

---

## Tuist

The project uses Tuist for project generation.

> **CRITICAL:** Before making any changes to `Project.swift` or `ProjectDescriptionHelpers/`, first consult the project graph with the Tuist CLI (`mise x -- tuist graph --format json --output-path <dir>`, which writes `<dir>/graph.json`) to understand the current structure and dependencies. Use `mise x -- tuist dump` to inspect the manifest as JSON. There is no local Tuist MCP server: `tuist mcp` was removed after Tuist 4.150 and the remote `tuist.dev/mcp` only exposes Tuist account data.

| File | Purpose |
|------|---------|
| `Project.swift` | Main project definition |
| `Tuist.swift` | Tuist configuration |
| `Tuist/ProjectDescriptionHelpers/` | Shared helpers |

For configuration details, see `/tuist` skill.
