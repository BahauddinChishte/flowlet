import SwiftUI
import AppKit
import FlowletCore

enum IconKind: String, Codable, CaseIterable, Identifiable {
    case symbol = "Symbol", emoji = "Emoji", image = "Image"
    var id: String { rawValue }
}

enum NotchLabel: String, Codable, CaseIterable, Identifiable {
    case icon = "Icon", sessionName = "Session name"
    var id: String { rawValue }
}

/// How the notch looks when it isn't hovered. Hovering always opens the full panel.
enum NotchStyle: String, Codable, CaseIterable, Identifiable {
    /// Icon (or session name) and the time on wings beside the notch.
    case full = "Full"
    /// Only a thin progress line traced around the notch's edge.
    case minimal = "Minimal"
    /// Nothing around the notch: a small time pill below it, its border filling with progress.
    case pill = "Time pill"
    var id: String { rawValue }
}

enum ProgressStyle: String, Codable, CaseIterable, Identifiable {
    case fill = "Fill", border = "Border"
    var id: String { rawValue }
}

enum BlockStyle: String, Codable, CaseIterable, Identifiable {
    case capsule = "Capsule", ring = "Ring", pill = "Pill", minimal = "Minimal"
    var id: String { rawValue }
}

/// Everything the user can customise about the floating block.
struct Appearance: Codable, Equatable {
    var style: BlockStyle = .capsule
    /// Fill = the card fills with the progress color as time passes; Border = an outline completes.
    var progressStyle: ProgressStyle = .fill
    var iconKind: IconKind = .symbol
    var symbolName = "brain.head.profile"
    var emoji = "🎯"
    var imagePath: String?
    var focusColorHex = "#7C6CF6"
    var breakColorHex = "#2EC4B6"
    var scale = 1.0
    var opacity = 1.0
    var showIcon = true
    var showTime = true
    var showLabel = true
    var autoHideWhenIdle = false
    var showOnAllSpaces = true
    /// macOS 26+ Liquid Glass surface; off (or unavailable) falls back to the frosted material.
    var useGlass = true
    /// Base tint of the block. Keeps the same dark look on any wallpaper or window behind it.
    var backgroundHex = "#14131F"
    /// What the notch shows on its left side.
    var notchLabel: NotchLabel = .icon
    /// What the notch shows while collapsed.
    var notchStyle: NotchStyle = .full
    /// Minimal style: a small time pill hanging just below the notch.
    var notchShowsTime = false
    /// Time-pill style: progress as a border around the pill, or as the pill filling up.
    var pillProgress: ProgressStyle = .border

    init() {}

    /// Tolerant decoding: fields added in later versions fall back to defaults instead of
    /// discarding the user's saved customisation.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Appearance()
        style = try c.decodeIfPresent(BlockStyle.self, forKey: .style) ?? d.style
        progressStyle = try c.decodeIfPresent(ProgressStyle.self, forKey: .progressStyle) ?? d.progressStyle
        iconKind = try c.decodeIfPresent(IconKind.self, forKey: .iconKind) ?? d.iconKind
        symbolName = try c.decodeIfPresent(String.self, forKey: .symbolName) ?? d.symbolName
        emoji = try c.decodeIfPresent(String.self, forKey: .emoji) ?? d.emoji
        imagePath = try c.decodeIfPresent(String.self, forKey: .imagePath)
        focusColorHex = try c.decodeIfPresent(String.self, forKey: .focusColorHex) ?? d.focusColorHex
        breakColorHex = try c.decodeIfPresent(String.self, forKey: .breakColorHex) ?? d.breakColorHex
        scale = try c.decodeIfPresent(Double.self, forKey: .scale) ?? d.scale
        opacity = try c.decodeIfPresent(Double.self, forKey: .opacity) ?? d.opacity
        showIcon = try c.decodeIfPresent(Bool.self, forKey: .showIcon) ?? d.showIcon
        showTime = try c.decodeIfPresent(Bool.self, forKey: .showTime) ?? d.showTime
        showLabel = try c.decodeIfPresent(Bool.self, forKey: .showLabel) ?? d.showLabel
        autoHideWhenIdle = try c.decodeIfPresent(Bool.self, forKey: .autoHideWhenIdle) ?? d.autoHideWhenIdle
        showOnAllSpaces = try c.decodeIfPresent(Bool.self, forKey: .showOnAllSpaces) ?? d.showOnAllSpaces
        useGlass = try c.decodeIfPresent(Bool.self, forKey: .useGlass) ?? d.useGlass
        backgroundHex = try c.decodeIfPresent(String.self, forKey: .backgroundHex) ?? d.backgroundHex
        notchLabel = try c.decodeIfPresent(NotchLabel.self, forKey: .notchLabel) ?? d.notchLabel
        notchStyle = try c.decodeIfPresent(NotchStyle.self, forKey: .notchStyle) ?? d.notchStyle
        notchShowsTime = try c.decodeIfPresent(Bool.self, forKey: .notchShowsTime) ?? d.notchShowsTime
        pillProgress = try c.decodeIfPresent(ProgressStyle.self, forKey: .pillProgress) ?? d.pillProgress
    }
}

