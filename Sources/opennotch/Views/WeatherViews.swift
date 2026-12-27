import SwiftUI

/// Multicolour weather symbol, legible on dark glass.
struct WeatherIcon: View {
    var symbol: String, size: CGFloat
    @Environment(\.colorScheme) private var scheme
    /// The white clouds of the coloured symbols would vanish on a light look.
    var body: some View { Image(systemName: symbol).symbolRenderingMode(scheme == .light ? .hierarchical : .multicolor).font(.icon(size: size)).accessibilityHidden(true) }
}
/// Shown in place of the weather when opennotch may not use the location, or has nothing yet.
struct WeatherMissing: View {
    @EnvironmentObject var weather: WeatherService
    var compact = false
    var body: some View {
        if weather.locationDenied {
            let words = Text("Location is off").fontWeight(.semibold)
            let button = Button("Turn on") { WeatherService.openSettings() }.buttonStyle(PillStyle(height: 28)).help("Open Location Services in System Settings")
            if compact { HStack(spacing: 12) { words; button } } else { VStack(alignment: .leading, spacing: 9) { words; button } }
        } else { VStack(alignment: .leading, spacing: 9) { HStack(spacing: 8) { Image(systemName: "cloud"); Text(T("No weather yet")) }.foregroundStyle(Ink.second); if !compact, weather.authorization == .notDetermined { Button(T("Allow…")) { Permission.location.request() }.buttonStyle(PillStyle(height: 28)) } } }
    }
}
/// Lock screen, 440 x 96: now, where, and the next four hours. Content only.
struct WeatherStrip: View {
    @EnvironmentObject var weather: WeatherService
    var body: some View {
        Group {
            if let w = weather.now {
                HStack(spacing: 0) {
                    WeatherIcon(symbol: w.symbol, size: 28).frame(width: 38)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(w.temp)°").font(.ui(size: 31, weight: .medium, design: .rounded))
                        Label(w.place ?? T("My location"), systemImage: "location").labelStyle(TightLabel()).font(.ui(size: 12.5, weight: .medium)).lineLimit(1)
                    }.padding(.leading, 12).frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 0) {
                        ForEach(w.hours.filter { $0.hour > .now }.prefix(4)) { h in
                            VStack(spacing: 7) {
                                Text(PlannerFormat.hour(h.hour)); WeatherIcon(symbol: h.symbol, size: 15).frame(height: 18); Text("\(h.temp)°")
                            }.font(.ui(size: 13, weight: .semibold, design: .rounded)).frame(width: 60)
                        }
                    }
                }.padding(.leading, 24).padding(.trailing, 10)
            } else { WeatherMissing(compact: true) }
        }.frame(width: 440, height: 96)
    }
}
/// Lock screen, 250 x 48: icon, temperature, summary. Content only.
struct WeatherPill: View {
    @EnvironmentObject var weather: WeatherService
    var body: some View {
        Group {
            if let w = weather.now {
                HStack(spacing: 10) {
                    WeatherIcon(symbol: w.symbol, size: 20)
                    Text("\(w.temp)°").font(.ui(size: 20, weight: .semibold, design: .rounded))
                    Text(T(w.summary)).font(.ui(size: 14, weight: .medium)).lineLimit(1)
                }
            } else { WeatherMissing(compact: true) }
        }.frame(width: 250, height: 48)
    }
}
struct TightLabel: LabelStyle {
    func makeBody(configuration c: Configuration) -> some View { HStack(spacing: 5) { c.icon.imageScale(.small); c.title } }
}
