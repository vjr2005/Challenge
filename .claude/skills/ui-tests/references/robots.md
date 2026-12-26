# Robots

## Test Support

The support types live in `App/Tests/Shared/Support/`.

| Type | Responsibility |
|------|----------------|
| `UITestTrait` (`.uiTest`) | Creates the `MockServer`, publishes the context, attaches the network log on failure, terminates the app and stops the server |
| `UITestContext` | `serverMock`, `serverBaseURL`, `app`, `launch(deepLink:)` and the robot DSL |
| `require(_:_:file:line:)` | Stops the test and reports the failure on the caller's line |

```swift
@Suite(.uiTest, .timeLimit(.minutes(5)))
struct HomeUITests {
    private let context: UITestContext

    init() throws {
        context = try #require(UITestContext.current)
    }
}
```

The trait terminates the app after each test. Launching over a running app made the next test fail intermittently.

---

## Robot Structure

All robots follow the same structure: plain struct with `let app`, Actions extension, Verifications extension, and private AccessibilityIdentifier enum.

```swift
import XCUIAutomation

struct CharacterListRobot {
    let app: XCUIApplication
}

// MARK: - Actions

extension CharacterListRobot {
    @discardableResult
    func tapCharacter(identifier: Int, file: StaticString = #filePath, line: UInt = #line) throws -> Self {
        let accessibilityId = AccessibilityIdentifier.row(identifier: identifier)
        let row = app.descendants(matching: .any)[accessibilityId].firstMatch
        try require(row.waitForExistence(timeout: 10), file: file, line: line)
        row.tap()
        return self
    }

    @discardableResult
    func tapBack(file: StaticString = #filePath, line: UInt = #line) throws -> Self {
        let backButton = app.navigationBars.buttons.element(boundBy: 0)
        try require(backButton.waitForExistence(timeout: 5), file: file, line: line)
        backButton.tap()
        return self
    }

    @discardableResult
    func tapRetry(file: StaticString = #filePath, line: UInt = #line) throws -> Self {
        let retryButton = app.buttons[AccessibilityIdentifier.retryButton]
        try require(retryButton.waitForExistence(timeout: 5), file: file, line: line)
        retryButton.tap()
        return self
    }

    @discardableResult
    func pullToRefresh(file: StaticString = #filePath, line: UInt = #line) throws -> Self {
        let scrollView = app.scrollViews[AccessibilityIdentifier.scrollView]
        try require(scrollView.waitForExistence(timeout: 5), file: file, line: line)
        let start = scrollView.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
        let end = scrollView.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9))
        start.press(forDuration: 0.1, thenDragTo: end)
        return self
    }
}

// MARK: - Verifications

extension CharacterListRobot {
    @discardableResult
    func verifyIsVisible(file: StaticString = #filePath, line: UInt = #line) throws -> Self {
        let scrollView = app.scrollViews[AccessibilityIdentifier.scrollView]
        try require(scrollView.waitForExistence(timeout: 5), file: file, line: line)
        return self
    }

    @discardableResult
    func verifyErrorIsVisible(file: StaticString = #filePath, line: UInt = #line) throws -> Self {
        let errorTitle = app.descendants(matching: .any)[AccessibilityIdentifier.errorTitle]
        try require(errorTitle.waitForExistence(timeout: 5), file: file, line: line)
        return self
    }

    @discardableResult
    func verifyCharacterExists(identifier: Int, file: StaticString = #filePath, line: UInt = #line) throws -> Self {
        let accessibilityId = AccessibilityIdentifier.row(identifier: identifier)
        let row = app.descendants(matching: .any)[accessibilityId].firstMatch
        try require(row.waitForExistence(timeout: 10), file: file, line: line)
        return self
    }

    @discardableResult
    func verifyCharacterDoesNotExist(identifier: Int, file: StaticString = #filePath, line: UInt = #line) throws -> Self {
        let accessibilityId = AccessibilityIdentifier.row(identifier: identifier)
        let row = app.descendants(matching: .any)[accessibilityId].firstMatch
        try require(!row.waitForExistence(timeout: 2), file: file, line: line)
        return self
    }
}

// MARK: - AccessibilityIdentifiers

private enum AccessibilityIdentifier {
    static let scrollView = "characterList.scrollView"
    static let errorTitle = "characterList.errorView.title"
    static let retryButton = "characterList.errorView.button"

    static func row(identifier: Int) -> String {
        "characterList.row.\(identifier)"
    }
}
```

---

## Common Actions

```swift
// Tap a button
let button = app.buttons[identifier]
button.tap()

// Tap a descendant element by identifier
let element = app.descendants(matching: .any)[identifier].firstMatch
element.tap()

// Type text in a text field
let textField = app.textFields[identifier]
textField.tap()
textField.typeText("Hello")

// Pull to refresh on a scroll view
let scrollView = app.scrollViews[identifier]
let start = scrollView.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
let end = scrollView.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9))
start.press(forDuration: 0.1, thenDragTo: end)

// Tap back button in navigation bar
let backButton = app.navigationBars.buttons.element(boundBy: 0)
backButton.tap()

// Wait for element
try require(element.waitForExistence(timeout: 10), file: file, line: line)

// Verify element does NOT exist (short timeout)
try require(!element.waitForExistence(timeout: 2), file: file, line: line)

// Verify button is disabled
try require(!button.isEnabled, file: file, line: line)

// Search field — tap, type, clear, cancel
let searchField = app.searchFields.firstMatch
searchField.tap()
searchField.typeText("query")
searchField.buttons["Clear text"].tap()  // clear text (stays active)
app.buttons["close"].tap()               // cancel search (lowercase "close")

// Swipe to delete (e.g., recent search suggestions)
let suggestion = app.buttons[identifier].firstMatch
suggestion.swipeLeft()
app.buttons["Delete"].firstMatch.tap()

// Scroll to make element visible
var attempts = 0
while !row.isHittable && attempts < 10 {
    scrollView.swipeUp()
    attempts += 1
}
```

---

## Accessibility Identifiers in Views

### Pattern with DS Components

```swift
struct CharacterListView: View {
    @State private var viewModel: CharacterListViewModel

    var body: some View {
        ScrollView {
            LazyVStack {
                ForEach(viewModel.characters) { character in
                    DSCardInfoRow(
                        imageURL: character.imageURL,
                        title: character.name,
                        status: DSStatus.from(character.status.rawValue),
                        accessibilityIdentifier: AccessibilityIdentifier.row(id: character.id)
                    )
                    .onTapGesture {
                        viewModel.didSelect(character)
                    }
                }
            }
        }
        .accessibilityIdentifier(AccessibilityIdentifier.scrollView)
    }
}

// MARK: - AccessibilityIdentifiers

private enum AccessibilityIdentifier {
    static let scrollView = "characterList.scrollView"
    static let loadMoreButton = "characterList.loadMoreButton"

    static func row(id: Int) -> String {
        "characterList.row.\(id)"
    }
}
```

### Propagated Identifiers

When using `accessibilityIdentifier: "characterList.row.1"` on `DSCardInfoRow`:
- Container: `characterList.row.1`
- Image (via `DSAsyncImage` + SwiftUI modifier): `characterList.row.1.image`
- Title text: `characterList.row.1.title`
- `DSStatusIndicator`: `characterList.row.1.status`
