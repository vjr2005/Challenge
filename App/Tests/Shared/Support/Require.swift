import Testing

/// Stops the test when `condition` is false, reporting the failure on the line of the caller.
///
/// Robots forward their `file` and `line` arguments so that the failure points at the test.
func require(_ condition: Bool, _ message: String? = nil, file: StaticString, line: UInt) throws {
	let filePath = "\(file)"
	let fileName = filePath.split(separator: "/").last.map(String.init) ?? filePath
	try #require(
		condition,
		message.map { Comment(rawValue: $0) },
		sourceLocation: SourceLocation(fileID: "ChallengeUITests/\(fileName)", filePath: filePath, line: Int(line), column: 1)
	)
}
