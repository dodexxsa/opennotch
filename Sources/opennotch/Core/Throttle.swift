import AppKit

/// Runs work at once, then at most once per gap, and always the latest request last. Keeps sliders from redoing everything on every step.
@MainActor final class Throttle {
    let gap: Double
    private var last = -Double.infinity, next: (() -> Void)?
    init(_ gap: Double) { self.gap = gap }
    func run(_ work: @escaping () -> Void) {
        if next != nil { next = work; return }
        let wait = last + gap - ProcessInfo.processInfo.systemUptime
        if wait <= 0 { last = ProcessInfo.processInfo.systemUptime; work(); return }
        next = work
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { self.flush() }
    }
    private func flush() { guard let w = next else { return }; next = nil; last = ProcessInfo.processInfo.systemUptime; w() }
}

/// Every sound opennotch makes goes through here, so test runs stay silent.
@MainActor enum Chime {
    static let silent = Snapshot.asked || CommandLine.arguments.contains("--checks")
    static var played = 0
    static func play(_ name: String) { guard !silent else { return }; played += 1; NSSound(named: name)?.play() }
    static func beep() { if !silent { NSSound.beep() } }
}
