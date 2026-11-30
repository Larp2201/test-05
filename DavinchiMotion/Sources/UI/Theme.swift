import SwiftUI

// MARK: - App settings

enum AccentOption: String, CaseIterable, Identifiable {
    case ember, resolve, ocean, mint, violet, rose, gold

    var id: String { rawValue }

    var title: String {
        switch self {
        case .ember: return "Ember"
        case .resolve: return "Red"
        case .ocean: return "Ocean"
        case .mint: return "Mint"
        case .violet: return "Violet"
        case .rose: return "Rose"
        case .gold: return "Gold"
        }
    }

    var color: Color {
        switch self {
        case .ember: return Color(red: 1.0, green: 0.42, blue: 0.21)
        case .resolve: return Color(red: 0.93, green: 0.23, blue: 0.3)
        case .ocean: return Color(red: 0.2, green: 0.6, blue: 1.0)
        case .mint: return Color(red: 0.2, green: 0.85, blue: 0.6)
        case .violet: return Color(red: 0.62, green: 0.46, blue: 1.0)
        case .rose: return Color(red: 1.0, green: 0.42, blue: 0.68)
        case .gold: return Color(red: 1.0, green: 0.78, blue: 0.22)
        }
    }
}

enum TransformStyle: String, CaseIterable, Identifiable {
    case direct, pad, both

    var id: String { rawValue }

    var title: String {
        switch self {
        case .direct: return "On preview"
        case .pad: return "Move pad"
        case .both: return "Both"
        }
    }

    var detail: String {
        switch self {
        case .direct: return "Drag, pinch and twist straight on the preview."
        case .pad: return "Use the Alight-style pad in the Move tab, so your finger never covers the layer. Also moves vector points."
        case .both: return "Use the preview or the pad, whichever you like."
        }
    }
}

enum LookOption: String, CaseIterable, Identifiable {
    case dark, black, graphite, light

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dark: return "Dark"
        case .black: return "Black"
        case .graphite: return "Graphite"
        case .light: return "Light"
        }
    }
}

/// Preferences from the Settings screen, saved on the device.
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    @Published var accent: AccentOption {
        didSet { UserDefaults.standard.set(accent.rawValue, forKey: "accent") }
    }
    @Published var look: LookOption {
        didSet { UserDefaults.standard.set(look.rawValue, forKey: "look") }
    }
    @Published var transformStyle: TransformStyle {
        didSet { UserDefaults.standard.set(transformStyle.rawValue, forKey: "transformStyle") }
    }
    @Published var haptics: Bool {
        didSet { UserDefaults.standard.set(haptics, forKey: "haptics") }
    }
    @Published var defaultAspect: AspectPreset {
        didSet { UserDefaults.standard.set(defaultAspect.rawValue, forKey: "defaultAspect") }
    }
    @Published var defaultQuality: Double {
        didSet { UserDefaults.standard.set(defaultQuality, forKey: "defaultQuality") }
    }
    @Published var defaultFPS: Int {
        didSet { UserDefaults.standard.set(defaultFPS, forKey: "defaultFPS") }
    }

    init() {
        let d = UserDefaults.standard
        _accent = Published(initialValue: AccentOption(rawValue: d.string(forKey: "accent") ?? "") ?? .ember)
        _look = Published(initialValue: LookOption(rawValue: d.string(forKey: "look") ?? "") ?? .dark)
        _transformStyle = Published(initialValue: TransformStyle(rawValue: d.string(forKey: "transformStyle") ?? "") ?? .both)
        _haptics = Published(initialValue: (d.object(forKey: "haptics") as? Bool) ?? true)
        _defaultAspect = Published(initialValue: AspectPreset(rawValue: d.string(forKey: "defaultAspect") ?? "") ?? .portrait)
        let quality = d.double(forKey: "defaultQuality")
        _defaultQuality = Published(initialValue: quality > 0 ? quality : 1080)
        let fps = d.integer(forKey: "defaultFPS")
        _defaultFPS = Published(initialValue: fps > 0 ? fps : 30)
    }

    var newProjectSettings: CanvasSettings {
        let size = defaultAspect.size(shortSide: defaultQuality)
        return CanvasSettings(width: size.0, height: size.1, fps: defaultFPS)
    }
}

// MARK: - Colours

enum Theme {
    static var accent: Color { AppSettings.shared.accent.color }

    static var background: Color {
        switch AppSettings.shared.look {
        case .dark: return Color(red: 0.05, green: 0.05, blue: 0.065)
        case .black: return Color.black
        case .graphite: return Color(red: 0.11, green: 0.115, blue: 0.13)
        case .light: return Color(red: 0.95, green: 0.95, blue: 0.965)
        }
    }

    static var panel: Color {
        switch AppSettings.shared.look {
        case .dark: return Color(red: 0.085, green: 0.088, blue: 0.105)
        case .black: return Color(red: 0.045, green: 0.045, blue: 0.05)
        case .graphite: return Color(red: 0.15, green: 0.155, blue: 0.175)
        case .light: return Color.white
        }
    }

    static var raised: Color {
        switch AppSettings.shared.look {
        case .dark: return Color(red: 0.14, green: 0.145, blue: 0.17)
        case .black: return Color(red: 0.1, green: 0.1, blue: 0.11)
        case .graphite: return Color(red: 0.22, green: 0.225, blue: 0.25)
        case .light: return Color(red: 0.9, green: 0.9, blue: 0.92)
        }
    }

    static var raisedHigh: Color {
        switch AppSettings.shared.look {
        case .dark: return Color(red: 0.2, green: 0.205, blue: 0.235)
        case .black: return Color(red: 0.16, green: 0.16, blue: 0.18)
        case .graphite: return Color(red: 0.29, green: 0.295, blue: 0.32)
        case .light: return Color(red: 0.82, green: 0.82, blue: 0.85)
        }
    }

