import Foundation
import Testing

/// UI tests for the Not Found screen shown on invalid deep links.
@Suite(.uiTest, .timeLimit(.minutes(5)))
struct NotFoundUITests {
	private let context: UITestContext

	init() throws {
		context = try #require(UITestContext.current)
	}

	@Test("Invalid deep link shows the not found screen and goes back")
	func notFoundScreenAndGoBack() async throws {
		// Given — all requests return 404
		await context.givenAllRequestsReturnNotFound()

		try context.launch()
		let url = try #require(URL(string: "challenge://invalid/route"))

		// Verify home is visible
		try context.home { robot in
			try robot.verifyIsVisible()
		}

		// When — open invalid deep link
		context.app.open(url)

		// Then — not found screen is visible
		try context.notFound { robot in
			try robot.verifyIsVisible()
			try robot.tapGoBack()
		}

		// Verify home is visible after going back
		try context.home { robot in
			try robot.verifyIsVisible()
		}
	}
}
