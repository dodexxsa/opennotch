import SwiftUI
import CoreLocation
import MapKit

struct HourWeather: Identifiable, Equatable { var id: Date { hour }; var hour: Date, temp: Int, symbol: String }
struct WeatherNow: Equatable { var temp: Int, high: Int, low: Int, summary: String, symbol: String, place: String?, hours: [HourWeather], rain: Date? }

/// WMO weather codes, as Open-Meteo reports them.
enum WMO {
    static func describe(_ code: Int, day: Bool) -> (summary: String, symbol: String) {
        switch code {
        case 0: (day ? "Sunny" : "Clear", day ? "sun.max.fill" : "moon.stars.fill")
        case 1: (day ? "Mostly sunny" : "Mostly clear", day ? "sun.max.fill" : "moon.stars.fill")
        case 2: ("Partly cloudy", day ? "cloud.sun.fill" : "cloud.moon.fill")
        case 3: ("Cloudy", "cloud.fill")
        case 45, 48: ("Fog", "cloud.fog.fill")
        case 51, 53, 55: ("Drizzle", "cloud.drizzle.fill")
        case 56, 57, 66, 67: ("Freezing rain", "cloud.sleet.fill")
        case 61: ("Light rain", day ? "cloud.sun.rain.fill" : "cloud.moon.rain.fill")
        case 63: ("Rain", "cloud.rain.fill")
        case 65: ("Heavy rain", "cloud.heavyrain.fill")
        case 71: ("Light snow", "cloud.snow.fill")
        case 73, 77: ("Snow", "cloud.snow.fill")
        case 75: ("Heavy snow", "cloud.snow.fill")
        case 80, 81: ("Showers", day ? "cloud.sun.rain.fill" : "cloud.moon.rain.fill")
        case 82: ("Heavy showers", "cloud.heavyrain.fill")
        case 85, 86: ("Snow showers", "cloud.snow.fill")
        case 95: ("Thunderstorm", "cloud.bolt.rain.fill")
        case 96, 99: ("Hail storm", "cloud.hail.fill")
        default: ("Cloudy", "cloud.fill")
        }
    }
}

@MainActor final class WeatherService: ObservableObject {
    @Published var now: WeatherNow?
    @Published var locationDenied = false
    private var manager: CLLocationManager?, timer: Timer?, wake: NSObjectProtocol?, busy = false, updated = Date.distantPast
    private let delegate = LocationDelegate()

