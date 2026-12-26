---
name: ui-tests
description: UI tests with Robot pattern. Use when creating UI tests, implementing Robot classes, or adding accessibility identifiers.
---

# Skill: UI Tests

Guide for creating UI tests using Swift Testing and XCUIAutomation with the Robot pattern. Requires Xcode 27.3.

## References

- **Robot implementations** (UITestContext, UITestTrait, robot examples): See [references/robots.md](references/robots.md)
- **Scenarios & SwiftMockServer** (mock server, scenario patterns): See [references/scenarios.md](references/scenarios.md)

---

## File Structure

```
App/Tests/UI/
├── HomeUITests.swift                    # Home screen flow (launch from home)
├── CharacterListUITests.swift           # Character list (deep link)
├── CharacterDetailUITests.swift         # Character detail (deep link)
├── CharacterEpisodesUITests.swift       # Character episodes (deep link)
└── NotFoundUITests.swift                # Invalid deep link → not found screen

App/Tests/Shared/
├── Robots/
│   ├── HomeRobot.swift
│   ├── AboutRobot.swift
│   ├── NotFoundRobot.swift
│   ├── CharacterListRobot.swift
│   ├── CharacterDetailRobot.swift
│   ├── CharacterFilterRobot.swift
│   └── CharacterEpisodesRobot.swift
├── Scenarios/
│   └── UITestContext+Scenarios.swift
└── Support/
    ├── UITestContext.swift              # Mock server, app and launch
    ├── UITestContext+Robots.swift       # Robot DSL
    ├── UITestTrait.swift                # `.uiTest`: per-test setup and teardown
    ├── NetworkLog.swift                 # Log attached when a test fails
    └── Require.swift                    # Assertion used by robots
```

---

## Robot Pattern Rules

| Rule | Description |
|------|-------------|
| Suite with `.uiTest` | `UITestTrait` manages the mock server and the app for each test |
| `context` from `UITestContext.current` | Read it in the suite's `init` with `try #require` |
| `@Test("description")` | Description is mandatory |
| No explicit `@MainActor` | Main actor is the default isolation |
| Actions section | Methods that perform UI interactions (tap, swipe, type) |
| Verifications section | Methods that assert UI state |
| `@discardableResult` | All robot methods return `Self` for chaining |
| `#filePath` and `line` | Pass through for accurate test failure locations |
| `try require(...)` | Stops the test on the first failure |
| Private AccessibilityIdentifier | Each Robot has its own copy of identifiers |
| `.firstMatch` | Use when multiple elements may match an identifier |

---

## Test Patterns

### Flow Tests — navigate through the app from home

Use `launch()` and navigate through the app via robots. Best for multi-screen flows starting from home. One comprehensive test per flow.

```swift
@Suite(.uiTest, .timeLimit(.minutes(5)))
struct HomeUITests {
    private let context: UITestContext

    init() throws {
        context = try #require(UITestContext.current)
    }

    @Test("Home opens About and the character list, and returns after each one")
    func homeFlowAboutSheetCharacterListAndBack() async throws {
        // Given
        await context.givenCharacterListSucceeds()

        // When
        try context.launch()

        // Then
        try context.home { robot in
            try robot.verifyIsVisible()
            try robot.tapInfoButton()
        }

        try context.about { robot in
            try robot.verifyIsVisible()
            try robot.swipeUp()
            try robot.verifyCreditsExist()
            try robot.tapClose()
        }

        try context.home { robot in
            try robot.verifyIsVisible()
            try robot.tapCharacterButton()
        }

        try context.characterList { robot in
            try robot.verifyIsVisible()
            try robot.tapBack()
        }

        try context.home { robot in
            try robot.verifyIsVisible()
        }
    }
}
```

### Screen Tests — deep link directly to a screen

Use `launch(deepLink: url)` to navigate directly to a specific screen. Best for comprehensive single-screen tests covering error/retry, main interactions, and navigation. One suite per screen with a single comprehensive test. Use `// swiftlint:disable:next function_body_length` for long tests.

```swift
@Suite(.uiTest, .timeLimit(.minutes(5)))
struct CharacterDetailUITests {
    private let context: UITestContext

    init() throws {
        context = try #require(UITestContext.current)
    }

    @Test("Character detail recovers from an error, refreshes and opens the episodes")
    func characterDetailErrorRetryRefreshEpisodesAndBack() async throws {
        // Given — all requests fail
        await context.givenAllRequestsFail()

        let url = try #require(URL(string: "challenge://character/detail/1"))

        // When — launch with deep link
        try context.launch(deepLink: url)

        // Then — error screen
        try context.characterDetail { robot in
            try robot.verifyErrorIsVisible()
        }

        // Recovery — configure responses
        await context.givenCharacterDetailSucceeds()

        // Retry — content loads
        try context.characterDetail { robot in
            try robot.tapRetry()
            try robot.verifyIsVisible()
            try robot.pullToRefresh()
            try robot.verifyIsVisible()
        }

        // Navigate forward and back
        await context.givenCharacterEpisodesRecovers()

        try context.characterDetail { robot in
            try robot.tapEpisodes()
        }

        try context.characterEpisodes { robot in
            try robot.verifyIsVisible()
            try robot.tapBack()
        }

        try context.characterDetail { robot in
            try robot.verifyIsVisible()
        }
    }
}
```

