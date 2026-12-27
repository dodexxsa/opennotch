import SwiftUI

// MARK: Looks

enum Fill: String, Codable, CaseIterable { case glass, clear, solid, gradient
    var label: String { switch self { case .glass: "Smoked glass"; case .clear: "Clear glass"; case .solid: "Solid"; case .gradient: "Gradient" } } }
enum NotchForm: String, Codable, CaseIterable { case flared, plain, island
    var label: String { switch self { case .flared: "Curved into the edge"; case .plain: "Straight"; case .island: "Floating island" } } }
enum Lettering: String, Codable, CaseIterable { case standard, rounded, mono, serif
    var label: String { switch self { case .standard: "Standard"; case .rounded: "Rounded"; case .mono: "Typewriter"; case .serif: "Serif" } }
    var design: Font.Design { switch self { case .standard: .default; case .rounded: .rounded; case .mono: .monospaced; case .serif: .serif } } }
enum Motion: String, Codable, CaseIterable { case none, calm, normal, bouncy
    var label: String { switch self { case .none: "None"; case .calm: "Calm"; case .normal: "Normal"; case .bouncy: "Bouncy" } } }

struct Look: Codable, Hashable {
    var preset = "Liquid Glass", fill = Fill.glass, one = "#080912", two = "#1B2440", opacity = 0.5
    var accent = "#74B8FF", text = "#FFFFFF", font = Lettering.standard, scale = 1.0, textSize = 1.0, iconSize = 1.0
    var form = NotchForm.flared, radius = 30.0, border = 0.0, borderColor = "#FFFFFF", glow = 0.0, shadow = 0.0
    var closedWidth = 0.0, closedHeight = 32.0
    var motion = Motion.normal, click = false, openDelay = 0.09, closeDelay = 0.28

    var isLight: Bool { let c = NSColor(hex: text) ?? .white; return c.redComponent * 0.3 + c.greenComponent * 0.59 + c.blueComponent * 0.11 < 0.5 }
    static let presets: [Look] = {
        func make(_ n: String, _ f: (inout Look) -> Void) -> Look { var l = Look(); l.preset = n; f(&l); return l }
        return [
            make("Liquid Glass") { _ in },
            make("Clear Glass") { $0.fill = .clear; $0.opacity = 0.22; $0.border = 0.6; $0.borderColor = "#FFFFFF"; $0.shadow = 0.3 },
            make("Black") { $0.fill = .solid; $0.one = "#000000"; $0.opacity = 1; $0.radius = 22 },
            make("Island") { $0.fill = .solid; $0.one = "#0B0B0D"; $0.opacity = 1; $0.form = .island; $0.radius = 34; $0.shadow = 0.5; $0.motion = .bouncy },
            make("Paper") { $0.fill = .solid; $0.one = "#F7F4EE"; $0.opacity = 1; $0.text = "#1D1B19"; $0.accent = "#C2482B"; $0.border = 0.8; $0.borderColor = "#D8D2C6"; $0.shadow = 0.25; $0.radius = 26 },
            make("Aurora") { $0.fill = .gradient; $0.one = "#12305E"; $0.two = "#4B1D63"; $0.opacity = 1; $0.accent = "#7CF5C9"; $0.radius = 34 },
            make("Terminal") { $0.fill = .solid; $0.one = "#020603"; $0.opacity = 1; $0.text = "#8CFFA6"; $0.accent = "#8CFFA6"; $0.font = .mono; $0.form = .plain; $0.radius = 4; $0.border = 1; $0.borderColor = "#2C7A40"; $0.motion = .none },
            make("Neon") { $0.fill = .solid; $0.one = "#07060D"; $0.opacity = 1; $0.accent = "#FF4FD8"; $0.border = 1.4; $0.borderColor = "#FF4FD8"; $0.glow = 0.7; $0.radius = 26 },
            make("Midnight") { $0.fill = .gradient; $0.one = "#0B1530"; $0.two = "#060A18"; $0.opacity = 1; $0.accent = "#F2C97D"; $0.text = "#F5EFE2"; $0.font = .serif; $0.motion = .calm },
            make("Candy") { $0.fill = .gradient; $0.one = "#6A2C78"; $0.two = "#A33C72"; $0.opacity = 1; $0.accent = "#FFD1F0"; $0.font = .rounded; $0.radius = 38; $0.motion = .bouncy },
        ]
    }()
    static func named(_ n: String) -> Look { presets.first { $0.preset == n } ?? Look() }
}

