import Foundation
import Testing

/// UI tests for the character detail screen: error/retry, pull-to-refresh, and episodes navigation.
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

		// When — launch with deep link to character detail
		try context.launch(deepLink: url)

		// Then — error screen is visible
		try context.characterDetail { robot in
			try robot.verifyErrorIsVisible()
		}

		// Recovery — configure detail and avatar responses
		await context.givenCharacterDetailSucceeds()

		// Retry — detail loads
		try context.characterDetail { robot in
			try robot.tapRetry()
			try robot.verifyIsVisible()

			// Pull to refresh — detail still visible
			try robot.pullToRefresh()
			try robot.verifyIsVisible()
		}

		// Configure episodes (GraphQL) for the next step
		await context.givenCharacterEpisodesRecovers()

		// Tap episodes — verify episodes list is visible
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