    var authorization: CLAuthorizationStatus { manager?.authorizationStatus ?? CLLocationManager().authorizationStatus }
    func requestAccess() { if manager == nil { start() }; if manager?.authorizationStatus == .notDetermined { manager?.requestWhenInUseAuthorization() } }
    func set(on: Bool) { if on { start() } else if manager != nil { timer?.invalidate(); timer = nil; manager?.delegate = nil; manager = nil; if let wake { NSWorkspace.shared.notificationCenter.removeObserver(wake) }; wake = nil; now = nil; busy = false } }
    func start() {
        // Location needs the app's usage text; the bare debug binary has none.
        guard manager == nil, Bundle.main.object(forInfoDictionaryKey: "NSLocationWhenInUseUsageDescription") != nil else { return }
        let m = CLLocationManager(); manager = m
        delegate.authorization = { [weak self] in self?.authorizationChanged() }
        delegate.located = { [weak self] l in if let l { self?.load(l) } else { self?.failed() } }
        m.desiredAccuracy = kCLLocationAccuracyReduced; m.delegate = delegate // reports the current authorization straight away
        wake = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.schedule(8) } } // the network needs a moment
    }
    static func openSettings() { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices")!) }

    private func authorizationChanged() {
        guard let m = manager else { return }
        switch m.authorizationStatus {
        case .notDetermined: break // setup and the weather block have a button for it
        case .denied, .restricted: locationDenied = true; now = nil; timer?.invalidate()
        default: locationDenied = false; refresh()
        }
    }
    func refresh() {
        guard let m = manager, !locationDenied, m.authorizationStatus != .notDetermined, !busy else { return }
        busy = true; schedule(1800); m.requestLocation()
    }
    private func schedule(_ s: Double) {
        timer?.invalidate()
        let t = Timer(timeInterval: s, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.busy = false; self?.refresh() } }
        t.tolerance = s / 10; RunLoop.main.add(t, forMode: .common); timer = t
    }
    private func failed() {
        busy = false; guard !locationDenied else { return }
        if Date.now.timeIntervalSince(updated) > 3 * 3600 { now = nil } // too old to be true
        schedule(180)
    }
    private func load(_ l: CLLocation) {
        // About one kilometre: enough for weather, and all that leaves this Mac.
        let lat = (l.coordinate.latitude * 100).rounded() / 100, lon = (l.coordinate.longitude * 100).rounded() / 100
        Task {
            async let place = Self.place(lat, lon)
            do { var w = try await Self.fetch(lat, lon); w.place = await place ?? now?.place; now = w; updated = .now; busy = false }
            catch { NSLog("opennotch: weather failed: \(error.localizedDescription)"); failed() }
        }
    }
    nonisolated private static func place(_ lat: Double, _ lon: Double) async -> String? {
        guard let r = MKReverseGeocodingRequest(location: CLLocation(latitude: lat, longitude: lon)) else { return nil }
        return try? await r.mapItems.first?.addressRepresentations?.cityName
    }

    private struct Reply: Decodable {
        struct Current: Decodable { var temperature_2m: Double, weather_code: Int, is_day: Int }
        struct Hourly: Decodable { var time: [Double], temperature_2m: [Double?], weather_code: [Int?], is_day: [Int?] }
        struct Daily: Decodable { var temperature_2m_max: [Double?], temperature_2m_min: [Double?] }
        struct Quarter: Decodable { var time: [Double], precipitation: [Double?] }
        var current: Current, hourly: Hourly, daily: Daily, minutely_15: Quarter?
    }
    nonisolated static func fetch(_ lat: Double, _ lon: Double) async throws -> WeatherNow {
        var u = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        u.queryItems = [("latitude", String(format: "%.2f", lat)), ("longitude", String(format: "%.2f", lon)), ("current", "temperature_2m,weather_code,is_day"),
                        ("hourly", "temperature_2m,weather_code,is_day"), ("daily", "temperature_2m_max,temperature_2m_min"), ("minutely_15", "precipitation"), ("forecast_minutely_15", "16"), ("past_minutely_15", "1"), ("timezone", "auto"), ("timeformat", "unixtime"),
                        ("forecast_days", "2"), ("temperature_unit", UnitTemperature(forLocale: .current) == .fahrenheit ? "fahrenheit" : "celsius")].map { URLQueryItem(name: $0.0, value: $0.1) }
        let (data, res) = try await URLSession.shared.data(for: URLRequest(url: u.url!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20))
        guard (res as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let r = try JSONDecoder().decode(Reply.self, from: data), h = r.hourly, sky = WMO.describe(r.current.weather_code, day: r.current.is_day == 1)
        func int(_ d: Double) -> Int { Int(d.rounded()) }
        let hours = zip(h.time.indices, h.time).compactMap { i, t -> HourWeather? in
            let d = Date(timeIntervalSince1970: t)
            guard d > .now, i < h.temperature_2m.count, i < h.weather_code.count, i < h.is_day.count, let c = h.temperature_2m[i], let k = h.weather_code[i] else { return nil }
            return .init(hour: d, temp: int(c), symbol: WMO.describe(k, day: h.is_day[i] != 0).symbol)
        }
        let t = r.current.temperature_2m
        return .init(temp: int(t), high: int(max(t, (r.daily.temperature_2m_max.first ?? nil) ?? t)), low: int(min(t, (r.daily.temperature_2m_min.first ?? nil) ?? t)),
                     summary: sky.summary, symbol: sky.symbol, place: nil, hours: Array(hours.prefix(12)), rain: r.minutely_15.flatMap { RainAlert.next($0.time, $0.precipitation) })
    }
}

/// Core Location calls back on the main thread, where the manager was made.
private final class LocationDelegate: NSObject, CLLocationManagerDelegate {
    var authorization: @MainActor () -> Void = {}, located: @MainActor (CLLocation?) -> Void = { _ in }
    func locationManagerDidChangeAuthorization(_ m: CLLocationManager) { MainActor.assumeIsolated { authorization() } }
    func locationManager(_ m: CLLocationManager, didUpdateLocations l: [CLLocation]) { MainActor.assumeIsolated { located(l.last) } }
    func locationManager(_ m: CLLocationManager, didFailWithError e: Error) { MainActor.assumeIsolated { located(nil) } }
}