// MARK: Pop-ups

enum MeterStyle: String, Codable, CaseIterable { case ticks, bar, ring, blocks, number, slim, pill, wave
    var label: String { switch self { case .ticks: "Ticks"; case .bar: "Bar"; case .ring: "Ring"; case .blocks: "Blocks"; case .number: "Big number"; case .slim: "Slim line"; case .pill: "Pill"; case .wave: "Wave" } } }

enum Event: String, Codable, CaseIterable, Identifiable {
    case volume, brightness, plugged, unplugged, low, full, deviceOn, deviceOff, drive, claudeDone, claudeWaiting, claudeLimit, timer, focus, rain, meeting, download, progress, privacy, song, recording, custom
    var id: String { rawValue }
    var label: String { switch self {
        case .volume: "Volume"; case .brightness: "Brightness"; case .plugged: "Plugged in"; case .unplugged: "On battery"; case .low: "Battery low"; case .full: "Fully charged"
        case .deviceOn: "Device connected"; case .deviceOff: "Device disconnected"; case .drive: "Drives"; case .claudeDone: "Claude finished"; case .claudeWaiting: "Claude needs you"; case .claudeLimit: "Claude limit"
        case .timer: "Timer done"; case .focus: "Focus sessions"; case .rain: "Rain soon"; case .meeting: "Meetings"; case .download: "Download finished"; case .progress: "App progress finished"
        case .privacy: "Camera and microphone"; case .song: "New song"; case .recording: "Screen recording"; case .custom: "Custom notifications" } }
    /// Everything set under Pop-ups. Your own notifications each carry their own style.
    static let styled = allCases.filter { $0 != .custom }
    var icon: String { switch self {
        case .volume: "speaker.wave.2.fill"; case .brightness: "sun.max.fill"; case .plugged, .full: "bolt.fill"; case .unplugged: "battery.75percent"; case .low: "battery.0percent"
        case .deviceOn: "headphones"; case .deviceOff: "wave.3.right"; case .drive: "externaldrive.fill"; case .claudeDone: "checkmark.circle.fill"; case .claudeWaiting: "hand.raised.fill"; case .claudeLimit: "gauge.with.dots.needle.100percent"
        case .timer: "timer"; case .focus: "target"; case .rain: "cloud.rain.fill"; case .meeting: "video.fill"; case .download: "arrow.down.circle.fill"; case .progress: "circle.dashed"
        case .privacy: "dot.circle.fill"; case .song: "music.note"; case .recording: "record.circle"; case .custom: "bell.badge.fill" } }
    /// What the Preview button shows.
    @MainActor var sample: Notice { switch self {
        case .volume, .brightness: .init(event: self, icon: icon, tint: Ink.text, title: T(label), level: 0.6)
        case .plugged: .init(event: self, icon: icon, tint: Ink.green, title: T("Charging"), detail: T("%@ to full", "1 h 20 min"), level: 0.62)
        case .unplugged: .init(event: self, icon: icon, tint: Ink.text, title: T("On battery"), detail: T("%@ left", "6 h"), level: 0.74)
        case .low: .init(event: self, icon: icon, tint: Ink.red, title: T("Battery low"), detail: T("%@ left", "40 min"), level: 0.1)
        case .full: .init(event: self, icon: icon, tint: Ink.green, title: T("Fully charged"), level: 1)
        case .deviceOn: .init(event: self, icon: icon, tint: Ink.blue, title: "Buds", detail: T("Connected"), level: 0.8)
        case .deviceOff: .init(event: self, icon: icon, tint: Ink.second, title: "Buds", detail: T("Disconnected"))
        case .drive: .init(event: self, icon: icon, tint: Ink.blue, title: "USB", detail: T("Connected"))
        case .claudeDone: .init(event: self, icon: icon, tint: Ink.green, title: T("Claude finished"), detail: "opennotch · 12 min", page: .claude)
        case .claudeWaiting: .init(event: self, icon: icon, tint: Ink.amber, title: T("Claude needs you"), detail: "opennotch", page: .claude)
        case .claudeLimit: .init(event: self, icon: icon, tint: Ink.amber, title: T("Claude limit"), detail: T("Resets %@", "18:00"), level: 0.92, page: .claude)
        case .timer: .init(event: self, icon: icon, tint: Ink.amber, title: T("Time is up"), detail: "15:00", page: .timer)
        case .focus: .init(event: self, icon: icon, tint: Ink.accent, title: T("Time for a break"), detail: T("%@ min", "5"), page: .timer)
        case .rain: .init(event: self, icon: icon, tint: Ink.blue, title: T("Rain in %@ min", "20"), detail: T("Take an umbrella"))
        case .meeting: .init(event: self, icon: icon, tint: Ink.blue, title: "Design call", detail: T("Starts in %@ min", "5"), action: .open(URL(string: "https://meet.google.com")!, "Join"))
        case .download: .init(event: self, icon: icon, tint: Ink.green, title: "photo.zip", detail: T("Downloaded"))
        case .progress: .init(event: self, icon: icon, tint: Ink.green, title: "DaVinci Resolve", detail: T("Finished"))
        case .privacy: .init(event: self, icon: icon, tint: Ink.green, title: T("Camera is on"), detail: "FaceTime")
        case .song: .init(event: self, icon: icon, tint: Ink.accent, title: "Song", detail: "Artist")
        case .recording: .init(event: self, icon: icon, tint: Ink.red, title: T("Recording saved"), detail: T("It is on the shelf"))
        case .custom: NotifyPane.ideas[0].notice } }
}
struct EventStyle: Codable, Equatable {
    var on = true, style = MeterStyle.ticks, color = "", seconds = 0.0, sound = false, size = 1.0
}

