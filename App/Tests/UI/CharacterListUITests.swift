import Foundation
import Testing

/// UI tests for the character list screen: error/retry, pagination, pull-to-refresh, and filters.
@Suite(.uiTest, .timeLimit(.minutes(5)))
struct CharacterListUITests {
	private let context: UITestContext

	init() throws {
		context = try #require(UITestContext.current)
	}

	@Test("Character list recovers from an error, paginates, searches, refreshes, filters and opens a detail")
	// swiftlint:disable:next function_body_length
	func characterListErrorRetryPaginationRefreshFiltersAndDetailNavigation() async throws {
		// Given — all requests fail
		await context.givenAllRequestsFail()

		let url = try #require(URL(string: "challenge://character/list"))

		// When — launch with deep link to character list
		try context.launch(deepLink: url)

		// Then — error screen is visible
		try context.characterList { robot in
			try robot.verifyErrorIsVisible()
		}

		// Recovery — configure pagination + empty search responses
		await context.givenCharacterListWithPaginationAndEmptySearchSucceeds()

		// Retry — list loads with page 1
		try context.characterList { robot in
			try robot.tapRetry()
			try robot.verifyIsVisible()
			try robot.verifyCharacterExists(identifier: 1)
			try robot.verifyCharacterDoesNotExist(identifier: 21)

			// Load more — page 2 appended
			try robot.tapLoadMore()
			try robot.verifyCharacterExists(identifier: 21)

			// Search for non-existent name — empty state
			try robot.typeSearch(text: "NonExistent")
			try robot.verifyEmptySearchStateIsVisible()

			// Cancel search — list reappears
			try robot.cancelSearch()
			try robot.verifyCharacterExists(identifier: 1)

			// Tap search field — recent searches appear
			try robot.tapSearchField()
			try robot.verifyRecentSearchExists(query: "NonExistent")

			// Tap recent search — empty results
			try robot.tapRecentSearch(query: "NonExistent")
			try robot.verifyEmptySearchStateIsVisible()

			// Clear search — recent searches reappear
			try robot.clearSearch()
			try robot.verifyRecentSearchExists(query: "NonExistent")

			// Delete recent search
			try robot.deleteRecentSearch(query: "NonExistent")
			try robot.verifyRecentSearchDoesNotExist(query: "NonExistent")

			// Cancel search — list reappears
			try robot.cancelSearch()
			try robot.verifyCharacterExists(identifier: 1)

			// Pull to refresh — back to page 1 only
			try robot.pullToRefresh()
			try robot.verifyCharacterExists(identifier: 1)
			try robot.verifyCharacterDoesNotExist(identifier: 21)

			// Open filter
			try robot.tapFilterButton()
		}

		// Filter — verify empty state
		try context.characterFilter { robot in
			try robot.verifyIsVisible()
			try robot.verifyResetIsDisabled()

			// Fill all filter fields
			try robot.tapStatusChip("Alive")
			try robot.tapGenderChip("Female")
			try robot.typeSpecies(text: "Human")
			try robot.typeType(text: "Genetic")

			// Reset — form cleared
			try robot.tapReset()
			try robot.verifyResetIsDisabled()

			// Close filter
			try robot.tapClose()
		}

		// Verify character list is visible after closing filter
		try context.characterList { robot in
			try robot.verifyIsVisible()

			// Reopen filter
			try robot.tapFilterButton()
		}

		// Filter — select, deselect, then apply
		try context.characterFilter { robot in
			try robot.verifyIsVisible()
			try robot.tapStatusChip("Alive")
			try robot.tapStatusChip("Alive")
			try robot.tapGenderChip("Male")
			try robot.tapApply()
		}

		// Verify character list is visible after applying filter
		// Register detail route so tapping a character loads correctly
		await context.givenCharacterDetailRecovers()

		try context.characterList { robot in
			try robot.verifyIsVisible()
			try robot.tapCharacter(identifier: 1)
		}

		try context.characterDetail { robot in
			try robot.verifyIsVisible()
			try robot.tapBack()
		}

		try context.characterList { robot in
			try robot.verifyIsVisible()
		}
	}
}
