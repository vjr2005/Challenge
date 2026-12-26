import Foundation
import SwiftMockServer

// MARK: - Initial Scenarios

extension UITestContext {
	/// Configures avatars and character list responses. Use before `launch()`.
	func givenCharacterListSucceeds() async {
		let charactersData = Data.fixture("characters_response", baseURL: serverBaseURL)
		let imageData = Data.stubAvatarImage

		await serverMock.registerCatchAll { request in
			if request.path.contains("/avatar/") {
				return .image(imageData)
			}
			if request.path.contains("/character") {
				return .json(charactersData)
			}
			return .status(.notFound)
		}
	}

	/// Configures avatars, character list with page 2 support, and empty search results.
	func givenCharacterListWithPaginationAndEmptySearchSucceeds() async {
		let page1Data = Data.fixture("characters_response", baseURL: serverBaseURL)
		let page2Data = Data.fixture("characters_response_page_2", baseURL: serverBaseURL)
		let emptyData = Data.fixture("characters_response_empty")
		let imageData = Data.stubAvatarImage

		await serverMock.registerCatchAll { request in
			if request.path.contains("/avatar/") {
				return .image(imageData)
			}
			if request.path.contains("/character") {
				if request.queryParameters["name"] != nil {
					return .json(emptyData)
				}
				if request.queryParameters["page"] == "2" {
					return .json(page2Data)
				}
				return .json(page1Data)
			}
			return .status(.notFound)
		}
	}

	/// Configures all requests to return 500 Internal Server Error. Use before `launch()`.
	func givenAllRequestsFail() async {
		await serverMock.registerCatchAll { _ in
			.status(.internalServerError)
		}
	}

	/// Configures all requests to return 404 Not Found. Use before `launch()`.
	func givenAllRequestsReturnNotFound() async {
		await serverMock.registerCatchAll { _ in
			.status(.notFound)
		}
	}

	/// Configures avatars and character detail (no list). Use before `launch()` for deep link detail.
	func givenCharacterDetailSucceeds() async {
		let characterData = Data.fixture("character", baseURL: serverBaseURL)
		let imageData = Data.stubAvatarImage

		await serverMock.registerCatchAll { request in
			if request.path.contains("/avatar/") {
				return .image(imageData)
			}
			if request.path.contains("/character/") {
				return .json(characterData)
			}
			return .status(.notFound)
		}
	}
}

// MARK: - Recovery Scenarios

extension UITestContext {
	/// Registers character detail route for retry recovery. Use mid-test after initial failure.
	func givenCharacterDetailRecovers() async {
		let characterData = Data.fixture("character", baseURL: serverBaseURL)

		await serverMock.registerPrefix(.GET, "/api/character/") { _ in .json(characterData) }
	}

	/// Registers all routes for retry recovery with episodes succeeding. Use mid-test after initial failure.
	func givenCharacterEpisodesRecovers() async {
		let characterData = Data.fixture("character", baseURL: serverBaseURL)
		let episodesData = Data.fixture("episodes_by_character_response", baseURL: serverBaseURL)
		let imageData = Data.stubAvatarImage

		await serverMock.registerCatchAll { request in
			if request.path.contains("/avatar/") {
				return .image(imageData)
			}
			if request.path.contains("/graphql") {
				return .json(episodesData)
			}
			if request.path.contains("/character/") {
				return .json(characterData)
			}
			return .status(.notFound)
		}
	}
}
