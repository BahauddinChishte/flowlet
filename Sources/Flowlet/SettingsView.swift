import SwiftUI
import AppKit
import UniformTypeIdentifiers
import Charts
import FlowletCore

enum SettingsTab: Hashable { case timer, sessions, progress, blocker, appearance, about }

@MainActor
final class SettingsNav: ObservableObject {
    @Published var tab: SettingsTab = .timer
}

private func durationText(_ seconds: Int) -> String {
    let m = seconds / 60
    return m >= 60 ? "\(m / 60)h \(m % 60)m" : "\(m) min"
}

/// Compact toolbar-style tab: no focus ring, a quiet highlight for hover and selection.
private struct SettingsTabButton: View {
    let title: String
    let symbol: String
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: symbol).font(.system(size: 14))
                Text(title).font(.system(size: 10.5, weight: selected ? .semibold : .regular))
            }
            .frame(minWidth: 64)
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
            .background(selected ? Color.primary.opacity(0.11) : (hovering ? Color.primary.opacity(0.05) : Color.clear),
                        in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .foregroundStyle(selected ? Color.primary : Color.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false) // no green keyboard-focus box on the first tab
        .onHover { hovering = $0 }
    }
}

struct SettingsView: View {
    @ObservedObject var settings: SettingsStore
    @ObservedObject var blocker: FocusBlocker
    @ObservedObject var stats: StatsStore
    @ObservedObject var nav: SettingsNav
    let model: AppModel
    @State private var newDomain = ""
    @State private var newAutoDomain = ""
    @State private var newQuote = ""
    @State private var newAuthor = ""
    @State private var launchAtLogin = LaunchAtLogin.isEnabled
    @State private var launchError: String?