    /// Keyframes are white, and turn blue when selected.
    static var keyframe: Color { isLight ? Color(white: 0.15) : .white }

    static var isLight: Bool { AppSettings.shared.look == .light }
    /// Main text and icon colour: white in the dark looks, near-black in light mode.
    static var text: Color { isLight ? Color(white: 0.08) : .white }
    static let keySelected = Color(red: 0.27, green: 0.58, blue: 1.0)

    static let panelSpring = Animation.spring(response: 0.34, dampingFraction: 0.86)
}

/// Buttons shrink slightly while pressed, which makes taps feel responsive.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.93 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.spring(response: 0.22, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

extension LayerKind {
    var icon: String {
        switch self {
        case .video: return "film"
        case .image: return "photo"
        case .text: return "textformat"
        case .shape: return "square.on.circle"
        case .drawing: return "scribble"
        case .vector: return "point.topleft.down.curvedto.point.bottomright.up"
        case .group: return "rectangle.3.group"
        case .audio: return "music.note"
        }
    }

    var tint: Color {
        switch self {
        case .video: return Color(red: 0.27, green: 0.52, blue: 0.95)
        case .image: return Color(red: 0.2, green: 0.68, blue: 0.5)
        case .text: return Color(red: 0.6, green: 0.42, blue: 0.95)
        case .shape: return Color(red: 0.92, green: 0.38, blue: 0.6)
        case .drawing: return Color(red: 0.95, green: 0.62, blue: 0.2)
        case .vector: return Color(red: 0.16, green: 0.72, blue: 0.78)
        case .group: return Color(red: 0.55, green: 0.56, blue: 0.62)
        case .audio: return Color(red: 0.13, green: 0.62, blue: 0.42)
        }
    }
}

extension RGBA {
    var swiftUIColor: Color { Color(uiColor: uiColor) }
}

enum Timecode {
    /// mm:ss.ff where ff is the frame number within the second.
    static func string(_ seconds: Double, fps: Int) -> String {
        let total = max(0, seconds.isFinite ? seconds : 0)
        let minutes = Int(total) / 60
        let secs = Int(total) % 60
        let frame = Int(((total - floor(total)) * Double(fps)).rounded(.down))
        return String(format: "%02d:%02d.%02d", minutes, secs, frame)
    }

    static func short(_ seconds: Double) -> String {
        let total = Int(max(0, seconds.isFinite ? seconds : 0).rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

// MARK: - Settings screen

struct SettingsView: View {
    @ObservedObject private var settings = AppSettings.shared
    @Environment(\.dismiss) private var dismiss

    private let qualities: [(String, Double)] = [("720p", 720), ("1080p", 1080), ("1440p", 1440), ("4K", 2160)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    section("Accent colour") {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 70), spacing: 12)], spacing: 14) {
                            ForEach(AccentOption.allCases) { option in
                                Button { settings.accent = option } label: {
                                    VStack(spacing: 6) {
                                        ZStack {
                                            Circle()
                                                .fill(option.color)
                                                .frame(width: 52, height: 52)
                                            if settings.accent == option {
                                                Circle()
                                                    .stroke(Color.white, lineWidth: 3)
                                                    .frame(width: 60, height: 60)
                                                Image(systemName: "checkmark")
                                                    .font(.system(size: 18, weight: .bold))
                                                    .foregroundColor(.black)
                                            }
                                        }
                                        .frame(width: 62, height: 62)
                                        Text(option.title)
                                            .font(.caption.weight(.semibold))
                                            .foregroundColor(Theme.text)
                                    }
                                }
                                .buttonStyle(PressableStyle())
                            }
                        }
                    }

                    section("Look") {
                        Picker("Look", selection: $settings.look) {
                            ForEach(LookOption.allCases) { option in
                                Text(option.title).tag(option)
                            }
                        }
                        .pickerStyle(.segmented)
                    }

                    section("Feel") {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Transform style").font(.subheadline.weight(.medium))
                            Picker("Transform style", selection: $settings.transformStyle) {
                                ForEach(TransformStyle.allCases) { style in
                                    Text(style.title).tag(style)
                                }
                            }
                            .pickerStyle(.segmented)
                            Text(settings.transformStyle.detail)
                                .font(.footnote)
                                .foregroundColor(.secondary)
                        }
                        Toggle("Vibrations", isOn: $settings.haptics)
                            .font(.subheadline.weight(.medium))
                            .tint(Theme.accent)
                    }

                    section("New project defaults") {
                        HStack {
                            Text("Shape").font(.subheadline.weight(.medium))
                            Spacer()
                            Picker("Shape", selection: $settings.defaultAspect) {
                                ForEach(AspectPreset.allCases) { preset in
                                    Text("\(preset.label)  \(preset.detail)").tag(preset)
                                }
                            }
                            .pickerStyle(.menu)
                            .tint(Theme.accent)
                        }
                        Picker("Quality", selection: $settings.defaultQuality) {
                            ForEach(0..<qualities.count, id: \.self) { i in
                                Text(qualities[i].0).tag(qualities[i].1)
                            }
                        }
                        .pickerStyle(.segmented)
                        Picker("Frame rate", selection: $settings.defaultFPS) {
                            Text("24").tag(24)
                            Text("25").tag(25)
                            Text("30").tag(30)
                            Text("50").tag(50)
                            Text("60").tag(60)
                        }
                        .pickerStyle(.segmented)
                    }

                    section("About") {
                        Text("Davinchi Motion \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                }
                .padding(20)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .font(.headline)
                }
            }
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            content()
        }
    }
}