// MARK: Layout

struct PageItem: Codable, Equatable, Identifiable { var page: Page, on = true; var id: String { page.rawValue } }
enum BlockKind: String, Codable, CaseIterable { case music, calendar, weather, timer, todos, files, notes, stats, launcher, switches, downloads, battery, clock, claude, pet
    var label: String { switch self { case .music: "Music"; case .calendar: "Calendar"; case .weather: "Weather"; case .timer: "Timer"; case .todos: "To-dos"; case .files: "Files"; case .notes: "Notes"; case .stats: "Mac stats"; case .launcher: "Launcher"
        case .switches: "Switches"; case .downloads: "Downloads"; case .battery: "Battery"; case .clock: "Clock"; case .claude: "Claude"; case .pet: "Notchi" } }
    var page: Page? { switch self { case .music: .music; case .calendar: .calendar; case .timer: .timer; case .todos: .todos; case .files: .shelf; case .notes: .notes; case .stats: .stats; case .launcher: .launcher; case .switches: .switches; case .downloads: .downloads; case .claude: .claude; case .pet: .pet; default: nil } }
}
enum BlockSize: Int, Codable, CaseIterable { case small = 1, medium = 2, large = 3
    var width: CGFloat { switch self { case .small: 112; case .medium: 196; case .large: 296 } }
    var label: String { switch self { case .small: "Small"; case .medium: "Medium"; case .large: "Large" } } }
struct HomeBlock: Codable, Equatable, Identifiable { var id = UUID().uuidString; var kind: BlockKind; var size: BlockSize; var zoom = 1.0; var width: CGFloat { size.width * zoom } }

/// One thing the closed notch can show on a side.
enum Slot: String, Codable, CaseIterable { case auto, event, music, weather, date, time, recording, timer, minutes, battery, download, claude, bars, game, awake, files, temperature, processor, network, todos, pet
    var label: String { switch self { case .auto: "Automatic"; case .event: "Next event"; case .music: "Song"; case .weather: "Weather"; case .date: "Date"; case .time: "Time"; case .recording: "Screen recording"; case .timer: "Timer and focus"; case .minutes: "Minutes to event"
        case .battery: "Battery"; case .download: "Downloads and progress"; case .claude: "Claude"; case .bars: "Music bars"; case .game: "Game time"; case .awake: "Keep awake"; case .files: "Files on the shelf"; case .temperature: "Temperature"; case .processor: "Processor"; case .network: "Network speed"; case .todos: "To-dos left"; case .pet: "Notchi" } }
    static let leftOrder: [Slot] = [.event, .music, .weather, .date]
    static let rightOrder: [Slot] = [.recording, .timer, .minutes, .battery, .download, .claude, .bars, .game, .awake, .files, .temperature, .time]
}
struct SlotChoice: Codable, Equatable { var left = Slot.auto, right = Slot.auto, leftOrder = Slot.leftOrder, rightOrder = Slot.rightOrder }

// MARK: Modes

