import SwiftUI
import PhotosUI

/// Resolution, frame rate and background. Used for new projects and in the editor.
struct CanvasSettingsForm: View {
    @Binding var settings: CanvasSettings
    @State private var aspect: AspectPreset? = .portrait
    @State private var quality: Double = 1080
    @State private var customWidth = "1080"
    @State private var customHeight = "1920"
    @State private var backgroundItem: PhotosPickerItem?
    @State private var loaded = false

    private static let qualities: [(String, Double)] = [("720p", 720), ("1080p", 1080), ("1440p", 1440), ("4K", 2160)]
    private static let swatches: [RGBA] = [
        .black,
        RGBA(r: 0.15, g: 0.15, b: 0.17),
        RGBA(r: 0.5, g: 0.5, b: 0.52),
        .white,
        RGBA(r: 0.92, g: 0.22, b: 0.24),
        .ember,
        RGBA(r: 1, g: 0.8, b: 0.2),
        RGBA(r: 0.22, g: 0.75, b: 0.4),
        RGBA(r: 0.2, g: 0.5, b: 0.98),
        RGBA(r: 0.55, g: 0.35, b: 0.95),
        RGBA(r: 0.98, g: 0.4, b: 0.7)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            resolutionSection
            frameRateSection
            backgroundSection
        }
        .onAppear(perform: loadFromSettings)
        .onChange(of: backgroundItem) { item in
            guard let item else { return }
            backgroundItem = nil
            Task { await importBackground(item) }
        }
    }

    // MARK: Resolution

    private var resolutionSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Resolution").font(.headline)
                Spacer()
                Text("\(Int(settings.width)) × \(Int(settings.height))")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundColor(Theme.accent)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 10)], spacing: 10) {
                ForEach(AspectPreset.allCases) { option in
                    Button {
                        aspect = option
                        applySize()
                    } label: {
                        aspectCard(title: option.label, detail: option.detail, size: option.size, selected: aspect == option)
                    }
                    .buttonStyle(PressableStyle())
                }
                Button {
                    aspect = nil
                    customWidth = "\(Int(settings.width))"
                    customHeight = "\(Int(settings.height))"
                } label: {
                    aspectCard(title: "Custom", detail: "Any size", size: nil, selected: aspect == nil)
                }
                .buttonStyle(PressableStyle())
            }

            if aspect != nil {
                Picker("Quality", selection: $quality) {
                    ForEach(0..<Self.qualities.count, id: \.self) { i in
                        Text(Self.qualities[i].0).tag(Self.qualities[i].1)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: quality) { _ in applySize() }
            } else {
                HStack(spacing: 12) {
                    sizeField("Width", text: $customWidth)
                    Text("×").font(.title3).foregroundColor(.secondary)
                    sizeField("Height", text: $customHeight)
                }
                .onChange(of: customWidth) { _ in applySize() }
                .onChange(of: customHeight) { _ in applySize() }
            }
        }
    }

    private func aspectCard(title: String, detail: String, size: (Double, Double)?, selected: Bool) -> some View {
        VStack(spacing: 7) {
            Group {
                if let size {
                    let scale = 40 / max(size.0, size.1)
                    RoundedRectangle(cornerRadius: 4)
                        .stroke(selected ? Theme.accent : Color.white.opacity(0.6), lineWidth: 2)
                        .frame(width: size.0 * scale, height: size.1 * scale)
                } else {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 22))
                        .foregroundColor(selected ? Theme.accent : .white)
                }
            }
            .frame(height: 44)
            Text(title).font(.headline)
            Text(detail).font(.caption2).foregroundColor(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(selected ? Theme.accent.opacity(0.15) : Theme.raised))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(selected ? Theme.accent : Color.clear, lineWidth: 2))
        .foregroundColor(Theme.text)
    }

    private func sizeField(_ title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundColor(.secondary)
            TextField(title, text: text)
                .keyboardType(.numberPad)
                .font(.title3.monospacedDigit())
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 10).fill(Theme.raised))
        }
    }

    private func applySize() {
        if let aspect {
            let size = aspect.size(shortSide: quality)
            settings.width = size.0
            settings.height = size.1
        } else if let w = Double(customWidth), let h = Double(customHeight) {
            settings.width = CanvasSettings.even(min(max(w, 16), 4096))
            settings.height = CanvasSettings.even(min(max(h, 16), 4096))
        }
    }

    private func loadFromSettings() {
        guard !loaded else { return }
        loaded = true
        let ratio = settings.width / max(settings.height, 1)
        aspect = AspectPreset.allCases.first { abs($0.size.0 / $0.size.1 - ratio) < 0.002 }
        let short = min(settings.width, settings.height)
        if aspect != nil, Self.qualities.contains(where: { $0.1 == short }) {
            quality = short
        } else {
            aspect = nil
        }
        customWidth = "\(Int(settings.width))"
        customHeight = "\(Int(settings.height))"
    }

    // MARK: Frame rate

    private var frameRateSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Frame rate").font(.headline)
            Picker("Frame rate", selection: $settings.fps) {
                Text("24").tag(24)
                Text("25").tag(25)
                Text("30").tag(30)
                Text("50").tag(50)
                Text("60").tag(60)
            }
            .pickerStyle(.segmented)
        }
    }

    // MARK: Background

    private var customColourSelected: Bool {
        settings.backgroundImage == nil && !Self.swatches.contains(settings.background)
    }

    private var backgroundSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Backgrounds:").font(.headline)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 12)], spacing: 12) {
                ForEach(Self.swatches, id: \.self) { colour in
                    Button {
                        settings.background = colour
                        settings.backgroundImage = nil
                    } label: {
                        swatchBox(selected: settings.backgroundImage == nil && settings.background == colour) {
                            colour.swiftUIColor
                        }
                    }
                    .buttonStyle(PressableStyle())
                }

                // Your own colour.
                ZStack {
                    swatchBox(selected: customColourSelected) {
                        ZStack {
                            AngularGradient(
                                gradient: Gradient(colors: [.red, .yellow, .green, .cyan, .blue, Color(red: 1, green: 0, blue: 1), .red]),
                                center: .center)
                            if customColourSelected {
                                settings.background.swiftUIColor.frame(width: 30, height: 30).clipShape(Circle())
                            } else {
                                Image(systemName: "plus").font(.system(size: 20, weight: .bold)).foregroundColor(Theme.text)
                            }
                        }
                    }
                    ColorPicker("", selection: Binding(
                        get: { settings.background.swiftUIColor },
                        set: { colour in
                            settings.background = RGBA(uiColor: UIColor(colour))
                            settings.backgroundImage = nil
                        }), supportsOpacity: false)
                        .labelsHidden()
                        .scaleEffect(2.6)
                        .opacity(0.02)
                }
                .frame(width: 64, height: 64)

                // Your own image.
                PhotosPicker(selection: $backgroundItem, matching: .images) {
                    swatchBox(selected: settings.backgroundImage != nil) {
                        ZStack {
                            Theme.raised
                            if let name = settings.backgroundImage,
                               let image = UIImage(contentsOfFile: Store.media(name).path) {
                                Image(uiImage: image).resizable().scaledToFill()
                            } else {
                                Image(systemName: "photo.badge.plus")
                                    .font(.system(size: 22))
                                    .foregroundColor(Theme.text)
                            }
                        }
                    }
                }
                .buttonStyle(PressableStyle())
            }
            Text("The rainbow box picks any colour. The photo box uses one of your pictures as the background.")
                .font(.footnote)
                .foregroundColor(.secondary)
        }
    }

    private func swatchBox<Content: View>(selected: Bool, @ViewBuilder content: () -> Content) -> some View {
        content()
            .frame(width: 64, height: 64)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(selected ? Theme.accent : Color.white.opacity(0.2), lineWidth: selected ? 3 : 1))
    }

    @MainActor
    private func importBackground(_ item: PhotosPickerItem) async {
        guard let data = try? await item.loadTransferable(type: Data.self) else { return }
        let ext = item.supportedContentTypes.first?.preferredFilenameExtension ?? "jpg"
        let name = UUID().uuidString + "." + ext
        do {
            try data.write(to: Store.media(name), options: .atomic)
            settings.backgroundImage = name
        } catch {
            return
        }
    }
}

/// The editor's canvas settings sheet.
struct CanvasSheet: View {
    let onApply: (CanvasSettings) -> Void
    @State private var settings: CanvasSettings
    @Environment(\.dismiss) private var dismiss

    init(initial: CanvasSettings, onApply: @escaping (CanvasSettings) -> Void) {
        self.onApply = onApply
        _settings = State(initialValue: initial)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                CanvasSettingsForm(settings: $settings)
                    .padding(20)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Canvas")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        onApply(settings)
                        dismiss()
                    }
                    .font(.headline)
                }
            }
        }
    }
}
