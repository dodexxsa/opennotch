import SwiftUI

/// One instance of everything. Views receive services through the environment (see `inject`).
@MainActor final class AppModel {
    static let shared = AppModel()
    let notch = NotchState(), spotify = PlayerService(), lyrics = LyricsService(), timer = TimerService()
    let calendar = CalendarService(), weather = WeatherService(), shelf = ShelfService(), levels = LevelsService()
    let power = PowerService(), devices = DevicesService(), clipboard = ClipboardService(), claude = ClaudeService()
    let tools = ScreenTools(), rates = Rates(), notes = Notes(), todos = Todos(), awake = Awake(), stats = Stats(), convert = ConvertQueue()
    let downloads = Downloads(), steam = Steam(), appProgress = AppProgress(), snap = Snapping(), keys = HotKeys()
    let focus = FocusService(), privacy = PrivacyWatch(), meetings = Meetings(), rain = RainAlert(), pet = PetService(), automation = Automation(), customs = Customs()
    lazy var lock = LockScreenController(model: self)
    /// Set by the notch window, which keeps its hover area the same size as the closed notch.
    var layoutChanged: () -> Void = {}, settingsChanged: () -> Void = {}
    /// The screen the notch is on.
    var screen: NSScreen { let i = screenIndex; return NSScreen.screens.indices.contains(i) ? NSScreen.screens[i] : NSScreen.main ?? NSScreen.screens[0] }
    var screenIndex = 0
    private let pace = Throttle(0.1)
    private var keysSeen: [String] = [], lockSeen = LockStyle(), lockOn = true

    func start() {
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.25) // never wait long for another app that hangs
        timer.start(); focus.start(timer, notch: notch); lyrics.start(spotify: spotify); shelf.start(notch: notch)
        meetings.start(calendar, notch: notch); rain.start(weather, notch: notch); lock.start()
        keys.run = { [weak self] a in self?.pressed(a) }
        spotify.start(); levels.start(notch: notch); power.start(notch: notch); devices.start(notch: notch); clipboard.start(); claude.start(notch: notch)
        Prefs.shared.onChange.append { [weak self] old in self?.pace.run { self?.settle() }; if old.meetingMinutes != Prefs.shared.c.meetingMinutes { self?.meetings.plan() }; if old.rainMinutes != Prefs.shared.c.rainMinutes { self?.rain.plan() } }
        settle(); if !Snapshot.asked { automation.start(self); customs.start(power, notch: notch) }
    }
    /// Makes every service match the settings. Off means off: no watcher, no timer. Calling it again changes nothing.
    func settle() {
        let c = Prefs.shared.c, m = Prefs.shared.mode, live = !Snapshot.asked, ax = AXIsProcessTrusted()
        calendar.set(on: c.has(.calendar)); weather.set(on: c.has(.weather)); todos.start()
        shelf.set(drops: c.has(.drops)); lyrics.enabled = c.has(.lyrics); if lockSeen != c.lock || lockOn != c.has(.lock) { lockSeen = c.lock; lockOn = c.has(.lock); lock.featureChanged() }
        levels.set(on: c.has(.levels) && live); power.set(on: c.has(.power) && live); devices.set(on: c.has(.devices) && live); clipboard.set(on: c.has(.clipboard) && live); claude.set(on: c.has(.claude) && live)
        // macOS asks before an app may look into Downloads, so wait until setup is done or the person allowed it there.
        downloads.set(on: c.has(.downloads) && live && (c.setupDone || UserDefaults.standard.bool(forKey: "askedDownloads")))
        steam.set(on: c.has(.steam) && live, downloads: downloads); appProgress.set(on: c.has(.downloads) && live && ax && !c.progressApps.isEmpty, downloads: downloads)
        privacy.set(on: c.has(.privacy) && live, notch: notch); snap.set(on: c.has(.snap) && m.snapping && live && ax, notch: notch)
        if live { awake.follow(m) }
        let k = [c.keys, c.has(.snap), c.snapKeys, m.snapping].map { "\($0)" } + c.shortcuts.map { "\($0)" }.sorted(); if k != keysSeen { keysSeen = k; keys.settle() }
        if !Prefs.shared.pages.contains(notch.page) { notch.page = Prefs.shared.pages[0] }
        settingsChanged()
    }
    private func pressed(_ a: HotKeys.Act) {
        switch a {
        case .open: if notch.mode == .open { notch.holdOpen = false; notch.close() } else { notch.open() }
        case .tools: notch.open(.tools); case .clipboard: notch.open(.clipboard); case .notes: notch.open(.notes)
        case .left: snap.key(.left); case .right: snap.key(.right); case .up: snap.key(.up); case .down: snap.key(.down) }
    }
}
extension View {
    @MainActor func inject(_ m: AppModel) -> some View {
        environmentObject(m.notch).environmentObject(m.spotify).environmentObject(m.lyrics).environmentObject(m.timer)
            .environmentObject(m.calendar).environmentObject(m.weather).environmentObject(m.shelf).environmentObject(m.levels)
            .environmentObject(m.power).environmentObject(m.clipboard).environmentObject(m.claude).environmentObject(Prefs.shared)
            .injectTools(m)
    }
    @MainActor private func injectTools(_ m: AppModel) -> some View {
        environmentObject(m.tools).environmentObject(m.rates).environmentObject(m.notes).environmentObject(m.todos).environmentObject(m.awake).environmentObject(m.stats)
            .environmentObject(m.convert).environmentObject(m.downloads).environmentObject(m.steam).environmentObject(m.snap).environmentObject(m.focus).environmentObject(m.privacy).environmentObject(m.pet)
    }
}