struct Triggers: Codable, Equatable {
    var on = false, apps: [String] = [], timed = false, from = 22 * 60, to = 7 * 60, days: [Int] = [1, 2, 3, 4, 5, 6, 7], wifi = "", power = ""   // power: "", "plugged", "battery"
    var isEmpty: Bool { apps.isEmpty && !timed && wifi.isEmpty && power.isEmpty }
}
struct Mode: Codable, Equatable, Identifiable {
    var id = UUID().uuidString, name = "Everyday", icon = "sun.max.fill", preset = "Everyday"
    var look = Look(), pages = Mode.pages([.home, .music, .timer, .calendar, .todos, .notes, .shelf, .clipboard, .tools, .downloads, .claude, .launcher, .switches, .convert, .stats, .mirror, .pet])
    var home: [[HomeBlock]] = [[.init(id: "a", kind: .music, size: .large), .init(id: "b", kind: .calendar, size: .medium), .init(id: "c", kind: .weather, size: .small)]]
    var slots = SlotChoice(), popups: [String: EventStyle] = [:], hideNames = false, awake = false, snapping = true, triggers = Triggers()
    /// Pages that keep a button in the bar; the others are behind "All". `allTabs` gives every page a button.
    var favorites: [Page] = [.home, .music, .timer, .shelf], allTabs = false
    /// Up to this many pages simply stay in the bar.
    static let few = 6
    /// Sizes that differ from 1: "page.music", "tabs", "closed", "drop", "snap".
    var sizes: [String: Double] = [:]
    func size(_ k: String) -> CGFloat { min(1.8, max(0.6, sizes[k] ?? 1)) }

    static func pages(_ on: [Page]) -> [PageItem] { on.map { .init(page: $0) } + Page.allCases.filter { !on.contains($0) }.map { .init(page: $0, on: false) } }
    func style(_ e: Event) -> EventStyle { popups[e.rawValue] ?? (e == .song || e == .privacy ? EventStyle(on: false) : EventStyle()) }
    var shown: [Page] { let p = pages.filter(\.on).map(\.page).filter { !(hideNames && [.clipboard, .notes, .todos].contains($0)) }; return p.isEmpty ? [.home] : p }

    private static func only(_ e: [Event], _ s: MeterStyle) -> [String: EventStyle] { Dictionary(uniqueKeysWithValues: Event.allCases.map { ($0.rawValue, EventStyle(on: e.contains($0), style: s)) }) }
    static let presets: [Mode] = {
        func b(_ k: BlockKind, _ s: BlockSize) -> HomeBlock { .init(id: k.rawValue, kind: k, size: s) }
        var gaming = Mode(id: "gaming", name: "Gaming", icon: "gamecontroller.fill", preset: "Gaming")
        gaming.look = Look.named("Black"); gaming.look.closedHeight = 24; gaming.look.click = true; gaming.look.accent = "#7CFF6B"
        gaming.pages = pages([.home, .music, .downloads, .stats, .switches, .timer]); gaming.home = [[b(.music, .large), b(.stats, .medium), b(.downloads, .medium)]]
        gaming.slots = .init(left: .game, right: .battery); gaming.popups = only([.volume, .brightness, .low, .meeting, .download], .pill); gaming.snapping = false
        gaming.triggers.apps = ["com.valvesoftware.steam.game"]
        var school = Mode(id: "school", name: "School", icon: "graduationcap.fill", preset: "School")
        school.look = Look.named("Paper"); school.pages = pages([.home, .timer, .notes, .calendar, .todos, .tools, .shelf, .convert, .clipboard])
        school.favorites = [.home, .timer, .notes, .todos]; school.home = [[b(.timer, .medium), b(.todos, .medium), b(.calendar, .medium)]]; school.popups = ["song": .init(on: false), "volume": .init(style: .bar), "brightness": .init(style: .bar)]
        var work = Mode(id: "work", name: "Work", icon: "briefcase.fill", preset: "Work")
        work.look = Look.named("Midnight"); work.look.font = .standard; work.pages = pages([.home, .calendar, .todos, .claude, .shelf, .timer, .notes, .clipboard, .tools, .convert, .downloads, .switches])
        work.favorites = [.home, .calendar, .todos, .shelf]; work.home = [[b(.calendar, .medium), b(.todos, .medium), b(.claude, .medium), b(.weather, .small)]]; work.popups = ["volume": .init(style: .slim), "brightness": .init(style: .slim)]
        var movie = Mode(id: "movie", name: "Movie", icon: "popcorn.fill", preset: "Movie")
        movie.look = Look.named("Black"); movie.look.closedHeight = 22; movie.look.click = true; movie.pages = pages([.home, .music, .switches, .timer]); movie.slots = .init(left: .time, right: .battery)
        movie.popups = only([.low, .volume, .brightness], .slim); movie.awake = true; movie.snapping = false
        var sleep = Mode(id: "sleep", name: "Sleep", icon: "moon.fill", preset: "Sleep")
        sleep.look = Look.named("Black"); sleep.look.text = "#E2A77A"; sleep.look.accent = "#E2A77A"; sleep.look.motion = .calm; sleep.pages = pages([.home, .timer, .music, .switches])
        sleep.home = [[b(.clock, .medium), b(.battery, .small), b(.pet, .small)]]; sleep.slots = .init(left: .time, right: .battery); sleep.popups = only([.low], .number); sleep.triggers.timed = true
        var show = Mode(id: "presenting", name: "Presenting", icon: "play.rectangle.fill", preset: "Presenting")
        show.look = Look.named("Black"); show.pages = pages([.home, .timer, .shelf, .switches]); show.home = [[b(.timer, .medium), b(.clock, .medium), b(.battery, .small)]]; show.slots = .init(left: .time, right: .timer)
        show.popups = only([.low, .volume, .brightness], .pill); show.hideNames = true; show.awake = true
        return [Mode(id: "everyday"), gaming, school, work, movie, sleep, show]
    }()
}

