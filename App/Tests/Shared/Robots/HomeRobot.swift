import XCUIAutomation

struct HomeRobot {
	let app: XCUIApplication
}

// MARK: - Actions

extension HomeRobot {
	@discardableResult
	func tapCharacterButton(file: StaticString = #filePath, line: UInt = #line) throws -> Self {
		let button = app.buttons[AccessibilityIdentifier.characterButton]
		try require(button.waitForExistence(timeout: 5), file: file, line: line)
		button.tap()
		return self
	}

	@discardableResult
	func tapInfoButton(file: StaticString = #filePath, line: UInt = #line) throws -> Self {
		let button = app.buttons[AccessibilityIdentifier.infoButton]
		try require(button.waitForExistence(timeout: 5), file: file, line: line)
		button.tap()
		return self
	}
}

// MARK: - Verifications

extension HomeRobot {
	@discardableResult
	func verifyIsVisible(file: StaticString = #filePath, line: UInt = #line) throws -> Self {
		let button = app.buttons[AccessibilityIdentifier.characterButton]
		try require(button.waitForExistence(timeout: 5), file: file, line: line)
		return self
	}
}

// MARK: - AccessibilityIdentifiers

private enum AccessibilityIdentifier {
	static let characterButton = "home.characterButton"
	static let infoButton = "home.infoButton"
}
