import Foundation
import Testing
@testable import AmbreKit

let edit: [String: JSONValue] = ["tool_name": "Edit", "tool_input": ["file_path": "/p/Header.tsx"]]
let bash: [String: JSONValue] = ["tool_name": "Bash", "tool_input": ["command": "npm test"]]

func play(_ events: [(String, [String: JSONValue])], session: Session? = nil) -> Session {
    var s = session ?? Session.new(id: "s1", cwd: "/p")
    for (i, (name, fields)) in events.enumerated() {
        var obj = fields
        obj["hook_event_name"] = .string(name)
        let data = try! JSONEncoder().encode(JSONValue.object(obj))
        s = SessionRules.apply(try! JSONDecoder().decode(HookEvent.self, from: data), to: s, now: Double(i + 1))
    }
    return s
}

func withAgent(_ f: [String: JSONValue], _ a: String) -> [String: JSONValue] {
    var f = f; f["agent_id"] = .string(a); return f
}

@Test func fullTurn() {
    let s = play([("UserPromptSubmit", ["prompt": "Corrige\n le  menu"]), ("PreToolUse", edit)])
    #expect(SessionRules.displayState(s) == .working)
    #expect(s.lastPrompt == "Corrige le menu")
    #expect(SessionRules.displayDetail(s) == "modifie Header.tsx")
    #expect(SessionRules.displayState(play([("Stop", [:])], session: s)) == .done)
}

@Test func permissionWaitsUntilItsOwnToolEnds() {
    var s = play([("UserPromptSubmit", ["prompt": "x"]), ("PermissionRequest", edit)])
    #expect(SessionRules.displayDetail(s) == "attend ton accord (modifie Header.tsx)")
    s = play([("PostToolUse", bash)], session: s)
    #expect(SessionRules.displayState(s) == .waiting)
    #expect(SessionRules.displayState(play([("PostToolUse", edit)], session: s)) == .working)
}

@Test func refusedPermissionClearsWithBatch() {
    let s = play([("PreToolUse", edit), ("PermissionRequest", edit), ("PostToolBatch", [:])])
    #expect(SessionRules.displayState(s) == .working)
}

@Test func questionWaitsOnce() {
    let ask: [String: JSONValue] = ["tool_name": "AskUserQuestion", "tool_input": [:]]
    let s = play([("PreToolUse", ask), ("PermissionRequest", ask)])
    #expect(SessionRules.displayState(s) == .waiting)
    #expect(s.pending.count == 1)
}

@Test func subagentDoesNotChangeMainStatus() {
    let s = play([("Stop", [:]), ("PreToolUse", withAgent(edit, "a"))])
    #expect(SessionRules.displayState(s) == .done)
}

@Test func subagentPermissionSurvivesMainStop() {
    let s = play([("PermissionRequest", withAgent(edit, "a")), ("Stop", [:])])
    #expect(SessionRules.displayState(s) == .waiting)
    #expect(SessionRules.displayState(play([("SubagentStop", ["agent_id": "a"])], session: s)) == .done)
}

@Test func lateToolEndDoesNotRevive() {
    let s = play([("UserPromptSubmit", [:]), ("Stop", [:]), ("PostToolUse", edit)])
    #expect(SessionRules.displayState(s) == .done)
}

@Test func errorInterruptAndIdle() {
    let failed = play([("StopFailure", ["error": "rate_limit"])])
    #expect(SessionRules.displayState(failed) == .error)
    #expect(failed.detail == "limite d'utilisation atteinte")
    #expect(SessionRules.displayState(play([("PermissionRequest", edit), ("Interrupt", [:])])) == .done)
    let idle: (String, [String: JSONValue]) = ("Notification", ["notification_type": "idle_prompt"])
    #expect(SessionRules.displayState(play([("UserPromptSubmit", [:]), idle])) == .done)
}

@Test func compactionKeepsWorking() {
    let s = play([("UserPromptSubmit", [:]), ("SessionStart", ["source": "compact"])])
    #expect(SessionRules.displayState(s) == .working)
}

@Test func internalPromptIsNotRemembered() {
    #expect(play([("UserPromptSubmit", ["prompt": "<task-notification>"])]).lastPrompt == "")
}

@Test func unknownEventAndBashSecret() {
    #expect(SessionRules.displayState(play([("Nouveau", [:])])) == .done)
    #expect(!SessionRules.describeTool("Bash", ["command": "TOKEN=1 x"]).contains("TOKEN"))
}

@Test func malformedFieldsDecodeAsNil() throws {
    let json = #"{"hook_event_name": "Stop", "prompt": 3}"#
    let event = try JSONDecoder().decode(HookEvent.self, from: Data(json.utf8))
    #expect(event.name == "Stop")
    #expect(event.prompt == nil)
}

@Test func sessionRoundTripsPrototypeKeys() throws {
    let json = #"{"id":"s","cwd":"/p","status":"done","detail":"prête","pending":[],"last_prompt":"","ended":false,"updated_at":1.5,"pid":7,"bundle_id":"b","changed_files":2,"extra":1}"#
    let s = try JSONDecoder().decode(Session.self, from: Data(json.utf8))
    #expect(s.updatedAt == 1.5 && s.bundleId == "b" && s.changedFiles == 2 && s.pid == 7)
    #expect(try JSONDecoder().decode(Session.self, from: JSONEncoder().encode(s)) == s)
}
