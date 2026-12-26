import XCUIAutomation

struct CharacterListRobot {
	let app: XCUIApplication
}

// MARK: - Actions

extension CharacterListRobot {
	@discardableResult
	func tapCharacter(identifier: Int, file: StaticString = #filePath, line: UInt = #line) throws -> Self {
		let accessibilityIdentifier = AccessibilityIdentifier.row(identifier: identifier)
		let row = app.descendants(matching: .any)[accessibilityIdentifier].firstMatch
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
	func tapSearchField(file: StaticString = #filePath, line: UInt = #line) throws -> Self {
		let searchField = app.searchFields.firstMatch
		try require(searchField.waitForExistence(timeout: 5), file: file, line: line)
		searchField.tap()
		return self
	}

	@discardableResult
	func typeSearch(text: String, file: StaticString = #filePath, line: UInt = #line) throws -> Self {
		let searchField = app.searchFields.firstMatch
		try require(searchField.waitForExistence(timeout: 5), file: file, line: line)
		searchField.tap()
		searchField.typeText(text)
		return self
	}

	@discardableResult
	func clearSearch(file: StaticString = #filePath, line: UInt = #line) throws -> Self {
		let searchField = app.searchFields.firstMatch
		try require(searchField.waitForExistence(timeout: 5), file: file, line: line)
		searchField.tap()
		searchField.buttons["Clear text"].tap()
		return self
	}

	@discardableResult
	func cancelSearch(file: StaticString = #filePath, line: UInt = #line) throws -> Self {
		let closeButton = app.buttons["close"]
		try require(closeButton.waitForExistence(timeout: 5), file: file, line: line)
		closeButton.tap()
		return self
	}

	@discardableResult
	func tapLoadMore(file: StaticString = #filePath, line: UInt = #line) throws -> Self {
		let button = app.buttons[AccessibilityIdentifier.loadMoreButton]
		try require(button.waitForExistence(timeout: 10), file: file, line: line)
		button.tap()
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
	func tapFilterButton(file: StaticString = #filePath, line: UInt = #line) throws -> Self {
		let button = app.buttons[AccessibilityIdentifier.filterButton]
		try require(button.waitForExistence(timeout: 5), file: file, line: line)
		button.tap()
		return self
	}

	@discardableResult
	func tapRecentSearch(query: String, file: StaticString = #filePath, line: UInt = #line) throws -> Self {
		let identifier = AccessibilityIdentifier.recentSearch(query: query)
		let suggestion = app.buttons[identifier].firstMatch
		try require(suggestion.waitForExistence(timeout: 5), file: file, line: line)
		suggestion.tap()
		return self
	}

	@discardableResult
	func deleteRecentSearch(query: String, file: StaticString = #filePath, line: UInt = #line) throws -> Self {
		let identifier = AccessibilityIdentifier.recentSearch(query: query)
		let suggestion = app.buttons[identifier].firstMatch
		try require(suggestion.waitForExistence(timeout: 5), file: file, line: line)
		suggestion.swipeLeft()
		let deleteButton = app.buttons["Delete"].firstMatch
		try require(deleteButton.waitForExistence(timeout: 5), file: file, line: line)
		deleteButton.tap()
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
	func verifyCharacterExists(identifier: Int, file: StaticString = #filePath, line: UInt = #line) throws -> Self {
		let scrollView = app.scrollViews[AccessibilityIdentifier.scrollView]
		let accessibilityIdentifier = AccessibilityIdentifier.row(identifier: identifier)
		let row = app.descendants(matching: .any)[accessibilityIdentifier].firstMatch
		try require(row.waitForExistence(timeout: 10), file: file, line: line)
		// Scroll to make the row visible if needed
		var attempts = 0
		while !row.isHittable && attempts < 10 {
			scrollView.swipeUp()
			attempts += 1
		}
		try require(row.isHittable, "Character row \(identifier) should be visible", file: file, line: line)
		return self
	}

	@discardableResult
	func verifyCharacterDoesNotExist(identifier: Int, file: StaticString = #filePath, line: UInt = #line) throws -> Self {
		let accessibilityIdentifier = AccessibilityIdentifier.row(identifier: identifier)
		let row = app.descendants(matching: .any)[accessibilityIdentifier].firstMatch
		try require(!row.waitForExistence(timeout: 2), "Character row \(identifier) should not exist", file: file, line: line)
		return self
	}

	@discardableResult
	func verifyEmptySearchStateIsVisible(file: StaticString = #filePath, line: UInt = #line) throws -> Self {
		let emptySearchState = app.descendants(matching: .any)[AccessibilityIdentifier.emptySearchStateTitle]
		try require(emptySearchState.waitForExistence(timeout: 5), file: file, line: line)
		return self
	}

	@discardableResult
	func verifyErrorIsVisible(file: StaticString = #filePath, line: UInt = #line) throws -> Self {
		let errorTitle = app.descendants(matching: .any)[AccessibilityIdentifier.errorTitle]
		try require(errorTitle.waitForExistence(timeout: 5), file: file, line: line)
		return self
	}

	@discardableResult
	func verifyRecentSearchExists(
		query: String,
		file: StaticString = #filePath,
		line: UInt = #line
	) throws -> Self {
		let identifier = AccessibilityIdentifier.recentSearch(query: query)
		let suggestion = app.buttons[identifier].firstMatch
		try require(
			suggestion.waitForExistence(timeout: 5),
			"Recent search '\(query)' should exist",
			file: file,
			line: line
		)
		return self
	}

	@discardableResult
	func verifyRecentSearchDoesNotExist(
		query: String,
		file: StaticString = #filePath,
		line: UInt = #line
	) throws -> Self {
		let identifier = AccessibilityIdentifier.recentSearch(query: query)
		let suggestion = app.buttons[identifier].firstMatch
		try require(
			!suggestion.waitForExistence(timeout: 2),
			"Recent search '\(query)' should not exist",
			file: file,
			line: line
		)
		return self
	}
}

// MARK: - AccessibilityIdentifiers

private enum AccessibilityIdentifier {
	static let scrollView = "characterList.scrollView"
	static let loadMoreButton = "characterList.loadMore.button"
	static let emptySearchStateTitle = "characterList.emptySearchState.title"
	static let errorTitle = "characterList.errorView.title"
	static let retryButton = "characterList.errorView.button"
	static let filterButton = "characterList.filter.button"

	static func row(identifier: Int) -> String {
		"characterList.row.\(identifier)"
	}

	static func recentSearch(query: String) -> String {
		"characterList.recentSearch.\(query)"
	}
}
