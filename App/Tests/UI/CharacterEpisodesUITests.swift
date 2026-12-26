import Foundation
import Testing

/// UI tests for the character episodes screen: error/retry, pull-to-refresh, and character navigation.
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

		// When — launch with deep link to character episodes
		try context.launch(deepLink: url)

		// Then — error screen is visible
		try context.characterEpisodes { robot in
			try robot.verifyErrorIsVisible()
		}

		// Recovery — configure episodes, detail, and avatar responses
		await context.givenCharacterEpisodesRecovers()

		// Retry — episodes load
		try context.characterEpisodes { robot in
			try robot.tapRetry()
			try robot.verifyIsVisible()

			// Pull to refresh — episodes still visible
			try robot.pullToRefresh()
			try robot.verifyIsVisible()

			// Tap first character from the first episode
			try robot.tapCharacter(identifier: 1)
		}

		// Verify character detail is visible
		try context.characterDetail { robot in
			try robot.verifyIsVisible()
			try robot.tapBack()
		}

		// Verify episodes screen is visible after going back
		try context.characterEpisodes { robot in
			try robot.verifyIsVisible()
		}
	}
}
