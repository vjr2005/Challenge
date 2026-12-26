import Foundation
import SwiftMockServer
import XCUIAutomation

/// Everything a UI test needs: the mock server, the app under test and the robot DSL.
///
/// Created by ``UITestTrait`` for each test and read by the suite through ``current``.
final class UITestContext {
	@TaskLocal nonisolated static var current: UITestContext?

	let serverMock: MockServer
	let serverBaseURL: String
	let app = XCUIApplication()

	init(serverMock: MockServer, serverBaseURL: String) {
		self.serverMock = serverMock
		self.serverBaseURL = serverBaseURL
	}

	/// Launches the app with the mock server configured.
	/// Configure mock server routes before calling this method.
	/// - Parameter url: Optional deep link URL to navigate to on launch.
	func launch(deepLink url: URL? = nil, file: StaticString = #filePath, line: UInt = #line) throws {
		var environment = ["API_BASE_URL": serverBaseURL]
		if let url {
			environment["DEEP_LINK_URL"] = url.absoluteString
		}
		app.launchEnvironment = environment
		app.launch()

		// Prevents tests from interacting with the UI before the app is ready,
		// which causes "Application failed preflight checks" on slow simulators.
		try require(
			app.wait(for: .runningForeground, timeout: 10),
			"App failed to reach foreground state",
			file: file,
			line: line
		)
	}
}
