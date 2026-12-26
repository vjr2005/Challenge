import XCUIAutomation

struct AboutRobot {
	let app: XCUIApplication
}

// MARK: - Actions

extension AboutRobot {
	@discardableResult
	func tapClose(file: StaticString = #filePath, line: UInt = #line) throws -> Self {
		let button = app.buttons[AccessibilityIdentifier.closeButton]
		try require(button.waitForExistence(timeout: 5), file: file, line: line)
		button.tap()
		return self
	}

	@discardableResult
	func swipeUp(file: StaticString = #filePath, line: UInt = #line) throws -> Self {
		let scrollView = app.scrollViews[AccessibilityIdentifier.scrollView]
		try require(scrollView.waitForExistence(timeout: 5), file: file, line: line)
		scrollView.swipeUp()
		return self
	}
}

// MARK: - Verifications

extension AboutRobot {
	@discardableResult
	func verifyIsVisible(file: StaticString = #filePath, line: UInt = #line) throws -> Self {
		let element = app.staticTexts[AccessibilityIdentifier.appName]
		try require(element.waitForExistence(timeout: 5), file: file, line: line)
		return self
	}

	@discardableResult
	func verifyCreditsExist(file: StaticString = #filePath, line: UInt = #line) throws -> Self {
		let element = app.staticTexts[AccessibilityIdentifier.developerLabel]
		try require(element.waitForExistence(timeout: 5), file: file, line: line)
		return self
	}
}

// MARK: - AccessibilityIdentifiers

private enum AccessibilityIdentifier {
	static let scrollView = "about.scrollView"
	static let closeButton = "about.close.button"
	static let appName = "about.appName"
	static let developerLabel = "about.developer.label"
}