// MARK: Everything

enum Feature: String, Codable, CaseIterable { case levels, music, lyrics, lock, weather, calendar, todos, power, devices, clipboard, claude, downloads, steam, privacy, snap, drops
    var label: String { switch self { case .levels: "Volume and brightness"; case .music: "Music"; case .lyrics: "Lyrics"; case .lock: "Lock screen"; case .weather: "Weather"; case .calendar: "Calendar and meetings"; case .todos: "To-dos"; case .power: "Battery"; case .devices: "Bluetooth and drives"
        case .clipboard: "Clipboard history"; case .claude: "Claude Code"; case .downloads: "Downloads and app progress"; case .steam: "Steam"; case .privacy: "Camera and microphone lights"; case .snap: "Window snapping"; case .drops: "Open when dragging files" } } }
enum ScreenChoice: String, Codable, CaseIterable { case main, builtIn, pointer, all
    var label: String { switch self { case .main: "Main screen"; case .builtIn: "Built-in screen"; case .pointer: "Screen with the pointer"; case .all: "All screens" } } }

struct Config: Codable, Equatable {
    var version = 1, modes = Mode.presets, active = "everyday", off: [Feature] = []
    var screens = ScreenChoice.main, fullScreen = true, language = "", keys = true, shortcuts: [String: [Int]] = [:]
    var lowMarks = [20, 10, 5], meetingMinutes = 5, rainMinutes = 30
    var players: [String] = [], pinnedPlayer = "", playerButtonsOff: [String] = []                    // players switched off; the one to prefer
    var progressApps = ["com.blackmagic-design.DaVinciResolve", "com.blackmagic-design.DaVinciResolveLite", "com.apple.AppStore", "com.apple.dt.Xcode", "fr.handbrake.HandBrake"]
    var work = 25, rest = 5, longRest = 15, rounds = 4
    var launcher = ["/Applications/Safari.app", "/System/Applications/Notes.app", "/System/Applications/Photos.app", "/System/Applications/System Settings.app"]
    var clipMax = 30, clipIgnore: [String] = [], from = "USD", to = "EUR", amount = "100", colorFormat = "HEX", colors: [String] = []
    var translateFrom = "en", translateTo = "es", mirrorFlip = true, recordMic = false, awakeDisplay = true
    var lock = LockStyle()
    var petName = "Notchi", petColor = "#74B8FF", petHat = "none", petMoves = true
    var snapKeys = true, snapAssist = true, convertToShelf = true, convertQuality = 0.85
    // Only for this Mac, never exported.
    var custom: [Custom] = []
    var vault = "", jellyfin = "", spotifyClient = "", reminders = "", setupDone = false, setupStep = 0
    static let local = ["custom", "vault", "jellyfin", "spotifyClient", "reminders", "setupDone", "setupStep", "launcherLocal"]
    func has(_ f: Feature) -> Bool { !off.contains(f) }
}