extension View {
    /// The block's surface: Liquid Glass when enabled and supported, otherwise a frosted material
    /// under a solid tint, so it looks the same over white pages and dark ones alike.
    @ViewBuilder
    func blockSurface<S: Shape>(_ shape: S, glass: Bool, tint: Color) -> some View {
        if glass, #available(macOS 26, *) {
            self.glassEffect(.regular.tint(tint.opacity(0.45)), in: shape)
        } else {
            self.background {
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    shape.fill(tint.opacity(0.78))
                }
            }
        }
    }
}

enum Platform {
    static var supportsGlass: Bool {
        if #available(macOS 26, *) { return true } else { return false }
    }
}

enum BlockMetrics {
    /// Transparent padding around the block so its shadow is never clipped.
    static let margin: CGFloat = 20

    static func contentSize(_ style: BlockStyle, scale: Double) -> CGSize {
        let base: CGSize
        switch style {
        case .capsule: base = CGSize(width: 290, height: 52)
        case .ring: base = CGSize(width: 112, height: 112)
        case .pill: base = CGSize(width: 172, height: 56)
        case .minimal: base = CGSize(width: 156, height: 64)
        }
        return CGSize(width: base.width * scale, height: base.height * scale)
    }

    static func panelSize(_ style: BlockStyle, scale: Double) -> CGSize {
        let c = contentSize(style, scale: scale)
        return CGSize(width: c.width + margin * 2, height: c.height + margin * 2)
    }
}

extension Color {
    init(hex: String) {
        var value: UInt64 = 0
        Scanner(string: hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))).scanHexInt64(&value)
        self.init(.sRGB,
                  red: Double((value >> 16) & 0xFF) / 255,
                  green: Double((value >> 8) & 0xFF) / 255,
                  blue: Double(value & 0xFF) / 255)
    }

    var hexString: String {
        let c = NSColor(self).usingColorSpace(.sRGB) ?? .systemRed
        return String(format: "#%02X%02X%02X",
                      Int((c.redComponent * 255).rounded()),
                      Int((c.greenComponent * 255).rounded()),
                      Int((c.blueComponent * 255).rounded()))
    }
}

/// Quotes shown on the blocked-site page.
struct QuoteConfig: Codable, Equatable {
    var enabled = true
    var useBuiltIn = true
    var custom: [Quote] = []

    var pool: [Quote] { (useBuiltIn ? QuoteLibrary.builtIn : []) + custom }
}

/// Opening one of these apps or sites starts a focus session on its own (opt-in).
struct AutoStartConfig: Codable, Equatable {
    var enabled = false
    var appBundleIDs = ["com.anthropic.claudefordesktop", "com.openai.chat", "com.openai.codex", "com.google.GeminiMacOS"]
    var domains = ["claude.ai", "chatgpt.com", "gemini.google.com"]
    /// After a session ends or is stopped, wait this long before auto-starting again.
    var cooldownMinutes = 15
}

