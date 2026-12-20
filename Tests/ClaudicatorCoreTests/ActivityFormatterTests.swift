import Testing
@testable import ClaudicatorCore

@Suite struct ActivityFormatterTests {
    @Test func bashPrefersDescriptionOverCommand() {
        let text = ActivityFormatter.describe(tool: "Bash", input: ["command": "npm test", "description": "Run unit tests"])
        #expect(text == "Run unit tests")
    }

    @Test func bashFallsBackToFirstLineOfCommand() {
        let text = ActivityFormatter.describe(tool: "Bash", input: ["command": "npm test\necho done"])
        #expect(text == "$ npm test")
    }

    @Test func fileToolsShowFileName() {
        #expect(ActivityFormatter.describe(tool: "Read", input: ["file_path": "/a/b/App.swift"]) == "Reading App.swift")
        #expect(ActivityFormatter.describe(tool: "Edit", input: ["file_path": "/a/b/App.swift"]) == "Editing App.swift")
        #expect(ActivityFormatter.describe(tool: "Write", input: ["file_path": "/a/b/New.swift"]) == "Writing New.swift")
    }

    @Test func searchToolsShowPattern() {
        #expect(ActivityFormatter.describe(tool: "Grep", input: ["pattern": "TODO"]) == "Searching for “TODO”")
        #expect(ActivityFormatter.describe(tool: "WebSearch", input: ["query": "swift notch"]) == "Searching web: swift notch")
        #expect(ActivityFormatter.describe(tool: "WebFetch", input: ["url": "https://example.com/x"]) == "Fetching example.com")
    }

    @Test func mcpToolsShowServerAndTool() {
        #expect(ActivityFormatter.describe(tool: "mcp__github__create_issue", input: [:]) == "github › create issue")
    }

    @Test func unknownToolUsesName() {
        #expect(ActivityFormatter.describe(tool: "Frobnicate", input: [:]) == "Frobnicate")
    }

    @Test func longTextIsTruncatedToOneLine() {
        let long = String(repeating: "a", count: 300)
        let text = ActivityFormatter.oneLine(long)
        #expect(text.count == ActivityFormatter.maxLength)
        #expect(text.hasSuffix("…"))
        #expect(ActivityFormatter.oneLine("  a\n  b  ") == "a")
    }
}
