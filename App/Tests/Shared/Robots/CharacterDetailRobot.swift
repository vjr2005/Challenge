import XCUIAutomation

struct CharacterDetailRobot {
	let app: XCUIApplication
}

// MARK: - Actions

extension CharacterDetailRobot {
	@discardableResult
	func tapBack(file: StaticString = #filePath, line: UInt = #line) throws -> Self {
		let backButton = app.navigationBars.buttons.element(boundBy: 0)
		try require(backButton.waitForExistence(timeout: 5), file: file, line: line)
		backButton.tap()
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

	@discardableResult
	func tapRetry(file: StaticString = #filePath, line: UInt = #line) throws -> Self {
		let retryButton = app.buttons[AccessibilityIdentifier.retryButton]
		try require(retryButton.waitForExistence(timeout: 5), file: file, line: line)
		retryButton.tap()
		return self
	}

	@discardableResult
	func tapEpisodes(file: StaticString = #filePath, line: UInt = #line) throws -> Self {
		let episodesButton = app.buttons[AccessibilityIdentifier.episodesButton]
		try require(episodesButton.waitForExistence(timeout: 5), file: file, line: line)
		episodesButton.tap()
		return self
	}
}

// MARK: - Verifications

extension CharacterDetailRobot {
	@discardableResult
	func verifyIsVisible(file: StaticString = #filePath, line: UInt = #line) throws -> Self {
		let view = app.descendants(matching: .any)[AccessibilityIdentifier.name]
		try require(view.waitForExistence(timeout: 5), file: file, line: line)
		return self
	}

	@discardableResult
	func verifyErrorIsVisible(file: StaticString = #filePath, line: UInt = #line) throws -> Self {
		let errorTitle = app.descendants(matching: .any)[AccessibilityIdentifier.errorTitle]
		try require(errorTitle.waitForExistence(timeout: 5), file: file, line: line)
		return self
	}
}

// MARK: - AccessibilityIdentifiers

private enum AccessibilityIdentifier {
	static let scrollView = "characterDetail.scrollView"
	static let name = "characterDetail.name"
	static let episodesButton = "characterDetail.episodesButton"
	static let errorTitle = "characterDetail.errorView.title"
	static let retryButton = "characterDetail.errorView.button"
}