/// A named kind of session ("Coding", "Math", "Passion Project") with its own look and lengths.
struct SessionPreset: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    /// SF Symbol shown instead of the global icon (when the icon type is Symbol). nil = global icon.
    var symbol: String?
    var colorHex: String
    var focusMinutes = 25
    var shortBreakMinutes = 5
    var longBreakMinutes = 15

    static let defaults: [SessionPreset] = [
        SessionPreset(name: "Focus", symbol: nil, colorHex: "#7C6CF6"),
        SessionPreset(name: "Coding", symbol: "chevron.left.forwardslash.chevron.right", colorHex: "#4C8DFF",
                      focusMinutes: 50, shortBreakMinutes: 10, longBreakMinutes: 20),
        SessionPreset(name: "Math", symbol: "function", colorHex: "#F5A623"),
        SessionPreset(name: "Passion Project", symbol: "heart.fill", colorHex: "#FF5C8A",
                      focusMinutes: 45, shortBreakMinutes: 10, longBreakMinutes: 20),
    ]
}

/// Persisted user preferences. Plain UserDefaults: no account, no network.
@MainActor
final class SettingsStore: ObservableObject {
    private let defaults = UserDefaults.standard

    @Published var appearance: Appearance { didSet { save(appearance, "appearance") } }
    @Published var durations: DurationConfig { didSet { save(durations, "durations") } }
    @Published var presets: [SessionPreset] { didSet { save(presets, "presets") } }
    @Published var activePresetID: UUID { didSet { defaults.set(activePresetID.uuidString, forKey: "activePreset") } }
    @Published var ambient: AmbientSound { didSet { defaults.set(ambient.rawValue, forKey: "ambient") } }
    @Published var ambientVolume: Double { didSet { defaults.set(ambientVolume, forKey: "ambientVolume") } }
    @Published var ambientInBreaks: Bool { didSet { defaults.set(ambientInBreaks, forKey: "ambientInBreaks") } }
    @Published var completionSound: CompletionSound { didSet { defaults.set(completionSound.rawValue, forKey: "completionSound") } }
    @Published var autoStart: AutoStartConfig { didSet { save(autoStart, "autoStart") } }
    @Published var blocker: BlockerConfig { didSet { save(blocker, "blocker") } }
    @Published var quotes: QuoteConfig { didSet { save(quotes, "quotes") } }
    @Published var strictMode: Bool { didSet { defaults.set(strictMode, forKey: "strictMode") } }
    @Published var completionPulse: Bool { didSet { defaults.set(completionPulse, forKey: "completionPulse") } }
    @Published var showMenuBarTime: Bool { didSet { defaults.set(showMenuBarTime, forKey: "showMenuBarTime") } }
    @Published var notchMode: Bool { didSet { defaults.set(notchMode, forKey: "notchMode") } }
    @Published var blockVisible: Bool { didSet { defaults.set(blockVisible, forKey: "blockVisible") } }
    @Published var soundEnabled: Bool { didSet { defaults.set(soundEnabled, forKey: "soundEnabled") } }
    @Published var notificationsEnabled: Bool { didSet { defaults.set(notificationsEnabled, forKey: "notificationsEnabled") } }

    init() {
        appearance = Self.load("appearance") ?? Appearance()
        durations = Self.load("durations") ?? DurationConfig()
        let loaded: [SessionPreset] = Self.load("presets") ?? []
        let list = loaded.isEmpty ? SessionPreset.defaults : loaded
        presets = list
        activePresetID = defaults.string(forKey: "activePreset").flatMap(UUID.init(uuidString:))
            .flatMap { id in list.contains { $0.id == id } ? id : nil } ?? list[0].id
        ambient = AmbientSound(rawValue: defaults.string(forKey: "ambient") ?? "") ?? .off
        ambientVolume = defaults.object(forKey: "ambientVolume") as? Double ?? 0.5
        ambientInBreaks = defaults.bool(forKey: "ambientInBreaks")
        completionSound = CompletionSound(rawValue: defaults.string(forKey: "completionSound") ?? "") ?? .glass
        autoStart = Self.load("autoStart") ?? AutoStartConfig()
        blocker = Self.load("blocker") ?? BlockerConfig()
        quotes = Self.load("quotes") ?? QuoteConfig()
        strictMode = defaults.object(forKey: "strictMode") as? Bool ?? true
        completionPulse = defaults.object(forKey: "completionPulse") as? Bool ?? true
        showMenuBarTime = defaults.bool(forKey: "showMenuBarTime")
        notchMode = defaults.bool(forKey: "notchMode")
        blockVisible = defaults.object(forKey: "blockVisible") as? Bool ?? true
        soundEnabled = defaults.object(forKey: "soundEnabled") as? Bool ?? true
        notificationsEnabled = defaults.object(forKey: "notificationsEnabled") as? Bool ?? true
    }

