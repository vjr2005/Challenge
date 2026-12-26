# Scenarios & SwiftMockServer

## SwiftMockServer

UI tests use [SwiftMockServer](https://github.com/vjr2005/SwiftMockServer) to intercept HTTP requests with a local mock server. `UITestTrait` manages the server lifecycle automatically:

- **Before each test**: Creates a `MockServer` instance and a `UITestContext` with its `serverBaseURL`
- **`launch()`** / **`launch(deepLink:)`**: Passes `serverBaseURL` via `API_BASE_URL` environment variable (and optionally `DEEP_LINK_URL`), waits for the app to reach foreground state
- **After each test**: Attaches the network log on failure, terminates the app and stops the server

### Route Registration

SwiftMockServer provides three registration methods:

| Method | Purpose |
|--------|---------|
| `registerCatchAll { request in }` | Handles all unmatched requests (initial and recovery scenarios) |
| `register(.GET, "/path") { request in }` | Exact path match (targeted overrides) |
| `registerPrefix(.GET, "/path/") { request in }` | Prefix path match (targeted overrides) |

Specific routes (`register`/`registerPrefix`) take priority over `registerCatchAll`. A new `registerCatchAll` replaces the previous one entirely.

### Response Types

```swift
.json(data)                    // JSON response (200)
.image(data)                   // Image response (200)
.status(.notFound)             // Status code only (404)
.status(.internalServerError)  // Status code only (500)
```

---

## Scenario Patterns

Mock server configurations are extracted into reusable methods on `UITestContext` in `App/Tests/Shared/Scenarios/UITestContext+Scenarios.swift`.

### Initial Scenarios (before `launch()`)

Use `registerCatchAll` to configure all routes for the test:

| Method | Description |
|--------|-------------|
| `givenCharacterListSucceeds()` | Avatars + character list |
| `givenCharacterListWithPaginationAndEmptySearchSucceeds()` | Avatars + list + page 2 + empty when `name` param present |
| `givenCharacterDetailSucceeds()` | Avatars + detail (no list) |
| `givenAllRequestsFail()` | All requests return 500 |
| `givenAllRequestsReturnNotFound()` | All requests return 404 |

### Recovery Scenarios (mid-test, after initial failure)

Two approaches for recovery:

1. **Targeted overrides** — `register`/`registerPrefix` add routes that take priority over the existing catch-all:

| Method | Description |
|--------|-------------|
| `givenCharacterDetailRecovers()` | Registers detail prefix route |

2. **Catch-all replacement** — `registerCatchAll` replaces the previous catch-all entirely. Any initial scenario can be called mid-test as recovery:

| Method | Description |
|--------|-------------|
| `givenCharacterListWithPaginationAndEmptySearchSucceeds()` | Replaces catch-all with pagination + empty search |
| `givenCharacterDetailSucceeds()` | Replaces catch-all with detail + avatars |
| `givenCharacterEpisodesRecovers()` | Replaces catch-all with detail + avatars + episodes (GraphQL) |

### Naming Convention

- **Prefix**: `given` (follows Given/When/Then pattern)
- **Success**: `given{Feature}Succeeds()` — happy path
- **Failure**: `given{Feature}Fails()` or `givenAllRequestsFail()` — error scenarios
- **Recovery**: `given{Feature}Recovers()` — mid-test overrides for retry flows
- **Signature**: `async`

---

## Scenario Implementation

### Initial Scenario (registerCatchAll)

```swift
func givenCharacterListSucceeds() async {
    let charactersData = Data.fixture("characters_response", baseURL: serverBaseURL)
    let imageData = Data.stubAvatarImage

    await serverMock.registerCatchAll { request in
        if request.path.contains("/avatar/") {
            return .image(imageData)
        }
        if request.path.contains("/character") {
            return .json(charactersData)
        }
        return .status(.notFound)
    }
}
```

### Recovery Scenario (targeted override)

```swift
func givenCharacterDetailRecovers() async {
    let characterData = Data.fixture("character", baseURL: serverBaseURL)

    await serverMock.registerPrefix(.GET, "/api/character/") { _ in .json(characterData) }
}
```

### Recovery Scenario (catch-all replacement)

```swift
func givenCharacterEpisodesRecovers() async {
    let characterData = Data.fixture("character", baseURL: serverBaseURL)
    let episodesData = Data.fixture("episodes_by_character_response", baseURL: serverBaseURL)
    let imageData = Data.stubAvatarImage

    await serverMock.registerCatchAll { request in
        if request.path.contains("/avatar/") {
            return .image(imageData)
        }
        if request.path.contains("/graphql") {
            return .json(episodesData)
        }
        if request.path.contains("/character/") {
            return .json(characterData)
        }
        return .status(.notFound)
    }
}
```

---

## UI Test Examples

### Flow Test — navigate from home

Simplified from `HomeUITests`:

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
            try robot.tapClose()
        }

        try context.home { robot in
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

### Screen Test — deep link with error/retry flow

Simplified from `CharacterEpisodesUITests`:

```swift
@Suite(.uiTest, .timeLimit(.minutes(5)))
struct CharacterEpisodesUITests {
    private let context: UITestContext

    init() throws {
        context = try #require(UITestContext.current)
    }

    @Test("Character episodes recovers from an error, refreshes and opens a character")
    func characterEpisodesErrorRetryRefreshCharacterDetailAndBack() async throws {
        // Given — all requests fail
        await context.givenAllRequestsFail()

        let url = try #require(URL(string: "challenge://episode/character/1"))

        // When — launch with deep link
        try context.launch(deepLink: url)

        // Then — error screen
        try context.characterEpisodes { robot in
            try robot.verifyErrorIsVisible()
        }

        // Recovery
        await context.givenCharacterEpisodesRecovers()

        // Retry — content loads
        try context.characterEpisodes { robot in
            try robot.tapRetry()
            try robot.verifyIsVisible()
            try robot.pullToRefresh()
            try robot.verifyIsVisible()

            // Navigate to character detail
            try robot.tapCharacter(identifier: 1)
        }

        try context.characterDetail { robot in
            try robot.verifyIsVisible()
            try robot.tapBack()
        }

        try context.characterEpisodes { robot in
            try robot.verifyIsVisible()
        }
    }
}
```
