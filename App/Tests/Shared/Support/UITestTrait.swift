import os
import SwiftMockServer
import Testing

/// Runs each UI test with its own mock server, and attaches the network log if the test fails.
///
/// Apply it to a suite with `@Suite(.uiTest)` and read the context with ``UITestContext/current``.
nonisolated struct UITestTrait: SuiteTrait, TestTrait, TestScoping {
	var isRecursive: Bool {
		true
	}

	@concurrent
	func provideScope(
		for test: Test,
		testCase: Test.Case?,
		performing function: @concurrent @Sendable () async throws -> Void
	) async throws {
		let serverMock = try await MockServer.create()
		let context = await UITestContext(serverMock: serverMock, serverBaseURL: serverMock.baseURL)

		// Swift Testing does not expose the failure count of the running test,
		// so record whether any issue goes through while it runs.
		let hasFailed = OSAllocatedUnfairLock(initialState: false)
		let failureDetector: IssueHandlingTrait = .compactMapIssues { issue in
			hasFailed.withLock { $0 = true }
			return issue
		}

		let result: Result<Void, any Error>
		do {
			try await failureDetector.provideScope(for: test, testCase: testCase) {
				try await UITestContext.$current.withValue(context) {
					try await function()
				}
			}
			result = .success(())
		} catch {
			result = .failure(error)
			hasFailed.withLock { $0 = true }
		}

		if hasFailed.withLock({ $0 }) {
			await attachNetworkLog(of: serverMock)
		}
		// Each test must start from a closed app: launching over a running one makes
		// the next test fail intermittently while waiting for the foreground state.
		await context.app.terminate()
		await serverMock.stop()

		try result.get()
	}

	private func attachNetworkLog(of serverMock: MockServer) async {
		let requests = await serverMock.requests
		guard !requests.isEmpty else {
			return
		}
		let log = await NetworkLog.format(requests)
		Attachment.record(log, named: "Network Log.txt")
	}
}

extension Trait where Self == UITestTrait {
	/// Provides a mock server and a ``UITestContext`` to each UI test.
	nonisolated static var uiTest: Self {
		UITestTrait()
	}
}
