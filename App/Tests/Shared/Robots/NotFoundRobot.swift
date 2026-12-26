import XCUIAutomation

struct NotFoundRobot {
	let app: XCUIApplication
}

// MARK: - Actions

extension NotFoundRobot {
	@discardableResult
	func tapGoBack(file: StaticString = #filePath, line: UInt = #line) throws -> Self {
		let button = app.buttons[AccessibilityIdentifier.goBackButton]
		try require(button.waitForExistence(timeout: 5), file: file, line: line)
		button.tap()
		return self
	}
}

// MARK: - Verifications

extension NotFoundRobot {
	@discardableResult
	func verifyIsVisible(file: StaticString = #filePath, line: UInt = #line) throws -> Self {
		let title = app.descendants(matching: .any)[AccessibilityIdentifier.title]
		try require(title.waitForExistence(timeout: 5), file: file, line: line)
		return self
	}
}

// MARK: - AccessibilityIdentifiers

private enum AccessibilityIdentifier {
	static let title = "system.notFound.container.title"
	static let goBackButton = "system.notFound.container.button"
}
