import Testing

/// UI tests for the Home screen flow.
@Suite(.uiTest, .timeLimit(.minutes(5)))
struct HomeUITests {
	private let context: UITestContext

	init() throws {
		context = try #require(UITestContext.current)
	}

	@Test("Home opens About and the character list, and returns after each one")
	func homeFlowAboutSheetCharacterListAndBack() async throws {
		// Given
		await context.givenCharacterListSucceeds()

		// When
		try context.launch()

		// Then
		try context.home { robot in
			try robot.verifyIsVisible()
			try robot.tapInfoButton()
		}

		try context.about { robot in
			try robot.verifyIsVisible()
			try robot.swipeUp()
			try robot.verifyCreditsExist()
			try robot.tapClose()
		}

		try context.home { robot in
			try robot.verifyIsVisible()
			try robot.tapCharacterButton()
		}

		try context.characterList { robot in
			try robot.verifyIsVisible()
			try robot.tapBack()
		}

		try context.home { robot in
			try robot.verifyIsVisible()
		}
	}
}
