import SwiftUI
import Combine

/// `time` is in seconds, or -1 for plain lyrics. An empty `text` is a pause in the singing.
struct LyricLine: Equatable, Identifiable { var id: Int, time: Double, text: String }
enum LyricsState: Equatable { case none, loading, synced, plain, notFound, offline, instrumental }

/// Lyrics from lrclib.net. Nothing is requested until a view says it is showing lyrics.
@MainActor final class LyricsService: ObservableObject {
    @Published var lines: [LyricLine] = []
    @Published var state: LyricsState = .none

    struct Result: Sendable { var state: LyricsState, lines: [LyricLine] }
    private var viewers: Set<String> = [], cache: [String: Result] = [:], order: [String] = []
    private var track: Track?, task: Task<Void, Never>?, sink: AnyCancellable?
    private var loadedID: String?

    func start(spotify: PlayerService) {
        sink = spotify.$track.removeDuplicates { $0?.id == $1?.id }.sink { [weak self] t in self?.trackChanged(t) }
    }
    /// Call with true while lyrics are on screen and false when they leave. `LyricsColumn` does this itself.
    var enabled = true { didSet { if enabled != oldValue { objectWillChange.send() } } }
    func setVisible(_ on: Bool, by viewer: String) {
        if on, enabled { viewers.insert(viewer); load() }
        else { viewers.remove(viewer); if viewers.isEmpty, state == .loading { task?.cancel(); loadedID = nil; state = .none } }
    }
    func retry() { loadedID = nil; load() }

    /// The line being sung at `pos`, or nil before the first line and for plain lyrics.
    func currentIndex(at pos: Double) -> Int? {
        guard state == .synced else { return nil }
        var lo = 0, hi = lines.count
        while lo < hi { let m = (lo + hi) / 2; if lines[m].time <= pos { lo = m + 1 } else { hi = m } }
        return lo > 0 ? lo - 1 : nil
    }

    private func trackChanged(_ t: Track?) {
        track = t; task?.cancel(); loadedID = nil
        show(.init(state: .none, lines: [])); load()
    }
    private func show(_ r: Result) { if lines != r.lines { lines = r.lines }; if state != r.state { state = r.state } }
    private func load() {
        guard !viewers.isEmpty, let t = track, loadedID != t.id || state == .offline else { return }
        loadedID = t.id; task?.cancel()
        if let r = cache[t.id] { show(r); return }
        // Podcasts, adverts and untitled local files have no lyrics to look up.
        guard !t.artist.isEmpty, !t.id.hasPrefix("spotify:episode"), !t.id.hasPrefix("spotify:ad") else { show(.init(state: .notFound, lines: [])); return }
        show(.init(state: .loading, lines: []))
        task = Task { [weak self] in
            let r = await LyricsFetcher.fetch(t)
            guard let self, !Task.isCancelled, self.track?.id == t.id else { return }
            if r.state != .offline {
                self.cache[t.id] = r; self.order.append(t.id)
                if self.order.count > 40 { self.cache[self.order.removeFirst()] = nil }
            }
            self.show(r)
        }
    }
}

enum LyricsFetcher {
    private struct Entry: Decodable { var duration: Double?, instrumental: Bool?, plainLyrics: String?, syncedLyrics: String? }

