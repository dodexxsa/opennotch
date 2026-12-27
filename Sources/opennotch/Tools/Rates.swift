import SwiftUI

/// The newest exchange rates, and only the newest: each download replaces the last one, on disk too.
@MainActor final class Rates: ObservableObject {
    struct Saved: Codable { var date: Date, rates: [String: Double] }
    @Published private(set) var saved: Saved?
    @Published private(set) var loading = false
    @Published private(set) var offline = false
    var table: [String: Double] { saved?.rates ?? [:] }
    var codes: [String] { let known = Set(Locale.commonISOCurrencyCodes + ["BTC", "ETH", "SOL", "XRP", "DOGE", "LTC", "XAU", "XAG"]); return table.keys.filter(known.contains).sorted() }
    private let file: URL
    init(folder: URL = Prefs.folder) { file = folder.appending(path: "Rates.json"); saved = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) } }

    /// Called when a converter comes on screen. The saved rates are already usable; fresh ones follow.
    func refresh(olderThan s: Double = 300) {
        guard !loading, saved.map({ -$0.date.timeIntervalSinceNow > s }) ?? true else { return }
        loading = true
        Task {
            let r = await Self.download(); loading = false; offline = r == nil
            guard let r else { return }
            saved = r; try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? JSONEncoder().encode(r).write(to: file, options: .atomic)
        }
    }
    nonisolated static func download() async -> Saved? {
        struct Live: Decodable { struct D: Decodable { var rates: [String: String] }; var data: D }
        struct Daily: Decodable { var rates: [String: Double] }
        func get(_ s: String) async -> Data? {
            guard let (d, r) = try? await URLSession.shared.data(for: URLRequest(url: URL(string: s)!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)), (r as? HTTPURLResponse)?.statusCode == 200 else { return nil }; return d }
        if let d = await get("https://api.coinbase.com/v2/exchange-rates?currency=USD"), let l = try? JSONDecoder().decode(Live.self, from: d) {
            let r = l.data.rates.compactMapValues(Double.init).filter { $0.value > 0 }; if r.count > 100 { return .init(date: .now, rates: r) } }
        if let d = await get("https://open.er-api.com/v6/latest/USD"), let l = try? JSONDecoder().decode(Daily.self, from: d), l.rates.count > 100 { return .init(date: .now, rates: l.rates) }
        return nil
    }
}