    var body: some View {
        VStack(spacing: 0) {
            tabBar
            Divider()
            // Exactly one page is built at a time. (SwiftUI's TabView re-measures every tab on each update.)
            Group {
                switch nav.tab {
                case .timer: timerTab
                case .sessions: sessionsTab
                case .progress: progressTab
                case .blocker: blockerTab
                case .appearance: appearanceTab
                case .about: aboutTab
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 560, height: 656)
    }

    private let tabs: [(tab: SettingsTab, title: String, symbol: String)] = [
        (.timer, "Timer", "timer"), (.sessions, "Sessions", "list.bullet.rectangle"),
        (.progress, "Progress", "chart.bar.fill"), (.blocker, "Blocker", "hand.raised"),
        (.appearance, "Appearance", "paintpalette"), (.about, "About", "info.circle"),
    ]

    private var tabBar: some View {
        HStack(spacing: 2) {
            ForEach(tabs, id: \.tab) { item in
                SettingsTabButton(title: item.title, symbol: item.symbol, selected: nav.tab == item.tab) {
                    nav.tab = item.tab
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.top, 16) // clear of the title bar, which the content otherwise slides under
        .padding(.bottom, 8)
    }

    // MARK: Timer

    private var timerTab: some View {
        Form {
            Section("Session type") {
                Picker("Active", selection: $settings.activePresetID) {
                    ForEach(settings.presets) { Text($0.name).tag($0.id) }
                }
                Text("Create and customise session types, like Coding or Math, in the Sessions tab.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Durations for \(settings.activePreset.name)") {
                Stepper("Focus: \(settings.activePreset.focusMinutes) min", value: presetBinding(\.focusMinutes), in: 1...180)
                Stepper("Short break: \(settings.activePreset.shortBreakMinutes) min", value: presetBinding(\.shortBreakMinutes), in: 1...60)
                Stepper("Long break: \(settings.activePreset.longBreakMinutes) min", value: presetBinding(\.longBreakMinutes), in: 1...90)
                Stepper("Long break every \(settings.durations.sessionsBeforeLongBreak) sessions",
                        value: $settings.durations.sessionsBeforeLongBreak, in: 1...12)
            }
            Section("Flow") {
                Toggle("Start breaks automatically", isOn: $settings.durations.autoStartBreaks)
                Toggle("Start focus automatically after a break", isOn: $settings.durations.autoStartFocus)
            }
            Section("Focus sound") {
                Picker("Background sound", selection: $settings.ambient) {
                    ForEach(AmbientSound.allCases) { Text($0.rawValue).tag($0) }
                }
                .onChange(of: settings.ambient) { _ in if settings.ambient != .off { model.previewAmbient() } }
                LabeledContent("Volume") { Slider(value: $settings.ambientVolume, in: 0.05...1) }
                    .disabled(settings.ambient == .off)
                Toggle("Keep playing during breaks", isOn: $settings.ambientInBreaks)
                    .disabled(settings.ambient == .off)
                Text("Plays while a focus session is running. Generated on your Mac, no downloads.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Alerts") {
                Toggle("Play a sound when a session ends", isOn: $settings.soundEnabled)
                Picker("Completion sound", selection: $settings.completionSound) {
                    ForEach(CompletionSound.allCases) { Text($0.rawValue).tag($0) }
                }
                .disabled(!settings.soundEnabled)
                .onChange(of: settings.completionSound) { Chime.play($0) }
                Toggle("Show a notification", isOn: $settings.notificationsEnabled)
                HStack {
                    Toggle("Soft glow around the screen when a focus session ends", isOn: $settings.completionPulse)
                    Button("Preview") { AppModel.shared.previewCompletion() }
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: Appearance

    private let symbols = ["brain.head.profile", "bolt.fill", "flame.fill", "book.fill", "pencil.and.outline", "laptopcomputer",
                           "target", "moon.stars.fill", "leaf.fill", "cup.and.saucer.fill", "headphones", "music.note",
                           "heart.fill", "star.fill", "hourglass", "timer", "eye.fill", "figure.mind.and.body",
                           "sparkles", "graduationcap.fill", "hammer.fill", "paintbrush.fill", "terminal.fill", "lightbulb.fill"]

    private func colorBinding(_ keyPath: WritableKeyPath<Appearance, String>) -> Binding<Color> {
        Binding(get: { Color(hex: settings.appearance[keyPath: keyPath]) },
                set: { settings.appearance[keyPath: keyPath] = $0.hexString })
    }

    private var appearanceTab: some View {
        Form {
            Section("Menu bar") {
                Toggle("Show remaining time next to the menu bar icon", isOn: $settings.showMenuBarTime)
                Text("Off by default: macOS redraws the menu bar item every second to show it, which costs a little battery. The block and notch already show the time.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Notch") {
                Toggle("Show timer in the notch", isOn: $settings.notchMode)
                Picker("When collapsed", selection: $settings.appearance.notchStyle) {
                    ForEach(NotchStyle.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .disabled(!settings.notchMode)
                Picker("Left side shows", selection: $settings.appearance.notchLabel) {
                    ForEach(NotchLabel.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .disabled(!settings.notchMode || settings.appearance.notchStyle != .full)
                Toggle("Show time under the notch", isOn: $settings.appearance.notchShowsTime)
                    .disabled(!settings.notchMode || settings.appearance.notchStyle != .minimal)
                Picker("Pill progress", selection: $settings.appearance.pillProgress) {
                    ForEach(ProgressStyle.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .disabled(!settings.notchMode || settings.appearance.notchStyle != .pill)
                Toggle("Hide when no session is running", isOn: $settings.appearance.autoHideWhenIdle)
                    .disabled(!settings.notchMode)
                Text("Full shows the time and an icon beside the notch. Minimal only traces your progress around the notch's edge, so it covers no menu bar icons, and can show the time in a small pill below it. Time pill leaves the notch bare and shows just that pill, with progress as its border or as the pill filling up. Clicks pass straight through the pill. Hover either one to open the full timer with controls. On Macs without a notch it appears as a small pill at the top centre.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Block") {
                Toggle("Show floating block", isOn: $settings.blockVisible)
                Picker("Style", selection: $settings.appearance.style) {
                    ForEach(BlockStyle.allCases) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented)
                Picker("Progress", selection: $settings.appearance.progressStyle) {
                    ForEach(ProgressStyle.allCases) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented)
                LabeledContent("Size") {
                    Slider(value: $settings.appearance.scale, in: 0.7...1.8)
                }
                LabeledContent("Opacity") {
                    Slider(value: $settings.appearance.opacity, in: 0.3...1)
                }
                Toggle("Liquid Glass background", isOn: $settings.appearance.useGlass)
                    .disabled(!Platform.supportsGlass)
                if !Platform.supportsGlass {
                    Text("Requires macOS 26 or later. Using the standard frosted background.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Toggle("Show icon", isOn: $settings.appearance.showIcon)
                Toggle("Show time", isOn: $settings.appearance.showTime)
                Toggle("Show label", isOn: $settings.appearance.showLabel)
                Toggle("Hide when no session is running", isOn: $settings.appearance.autoHideWhenIdle)
                Toggle("Show on every Space and over full-screen apps", isOn: $settings.appearance.showOnAllSpaces)
                Button("Reset Position") { model.resetBlockPosition() }
            }
            Section("Colors") {
                Text("The focus color is set per session type in the Sessions tab.")
                    .font(.caption).foregroundStyle(.secondary)
                ColorPicker("Break", selection: colorBinding(\.breakColorHex), supportsOpacity: false)
                ColorPicker("Background", selection: colorBinding(\.backgroundHex), supportsOpacity: false)
                Button("Reset Background") { settings.appearance.backgroundHex = Appearance().backgroundHex }
                    .disabled(settings.appearance.backgroundHex == Appearance().backgroundHex)
            }
            Section("Icon") {
                Picker("Type", selection: $settings.appearance.iconKind) {
                    ForEach(IconKind.allCases) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented)
                switch settings.appearance.iconKind {
                case .symbol:
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 8), spacing: 6) {
                        ForEach(symbols, id: \.self) { name in
                            let selected = settings.appearance.symbolName == name
                            Button { settings.appearance.symbolName = name } label: {
                                Image(systemName: name).font(.system(size: 16))
                                    .frame(width: 36, height: 36)
                                    .background(selected ? Color.accentColor.opacity(0.25) : Color.primary.opacity(0.06),
                                                in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }.buttonStyle(.plain)
                        }
                    }
                    TextField("Any SF Symbol name", text: $settings.appearance.symbolName)
                case .emoji:
                    TextField("Emoji (press ⌃⌘Space for the picker)", text: $settings.appearance.emoji)
                case .image:
                    HStack {
                        Button("Choose Image…") { pickImage() }
                        if let p = settings.appearance.imagePath { Text(URL(fileURLWithPath: p).lastPathComponent).foregroundStyle(.secondary) }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func pickImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url,
              let path = IconImageCache.importImage(from: url) else { return }
        settings.appearance.imagePath = path
    }

    // MARK: Sessions

    private func presetBinding<T>(_ keyPath: WritableKeyPath<SessionPreset, T>) -> Binding<T> {
        Binding(get: { settings.activePreset[keyPath: keyPath] },
                set: { value in
                    if let i = settings.presets.firstIndex(where: { $0.id == settings.activePresetID }) {
                        settings.presets[i][keyPath: keyPath] = value
                    }
                })
    }

    private let presetColors = ["#7C6CF6", "#4C8DFF", "#2EC4B6", "#F5A623", "#FF5C8A", "#9B5DE5", "#34C77B", "#FF7A45"]

    private var sessionsTab: some View {
        Form {
            Section("Your sessions") {
                ForEach($settings.presets) { $p in
                    DisclosureGroup {
                        TextField("Name", text: $p.name)
                        ColorPicker("Color", selection: Binding(get: { Color(hex: p.colorHex) },
                                                               set: { p.colorHex = $0.hexString }),
                                    supportsOpacity: false)
                        TextField("SF Symbol (empty = use the default icon)",
                                  text: Binding(get: { p.symbol ?? "" }, set: { p.symbol = $0.isEmpty ? nil : $0 }))
                        Stepper("Focus: \(p.focusMinutes) min", value: $p.focusMinutes, in: 1...180)
                        Stepper("Short break: \(p.shortBreakMinutes) min", value: $p.shortBreakMinutes, in: 1...60)
                        Stepper("Long break: \(p.longBreakMinutes) min", value: $p.longBreakMinutes, in: 1...90)
                        Button("Delete Session", role: .destructive) { deletePreset(p.id) }
                            .disabled(settings.presets.count <= 1)
                    } label: {
                        HStack(spacing: 10) {
                            Button { settings.activePresetID = p.id } label: {
                                Image(systemName: p.id == settings.activePresetID ? "largecircle.fill.circle" : "circle")
                            }.buttonStyle(.plain)
                            Circle().fill(Color(hex: p.colorHex)).frame(width: 10, height: 10)
                            Text(p.name)
                            Spacer()
                            Text("\(p.focusMinutes)/\(p.shortBreakMinutes) min").foregroundStyle(.secondary).font(.caption)
                        }
                    }
                }
                Button("Add Session") {
                    let color = presetColors[settings.presets.count % presetColors.count]
                    let new = SessionPreset(name: "New Session", symbol: nil, colorHex: color)
                    settings.presets.append(new)
                }
            }
            Section {
                Text("The selected session sets the timer lengths, color and label. Start one from the menu bar (Start Session) or with ⌃⌥1 to ⌃⌥9, in the order shown here. Progress is tracked per session type.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func deletePreset(_ id: UUID) {
        guard settings.presets.count > 1 else { return }
        settings.presets.removeAll { $0.id == id }
        if settings.activePresetID == id { settings.activePresetID = settings.presets[0].id }
    }

    // MARK: Progress

    private var progressTab: some View {
        let today = stats.today
        return Form {
            Section("Today") {
                LabeledContent("Sessions", value: "\(today.sessions)")
                LabeledContent("Focus time", value: durationText(today.seconds))
                LabeledContent("Day streak", value: "\(stats.streak)")
                LabeledContent("All time", value: durationText(stats.totalSeconds))
            }
            Section("Last 7 days") {
                Chart(stats.lastSevenDays) { d in
                    BarMark(x: .value("Day", d.day, unit: .day), y: .value("Minutes", d.seconds / 60))
                        .foregroundStyle(Color(hex: settings.activePreset.colorHex))
                        .cornerRadius(4)
                }
                .chartXAxis { AxisMarks(values: .stride(by: .day)) { _ in AxisValueLabel(format: .dateTime.weekday(.narrow)) } }
                .frame(height: 140)
            }
            Section("By session type (last 7 days)") {
                let rows = stats.lastSevenBreakdown
                if rows.isEmpty {
                    Text("No sessions yet. Finish one and it shows up here.").foregroundStyle(.secondary)
                } else {
                    ForEach(rows, id: \.label) { LabeledContent($0.label, value: durationText($0.seconds)) }
                }
            }
            Section("Your data") {
                Text("Saved only on this Mac, as a plain file you own. No account, no server.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button("Export CSV…") { exportCSV() }
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([stats.fileURL]) }
                    Spacer()
                    Button("Erase All Progress…", role: .destructive) { confirmErase() }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func exportCSV() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "flowlet-progress.csv"
        panel.allowedContentTypes = [.commaSeparatedText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? stats.csv().write(to: url, atomically: true, encoding: .utf8)
    }

    private func confirmErase() {
        let alert = NSAlert()
        alert.messageText = "Erase all progress?"
        alert.informativeText = "This permanently deletes your saved sessions and streak. It can't be undone."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Erase")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn { stats.eraseAll() }
    }

    // MARK: Blocker

    private let suggestions = ["x.com", "twitter.com", "tiktok.com", "youtube.com", "reddit.com", "linkedin.com",
                               "snapchat.com", "messenger.com", "netflix.com", "twitch.tv"]

    private func addDomain(_ raw: String) {
        guard let d = DomainMatcher.normalize(raw), !settings.blocker.domains.contains(d) else { return }
        settings.blocker.domains.append(d)
    }

    private func appName(_ id: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return id }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    private var locked: Bool { settings.strictMode && blocker.sessionActive }

    private func addQuote() {
        let t = newQuote.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        settings.quotes.custom.append(Quote(text: t, author: newAuthor.trimmingCharacters(in: .whitespacesAndNewlines)))
        newQuote = ""; newAuthor = ""
    }

    private var blockerTab: some View {
        Form {
            Section {
                Toggle("Block distracting sites and apps during focus sessions", isOn: $settings.blocker.enabled)
                    .disabled(locked)
                Text("Active during a focus session, including while it is paused, so pausing is not a way around it. Breaks are free.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Strict mode") {
                Toggle("Make it hard to quit during a focus session", isOn: $settings.strictMode)
                    .disabled(locked)
                Text("Quit, Skip and Reset ask you to wait \(StrictMode.confirmSeconds) seconds and confirm that you're ending the session early. If Flowlet is force-quit, it reopens on its own and the session carries on. While a session runs, the blocker settings below are locked; you can still add sites.")
                    .font(.caption).foregroundStyle(.secondary)
                if locked {
                    Label("Locked until this focus session ends", systemImage: "lock.fill")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Blocked websites") {
                ForEach(settings.blocker.domains, id: \.self) { d in
                    HStack {
                        Text(d)
                        Spacer()
                        Button { settings.blocker.domains.removeAll { $0 == d } } label: {
                            Image(systemName: "minus.circle.fill")
                        }.buttonStyle(.plain).foregroundStyle(.secondary).disabled(locked)
                    }
                }
                HStack {
                    TextField("Add a site", text: $newDomain, prompt: Text("Add a site, e.g. reddit.com")).labelsHidden()
                        .onSubmit { addDomain(newDomain); newDomain = "" }
                    Button("Add") { addDomain(newDomain); newDomain = "" }
                        .disabled(DomainMatcher.normalize(newDomain) == nil)
                }
                let open = suggestions.filter { !settings.blocker.domains.contains($0) }
                if !open.isEmpty {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 6)], alignment: .leading, spacing: 6) {
                        ForEach(open, id: \.self) { d in
                            Button("+ \(d)") { addDomain(d) }.controlSize(.small)
                        }
                    }
                }
            }
            Section("Blocked apps (hidden while focusing)") {
                ForEach(settings.blocker.appBundleIDs, id: \.self) { id in
                    HStack {
                        Text(appName(id))
                        Spacer()
                        Button { settings.blocker.appBundleIDs.removeAll { $0 == id } } label: {
                            Image(systemName: "minus.circle.fill")
                        }.buttonStyle(.plain).foregroundStyle(.secondary).disabled(locked)
                    }
                }
                Button("Add App…") { pickApp() }
            }
            Section("Allowed passes") {
                Stepper("Passes per day: \(settings.blocker.passesPerDay)", value: $settings.blocker.passesPerDay, in: 0...10)
                    .disabled(locked)
                Stepper("Each pass lasts \(settings.blocker.passMinutes) min", value: $settings.blocker.passMinutes, in: 5...120, step: 5)
                    .disabled(locked)
                Text("Passes left today: \(blocker.passesLeft). Use one from the menu bar or the button on the blocked page, e.g. when you need Facebook for study.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Block page") {
                Toggle("Show a quote on the blocked page", isOn: $settings.quotes.enabled)
                Toggle("Include built-in quotes (Seneca, Marcus Aurelius, Epictetus, builders)", isOn: $settings.quotes.useBuiltIn)
                    .disabled(!settings.quotes.enabled)
                ForEach(settings.quotes.custom) { q in
                    HStack {
                        Text("\u{201C}\(q.text)\u{201D}" + (q.author.isEmpty ? "" : " \u{2014} \(q.author)"))
                            .font(.callout).lineLimit(2)
                        Spacer()
                        Button(role: .destructive) { settings.quotes.custom.removeAll { $0.id == q.id } } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                    }
                }
                TextField("Quote", text: $newQuote, prompt: Text("Add your own quote or reminder"), axis: .vertical)
                    .labelsHidden().lineLimit(1...4)
                    .onSubmit(addQuote)
                HStack {
                    TextField("Author", text: $newAuthor, prompt: Text("Author (optional)")).labelsHidden()
                        .onSubmit(addQuote)
                    Button("Add Quote", action: addQuote)
                        .disabled(newQuote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                Button("Preview Block Page") { blocker.preview() }
            }
            Section("Auto-start focus") {
                Toggle("Open Flowlet when I log in", isOn: Binding(
                    get: { launchAtLogin },
                    set: { on in
                        do { try LaunchAtLogin.set(on); launchError = nil } catch { launchError = error.localizedDescription }
                        launchAtLogin = LaunchAtLogin.isEnabled
                    }))
                Text("Flowlet has to be running to notice you opening Claude or a site, so keep this on for auto-start to be dependable. It sits idle using almost no power.")
                    .font(.caption).foregroundStyle(.secondary)
                if LaunchAtLogin.needsApproval {
                    Label("macOS needs your approval.", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Button("Open Login Items Settings") { LaunchAtLogin.openSystemSettings() }
                }
                if let launchError {
                    Text(launchError).font(.caption).foregroundStyle(.red)
                }
                Toggle("Start a focus session when I open these apps or sites", isOn: $settings.autoStart.enabled)
                Text("So the blocker is already on when you start learning with Claude, ChatGPT or Gemini, and you can't forget. Pause or reset any time; it won't restart for a while afterwards.")
                    .font(.caption).foregroundStyle(.secondary)
                if settings.autoStart.enabled {
                    ForEach(settings.autoStart.domains, id: \.self) { d in
                        HStack {
                            Image(systemName: "globe").foregroundStyle(.secondary)
                            Text(d)
                            Spacer()
                            Button { settings.autoStart.domains.removeAll { $0 == d } } label: {
                                Image(systemName: "minus.circle.fill")
                            }.buttonStyle(.plain).foregroundStyle(.secondary)
                        }
                    }
                    HStack {
                        TextField("Add a site", text: $newAutoDomain, prompt: Text("Add a site, e.g. perplexity.ai")).labelsHidden()
                            .onSubmit { addAutoDomain() }
                        Button("Add") { addAutoDomain() }
                            .disabled(DomainMatcher.normalize(newAutoDomain) == nil)
                    }
                    ForEach(settings.autoStart.appBundleIDs, id: \.self) { id in
                        HStack {
                            Image(systemName: "app").foregroundStyle(.secondary)
                            Text(appName(id))
                            Spacer()
                            Button { settings.autoStart.appBundleIDs.removeAll { $0 == id } } label: {
                                Image(systemName: "minus.circle.fill")
                            }.buttonStyle(.plain).foregroundStyle(.secondary)
                        }
                    }
                    Button("Add App…") { pickAutoApp() }
                    Stepper("Wait \(settings.autoStart.cooldownMinutes) min before auto-starting again",
                            value: $settings.autoStart.cooldownMinutes, in: 5...120, step: 5)
                }
            }
            if blocker.needsAutomationPermission {
                Section {
                    Label("Flowlet needs permission to read your browser's current tab.", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Button("Open Automation Settings") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
                    }
                }
            }
            Section {
                Text("Works in Safari, Chrome, Brave, Edge, Arc and Vivaldi. macOS asks once per browser to allow control. Firefox can't be scripted, so it isn't covered.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func addAutoDomain() {
        guard let d = DomainMatcher.normalize(newAutoDomain), !settings.autoStart.domains.contains(d) else { return }
        settings.autoStart.domains.append(d)
        newAutoDomain = ""
    }

    private func pickAutoApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK, let url = panel.url, let id = Bundle(url: url)?.bundleIdentifier,
              !settings.autoStart.appBundleIDs.contains(id) else { return }
        settings.autoStart.appBundleIDs.append(id)
    }

    private func pickApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK, let url = panel.url, let id = Bundle(url: url)?.bundleIdentifier,
              !settings.blocker.appBundleIDs.contains(id) else { return }
        settings.blocker.appBundleIDs.append(id)
    }

    // MARK: About

    private var aboutTab: some View {
        Form {
            Section("Shortcuts") {
                LabeledContent("Show / hide block", value: "⌃⌥F")
                LabeledContent("Start / pause", value: "⌃⌥Space")
                LabeledContent("Start session type 1–9", value: "⌃⌥1 … ⌃⌥9")
                LabeledContent("Open Settings", value: "⌃⌥,")
                LabeledContent("On the block", value: "Click = start/pause · Drag = move · Right-click = menu")
            }
            Section {
                Button("Quit Flowlet", role: .destructive) { NSApp.terminate(nil) }
            }
            Section("Flowlet") {
                Text("Free and open source. No account, no tracking, no network. Your settings and stats stay on this Mac.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