    static func fetch(_ t: Track) async -> LyricsService.Result {
        do {
            var q = ["track_name": t.title, "artist_name": t.artist]
            if !t.album.isEmpty { q["album_name"] = t.album }
            if t.duration > 0 { q["duration"] = String(Int(t.duration.rounded())) }
            let exact: Entry? = try await get("get", q)
            if let e = exact, let r = result(e, timed: true), r.state != .plain { return r }
            // Not found, or only plain text: another release of the song may have timed lyrics.
            let found: [Entry]
            do { found = try await get("search", ["track_name": simpleTitle(t.title), "artist_name": t.artist]) ?? [] }
            catch { if let e = exact, let r = result(e, timed: true) { return r }; throw error }
            let near = found.map { ($0, abs(($0.duration ?? 0) - t.duration)) }.sorted { $0.1 < $1.1 }
            for (e, off) in near where off <= 3 { if let r = result(e, timed: true), r.state == .synced { return r } }
            if let e = exact, let r = result(e, timed: true) { return r }
            for (e, off) in near where off <= 3 { if let r = result(e, timed: true) { return r } }
            // A different length means the timing cannot be trusted, but the words can.
            for (e, _) in near where e.instrumental != true { if let r = result(e, timed: false) { return r } }
            return .init(state: .notFound, lines: [])
        } catch { return .init(state: .offline, lines: []) }
    }
    private static func get<T: Decodable>(_ path: String, _ q: [String: String]) async throws -> T? {
        var c = URLComponents(string: "https://lrclib.net/api/\(path)")!
        c.queryItems = q.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        var r = URLRequest(url: c.url!, timeoutInterval: 15); r.setValue("opennotch/0.1", forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await URLSession.shared.data(for: r)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 404 || code == 400 { return nil }
        guard code == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(T.self, from: data)
    }
    private static func result(_ e: Entry, timed: Bool) -> LyricsService.Result? {
        if e.instrumental == true { return .init(state: .instrumental, lines: []) }
        let synced = parse(e.syncedLyrics ?? "")
        if timed, !synced.isEmpty { return .init(state: .synced, lines: synced) }
        var text = plain(e.plainLyrics ?? "")
        if text.isEmpty { text = plain(synced.map(\.text).joined(separator: "\n")) }
        return text.isEmpty ? nil : .init(state: .plain, lines: text)
    }
    /// "Song (feat. X) - Remastered 2011" becomes "Song".
    static func simpleTitle(_ s: String) -> String {
        let t = s.replacingOccurrences(of: #"\s*[\(\[](feat|ft|with|remaster|live|bonus|deluxe)[^\)\]]*[\)\]]"#, with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"\s+-\s+.*$"#, with: "", options: .regularExpression)
        return t.isEmpty ? s : t
    }
    static func plain(_ s: String) -> [LyricLine] {
        var out: [String] = []
        for l in s.split(whereSeparator: \.isNewline, omittingEmpty: false) {
            let t = l.trimmingCharacters(in: .whitespaces)
            if !t.isEmpty || !(out.last ?? "").isEmpty { out.append(t) }
        }
        while out.last?.isEmpty == true { out.removeLast() }
        return out.enumerated().map { LyricLine(id: $0.offset, time: -1, text: $0.element) }
    }
    /// LRC: several `[mm:ss.xx]` stamps per line, `[offset:ms]` (positive means earlier), `<mm:ss.xx>` word stamps dropped.
    static func parse(_ s: String) -> [LyricLine] {
        let stamp = #/^\s*\[(\d+):(\d{1,2})(?:[.:](\d{1,3}))?\]/#, offsetTag = #/^\s*\[offset:\s*([+-]?\d+)\s*\]/#.ignoresCase()
        var offset = 0.0, raw: [(Double, String)] = []
        for l in s.split(whereSeparator: \.isNewline) {
            if let m = l.firstMatch(of: offsetTag) { offset = (Double(m.1) ?? 0) / 1000; continue }
            var rest = l, times: [Double] = []
            while let m = rest.firstMatch(of: stamp) {
                let frac = m.3.flatMap { Double("0.\($0)") } ?? 0
                times.append((Double(m.1) ?? 0) * 60 + (Double(m.2) ?? 0) + frac); rest = rest[m.range.upperBound...]
            }
            guard !times.isEmpty else { continue }
            let text = String(rest).replacing(#/<\d+:\d{1,2}(?:[.:]\d{1,3})?>/#, with: "").trimmingCharacters(in: .whitespaces)
            times.forEach { raw.append(($0, text)) }
        }
        let sorted = raw.enumerated().sorted { ($0.element.0, $0.offset) < ($1.element.0, $1.offset) }.map(\.element)
        var out: [LyricLine] = []
        for (i, l) in sorted.enumerated() {
            // Keep a blank only when it marks a real pause; otherwise the last line simply stays lit.
            if l.1.isEmpty { guard !out.isEmpty, i + 1 < sorted.count, sorted[i + 1].0 - l.0 > 4, out.last?.text.isEmpty == false else { continue } }
            out.append(LyricLine(id: out.count, time: max(0, l.0 - offset), text: l.1))
        }
        return out.contains { !$0.text.isEmpty } ? out : []
    }
}
private extension StringProtocol {
    func split(whereSeparator f: (Character) -> Bool, omittingEmpty: Bool) -> [SubSequence] { split(omittingEmptySubsequences: omittingEmpty, whereSeparator: f) }
}
