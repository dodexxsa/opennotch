import Foundation

struct ClaudeStep: Equatable { enum State: String { case pending, in_progress, completed }; var text: String, state: State }
struct ClaudeAction: Equatable, Identifiable { var id: Int, icon: String, text: String }

/// Follows one Claude Code session file. Only bytes added since the last look are read.
struct ClaudeTranscript: Sendable {
    private(set) var steps: [ClaudeStep] = []
    private(set) var actions: [ClaudeAction] = []
    private(set) var request = "", reply = "", model = "", context = 0
    private var offset: UInt64 = 0, rest = Data(), count = 0
    static let firstLook: UInt64 = 3_000_000
    var done: Int { steps.filter { $0.state == .completed }.count }

    /// Returns true when something was read.
    mutating func update(from url: URL) -> Bool {
        guard let f = try? FileHandle(forReadingFrom: url), let end = try? f.seekToEnd() else { return false }
        defer { try? f.close() }
        if end < offset { self = .init() } // replaced by a shorter file
        guard end > offset else { return false }
        var skipFirst = false
        if offset == 0, end > Self.firstLook { offset = end - Self.firstLook; skipFirst = true }
        guard (try? f.seek(toOffset: offset)) != nil, let d = try? f.readToEnd() else { return false }
        offset += UInt64(d.count)
        feed(skipFirst ? d.dropFirst((d.firstIndex(of: 10) ?? d.startIndex) - d.startIndex + 1) : d[...])
        return true
    }
    /// Complete lines are read, a half-written last line waits for the rest.
    mutating func feed(_ d: Data.SubSequence) {
        rest.append(contentsOf: d)
        guard let cut = rest.lastIndex(of: 10) else { return }
        let ready = rest[rest.startIndex...cut]; rest = Data(rest[rest.index(after: cut)...])
        for l in ready.split(separator: 10) where l.count < 1_500_000 {
            guard l.range(of: Data(#""type":"assistant""#.utf8)) != nil || l.range(of: Data(#""type":"user""#.utf8)) != nil,
                  let o = try? JSONSerialization.jsonObject(with: l) as? [String: Any] else { continue }
            line(o)
        }
    }
    private mutating func line(_ o: [String: Any]) {
        guard o["isSidechain"] as? Bool != true, let m = o["message"] as? [String: Any] else { return }
        let blocks = m["content"] as? [[String: Any]] ?? []
        if o["type"] as? String == "user" {
            guard o["isMeta"] as? Bool != true, !blocks.contains(where: { $0["type"] as? String == "tool_result" }) else { return }
            let t = (m["content"] as? String ?? blocks.compactMap { $0["text"] as? String }.joined(separator: " ")).trimmingCharacters(in: .whitespacesAndNewlines)
            // Notes the app adds between turns start with a tag; they are not something the person asked.
            guard !t.isEmpty, !t.hasPrefix("<"), !t.hasPrefix("[SYSTEM"), !t.hasPrefix("Another Claude session") else { return }
            request = Self.short(t, 300); actions = []; reply = ""; if steps.allSatisfy({ $0.state == .completed }) { steps = [] }
        } else {
            if let s = m["model"] as? String, !s.hasPrefix("<") { model = s }
            if let u = m["usage"] as? [String: Any] {
                let n = ["input_tokens", "cache_read_input_tokens", "cache_creation_input_tokens"].reduce(0) { $0 + (u[$1] as? Int ?? 0) }; if n > 0 { context = n } }
            for b in blocks {
                if b["type"] as? String == "text", let t = b["text"] as? String, !t.isEmpty { reply = Self.short(t, 1500) }
                if b["type"] as? String == "tool_use", let n = b["name"] as? String { tool(n, b["input"] as? [String: Any] ?? [:]) }
            }
        }
    }
    private mutating func tool(_ name: String, _ i: [String: Any]) {
        switch name {
        case "mcp__ccd_turn__update_plan":
            if let items = i["items"] as? [[String: Any]] { steps = items.map(Self.step) }
            for n in i["done"] as? [Int] ?? [] where steps.indices.contains(n - 1) { steps[n - 1].state = .completed }
            if let n = i["start"] as? Int, steps.indices.contains(n - 1) { steps[n - 1].state = .in_progress }
            if i["advance"] as? Bool == true {
                for k in steps.indices where steps[k].state == .in_progress { steps[k].state = .completed }
                if let k = steps.firstIndex(where: { $0.state == .pending }) { steps[k].state = .in_progress }
            }
        case "TodoWrite": if let t = i["todos"] as? [[String: Any]] { steps = t.map(Self.step) }
        case "TaskCreate": if let t = i["subject"] as? String { if steps.allSatisfy({ $0.state == .completed }) { steps = [] }; steps.append(.init(text: t, state: .pending)) }
        case "TaskUpdate": if let k = (i["taskId"] as? String).flatMap(Int.init), steps.indices.contains(k - 1), let s = (i["status"] as? String).flatMap(ClaudeStep.State.init) { steps[k - 1].state = s }
        case "ToolSearch": break
        default: let a = Self.describe(name, i); count += 1; actions.append(.init(id: count, icon: a.0, text: Self.short(a.1, 140))); if actions.count > 40 { actions.removeFirst() }
        }
    }
    /// When Claude's turn is over, the step it was on is finished too.
    mutating func finish() { for k in steps.indices where steps[k].state == .in_progress { steps[k].state = .completed } }
    private static func step(_ d: [String: Any]) -> ClaudeStep { .init(text: d["content"] as? String ?? "", state: (d["status"] as? String).flatMap(ClaudeStep.State.init) ?? .pending) }
    static func short(_ s: String, _ n: Int) -> String { s.count > n ? s.prefix(n - 1) + "…" : s }
    static func describe(_ name: String, _ i: [String: Any]) -> (String, String) {
        func s(_ k: String) -> String { i[k] as? String ?? "" }
        let file = (s("file_path") as NSString).lastPathComponent
        switch name {
        case "Bash": return ("terminal", s("description").isEmpty ? "Run a command" : s("description"))
        case "Read": return ("doc.text", "Read \(file)")
        case "Edit", "Write", "NotebookEdit": return ("pencil", "\(name == "Write" ? "Write" : "Edit") \(file)")
        case "WebSearch": return ("magnifyingglass", "Search: \(s("query"))")
        case "WebFetch": return ("globe", "Read \(URL(string: s("url"))?.host() ?? "a web page")")
        case "Agent", "Task": return ("person.2", s("description").isEmpty ? "Start a helper" : s("description"))
        case "Skill": return ("wand.and.stars", "Use \(s("skill"))")
        case "AskUserQuestion": return ("questionmark.bubble", "Asked you a question")
        default: return ("wrench.adjustable", (name.components(separatedBy: "__").last ?? name).replacingOccurrences(of: "_", with: " ").capitalized)
        }
    }
}
