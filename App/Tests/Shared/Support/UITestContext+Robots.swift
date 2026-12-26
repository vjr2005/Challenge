/// Robot DSL: `try context.home { robot in ... }`.
extension UITestContext {
	func home(actions: (HomeRobot) throws -> Void) rethrows {
		try actions(HomeRobot(app: app))
	}

	func characterList(actions: (CharacterListRobot) throws -> Void) rethrows {
		try actions(CharacterListRobot(app: app))
	}

	func characterDetail(actions: (CharacterDetailRobot) throws -> Void) rethrows {
		try actions(CharacterDetailRobot(app: app))
	}

	func characterFilter(actions: (CharacterFilterRobot) throws -> Void) rethrows {
		try actions(CharacterFilterRobot(app: app))
	}

	func notFound(actions: (NotFoundRobot) throws -> Void) rethrows {
		try actions(NotFoundRobot(app: app))
	}

	func about(actions: (AboutRobot) throws -> Void) rethrows {
		try actions(AboutRobot(app: app))
	}

	func characterEpisodes(actions: (CharacterEpisodesRobot) throws -> Void) rethrows {
		try actions(CharacterEpisodesRobot(app: app))
	}
}