    var activePreset: SessionPreset { presets.first { $0.id == activePresetID } ?? presets.first ?? SessionPreset.defaults[0] }

    /// Global flow settings with the active session type's lengths applied.
    static func effectiveDurations(_ base: DurationConfig, presets: [SessionPreset], activeID: UUID) -> DurationConfig {
        var d = base
        if let p = presets.first(where: { $0.id == activeID }) ?? presets.first {
            d.focusMinutes = p.focusMinutes
            d.shortBreakMinutes = p.shortBreakMinutes
            d.longBreakMinutes = p.longBreakMinutes
        }
        return d
    }

    /// Appearance with the active session's color (and icon, if it has one) applied.
    var effectiveAppearance: Appearance {
        var a = appearance
        let p = activePreset
        a.focusColorHex = p.colorHex
        if a.iconKind == .symbol, let sym = p.symbol, !sym.isEmpty { a.symbolName = sym }
        return a
    }

    private func save<T: Encodable>(_ value: T, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: key) }
    }

    private static func load<T: Decodable>(_ key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }
}

/// Completed focus sessions, saved as plain JSON in Application Support. Local only, no server.
@MainActor
final class StatsStore: ObservableObject {
    struct Day { var sessions = 0; var seconds = 0 }

    @Published private(set) var entries: [FocusEntry]
    let fileURL: URL

    init() {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = base.appendingPathComponent("Flowlet", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("sessions.json")
        fileURL = url

        var loaded: [FocusEntry] = []
        if let data = try? Data(contentsOf: url) {
            let dec = JSONDecoder()
            dec.dateDecodingStrategy = .iso8601
            if let decoded = try? dec.decode([FocusEntry].self, from: data) {
                loaded = decoded
            } else {
                // Never overwrite something we couldn't read: keep a copy first.
                try? fm.copyItem(at: url, to: dir.appendingPathComponent("sessions.unreadable-\(Int(Date().timeIntervalSince1970)).json"))
            }
        }
        entries = loaded
    }

    var today: Day {
        let cal = Calendar.current
        let mine = entries.filter { cal.isDateInToday($0.end) }
        return Day(sessions: mine.count, seconds: mine.reduce(0) { $0 + $1.seconds })
    }

    var streak: Int { Stats.streak(entries) }
    var lastSevenDays: [DayTotal] { Stats.dailyTotals(entries, days: 7) }
    var lastSevenBreakdown: [(label: String, seconds: Int)] {
        let start = Calendar.current.date(byAdding: .day, value: -6, to: Calendar.current.startOfDay(for: Date())) ?? Date()
        return Stats.breakdown(entries, since: start)
    }
    var totalSeconds: Int { entries.reduce(0) { $0 + $1.seconds } }

    func addFocusSession(seconds: TimeInterval, label: String) {
        entries.append(FocusEntry(end: Date(), seconds: Int(seconds), label: label))
        save()
    }

    func eraseAll() {
        entries = []
        save()
    }

    func csv() -> String {
        let f = ISO8601DateFormatter()
        let rows = entries.map { "\(f.string(from: $0.end)),\($0.seconds / 60),\"\($0.label.replacingOccurrences(of: "\"", with: "\"\""))\"" }
        return (["completed_at,minutes,session"] + rows).joined(separator: "\n") + "\n"
    }

    private func save() {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(entries) { try? data.write(to: fileURL, options: .atomic) }
    }
}
