import Darwin
import Foundation

enum ClaudeHook {
    static let workingLinger = 900.0
    private static let shells: Set = ["sh", "bash", "zsh", "dash"]

    static func run() -> Int32 {
        let input = FileHandle.standardInput.readDataToEndOfFile()
        guard let payload = (try? JSONSerialization.jsonObject(with: input)) as? [String: Any],
              let command = command(for: payload, owner: owner()),
              let line = try? JSONSerialization.data(withJSONObject: command),
              let socket = UnixSocket.connect(Paths.socket.path)
        else { return 0 }
        defer { close(socket) }
        _ = Client.exchange(line, over: socket)
        return 0
    }

    static func command(for payload: [String: Any], owner: Int32?) -> [String: Any]? {
        guard let session = payload["session_id"] as? String,
              let event = payload["hook_event_name"] as? String
        else { return nil }
        let id = "claude-\(session.prefix(8))"
        guard event != "SessionEnd" else { return ["op": "dismiss", "id": id] }
        guard var command = presentation(of: event, payload: payload) else { return nil }
        command["op"] = "show"
        command["id"] = id
        command["title"] = "Claude · \(project(at: payload["cwd"] as? String ?? "/"))"
        if let owner { command["pid"] = owner }
        return command
    }

    static func project(at directory: String) -> String {
        var folder = URL(fileURLWithPath: directory)
        while folder.pathComponents.count > 1 {
            if let name = repositoryName(at: folder) { return name }
            folder.deleteLastPathComponent()
        }
        return URL(fileURLWithPath: directory).lastPathComponent
    }

    static func toolSummary(_ payload: [String: Any]) -> String {
        let fullName = payload["tool_name"] as? String ?? "Working"
        let tool = fullName.hasPrefix("mcp__") ? String(fullName.split(separator: "__").last ?? "") : fullName
        let input = payload["tool_input"] as? [String: Any] ?? [:]
        let file = (input["file_path"] as? String).map { URL(fileURLWithPath: $0).lastPathComponent }
        guard let detail = (input["description"] as? String ?? file ?? input["pattern"] as? String)?.nonEmpty else {
            return tool
        }
        return "\(tool) · \(detail)"
    }

    private static func presentation(of event: String, payload: [String: Any]) -> [String: Any]? {
        let working: [String: Any] = ["icon": "sparkle", "tint": "#D97757", "trailing": "", "busy": true, "ttl": workingLinger]
        switch event {
        case "UserPromptSubmit":
            return working.merging(["subtitle": "Thinking…"]) { $1 }
        case "PreToolUse":
            return working.merging(["subtitle": toolSummary(payload)]) { $1 }
        case "Notification":
            let message = payload["message"] as? String ?? "Needs your attention"
            return ["icon": "hand.raised.fill", "tint": "orange", "trailing": "", "subtitle": message, "busy": false, "alert": true, "ttl": 1800]
        case "Stop":
            return ["icon": "checkmark.circle.fill", "tint": "green", "trailing": "Done", "subtitle": "Done", "busy": false, "alert": true, "ttl": 6]
        case "StopFailure":
            return ["icon": "xmark.octagon.fill", "tint": "red", "trailing": "Error", "subtitle": "Stopped on an error", "busy": false, "alert": true, "ttl": 10]
        case "Interrupt":
            return ["icon": "stop.circle.fill", "tint": "gray", "trailing": "", "subtitle": "Interrupted", "busy": false, "ttl": 4]
        default:
            return nil
        }
    }

    private static func repositoryName(at folder: URL) -> String? {
        let marker = folder.appending(path: ".git")
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: marker.path, isDirectory: &isDirectory) else { return nil }
        guard !isDirectory.boolValue,
              let pointer = try? String(contentsOf: marker, encoding: .utf8),
              let worktrees = pointer.range(of: "/.git/worktrees/")
        else { return folder.lastPathComponent }
        return URL(fileURLWithPath: String(pointer[..<worktrees.lowerBound])).lastPathComponent
    }

    private static func owner() -> Int32? {
        var pid = getppid()
        while let process = processInfo(pid), shells.contains(process.name) {
            pid = process.parent
        }
        return pid > 1 ? pid : nil
    }

    private static func processInfo(_ pid: pid_t) -> (name: String, parent: pid_t)? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.size
        var query: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard pid > 1, sysctl(&query, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
        let name = withUnsafeBytes(of: info.kp_proc.p_comm) { bytes in
            String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        }
        return (name, info.kp_eproc.e_ppid)
    }
}
