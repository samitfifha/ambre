import Foundation
import Testing
@testable import AmbreKit

private func gemini(_ name: String, _ fields: [String: JSONValue] = [:]) -> HookEvent {
    var obj = fields
    obj["hook_event_name"] = .string(name)
    let data = try! JSONEncoder().encode(JSONValue.object(obj))
    return Tool.gemini.translate(try! JSONDecoder().decode(HookEvent.self, from: data))
}

@Test func unknownToolIsClaude() {
    #expect(Tool(argument: nil) == .claude)
    #expect(Tool(argument: "vim") == .claude)
    #expect(Tool(argument: "codex") == .codex)
}

@Test func geminiTranslation() {
    let names = ["BeforeAgent": "UserPromptSubmit", "AfterAgent": "Stop", "BeforeTool": "PreToolUse",
                 "AfterTool": "PostToolUse", "SessionStart": "SessionStart", "SessionEnd": "SessionEnd"]
    for (from, to) in names { #expect(gemini(from).name == to, "\(from)") }
    let permission = gemini("Notification", ["notification_type": "ToolPermission"])
    #expect(permission.name == "Notification" && permission.notificationType == "permission_prompt")
}

@Test func geminiPermissionClears() {
    let now = 1.0
    var s = Session.new(id: "g", cwd: "/p")
    s = SessionRules.apply(gemini("BeforeAgent", ["prompt": "x"]), to: s, now: now)
    s = SessionRules.apply(gemini("Notification", ["notification_type": "ToolPermission"]), to: s, now: now)
    #expect(SessionRules.displayState(s) == .waiting)
    s = SessionRules.apply(gemini("AfterTool", ["tool_name": "run_shell_command"]), to: s, now: now)
    #expect(SessionRules.displayState(s) == .working)
}

@Test func oldSessionHasNoTool() throws {
    let json = #"{"id":"s","cwd":"/p","status":"done","detail":"prête","pending":[],"last_prompt":"","ended":false,"updated_at":1}"#
    #expect(try JSONDecoder().decode(Session.self, from: Data(json.utf8)).tool == nil)
}