### Runtime Deep Link Tests — `launch()` + `app.open(url)`

Use `launch()` then `app.open(url)` when testing deep links that the app handles at **runtime** (not at launch). This is required for invalid/unknown routes because `DEEP_LINK_URL` env var only resolves known routes at launch time.

```swift
@Suite(.uiTest, .timeLimit(.minutes(5)))
struct NotFoundUITests {
    private let context: UITestContext

    init() throws {
        context = try #require(UITestContext.current)
    }

    @Test("Invalid deep link shows the not found screen and goes back")
    func notFoundScreenAndGoBack() async throws {
        // Given — all requests return 404
        await context.givenAllRequestsReturnNotFound()

        try context.launch()
        let url = try #require(URL(string: "challenge://invalid/route"))

        // Verify home is visible
        try context.home { robot in
            try robot.verifyIsVisible()
        }

        // When — open invalid deep link
        context.app.open(url)

        // Then — not found screen is visible
        try context.notFound { robot in
            try robot.verifyIsVisible()
            try robot.tapGoBack()
        }

        // Verify home is visible after going back
        try context.home { robot in
            try robot.verifyIsVisible()
        }
    }
}
```

### Deep Link URLs

| Screen | URL |
|--------|-----|
| Character List | `challenge://character/list` |
| Character Detail | `challenge://character/detail/{id}` |
| Character Episodes | `challenge://episode/character/{id}` |

### Screen Test Flow Pattern

Each screen test follows the same structure:

1. **Error** — `givenAllRequestsFail()` + `launch(deepLink: url)` → verify error
2. **Recovery** — register success scenario mid-test (replaces catch-all)
3. **Retry** — tap retry → verify content loads
4. **Interactions** — pull-to-refresh, pagination, filters, etc.
5. **Navigation** — navigate to related screen → verify → tap back → verify return

---

## Accessibility Identifiers in Views

### Rules

- **Private to each View** — defined as a private enum at the bottom of the View file
- **Naming convention** — `{screenName}.{elementType}` (e.g., `home.characterButton`)
- **Dynamic identifiers** — use static functions for elements with IDs (e.g., `row(id:)`)
- **DS propagation** — pass `accessibilityIdentifier:` to DS components for child propagation

### Propagated Identifiers

When using `accessibilityIdentifier: "characterList.row.1"` on `DSCardInfoRow`:
- Container: `characterList.row.1`
- Image (via `DSAsyncImage` + SwiftUI modifier): `characterList.row.1.image`
- Title text: `characterList.row.1.title`
- `DSStatusIndicator`: `characterList.row.1.status`

---

## Build & Verify

Run a specific test class:

```bash
xcodebuild test \
  -workspace Challenge.xcworkspace \
  -scheme ChallengeUITests \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=27.2' \
  -only-testing:ChallengeUITests/CharacterDetailUITests
```

Run all UI tests:

```bash
xcodebuild test \
  -workspace Challenge.xcworkspace \
  -scheme ChallengeUITests \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=27.2' 2>&1 | tee /tmp/ui-tests.txt | tail -30
```

---

## Checklist

### Robot Implementation

- [ ] Create Robot struct with `let app: XCUIApplication`
- [ ] Add Actions extension with `@discardableResult` methods
- [ ] Add Verifications extension with `@discardableResult` methods
- [ ] Add private `AccessibilityIdentifier` enum
- [ ] Pass `#filePath` and `line` for accurate failure locations
- [ ] Use `.firstMatch` for dynamic elements
- [ ] Add robot DSL method in `UITestContext+Robots.swift`

### UI Test

- [ ] Annotate the suite with `@Suite(.uiTest, .timeLimit(.minutes(5)))`
- [ ] Read `context` from `UITestContext.current` in `init`
- [ ] Add `@Test("description")` to each test
- [ ] Use scenario methods from `UITestContext+Scenarios` (or create new ones)
- [ ] Follow `// Given` / `// When` / `// Then` structure
- [ ] Choose test pattern: `launch()` for flow tests, `launch(deepLink: url)` for screen tests
- [ ] Use Robot DSL methods (`home`, `characterList`, etc.)
- [ ] Chain robot actions fluently
- [ ] Verify navigation with `verifyIsVisible()`
- [ ] For retry flows: register recovery scenarios mid-test after verifying error state
- [ ] End screen tests with back navigation to verify return

### View Accessibility

- [ ] Add private `AccessibilityIdentifier` enum to View
- [ ] Use format `{screenName}.{elementType}` for identifiers
- [ ] Apply `.accessibilityIdentifier()` to standard SwiftUI elements
- [ ] Pass `accessibilityIdentifier:` parameter to DS components for propagation
- [ ] Use static functions for dynamic identifiers (e.g., `row(id:)`)
