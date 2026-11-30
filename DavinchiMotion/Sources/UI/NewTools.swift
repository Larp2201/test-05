import SwiftUI
import AVFoundation

extension PanelTab {
    static func tabs(for kind: LayerKind) -> [PanelTab] {
        kind == .audio ? [.style] : PanelTab.allCases
    }
}

struct BigActionButton: View {
    let title: String
    let icon: String
    var filled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.headline)
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .background(RoundedRectangle(cornerRadius: 12).fill(filled ? Theme.accent : Theme.raised))
                .foregroundColor(filled ? .black : Theme.text)
        }
        .buttonStyle(PressableStyle())
    }
}

// MARK: - Quick tools in the collapsed box

struct QuickTools: View {
    @ObservedObject var model: EditorModel
    let layer: Layer
    @Binding var showingGroup: Bool

    var body: some View {
        Group {
            if layer.kind == .audio {
                ToolButton(title: "Add beat", icon: "metronome") { model.addBeatAtPlayhead() }
                ToolButton(title: "Auto beats", icon: "waveform.badge.magnifyingglass") { Task { await model.autoBeats() } }
            } else {
                ToolButton(title: "Fit", icon: "arrow.down.right.and.arrow.up.left") { model.fitFrame(fill: false) }
                ToolButton(title: "Fill", icon: "arrow.up.left.and.arrow.down.right") { model.fitFrame(fill: true) }
                ToolButton(title: "Stretch", icon: "arrow.left.and.right.square") { model.stretchSelected() }
                ToolButton(title: "Stroke", icon: "square.dashed") { model.addQuickEffect(.outline) }
                ToolButton(title: "Shadow", icon: "shadow") { model.addQuickEffect(.dropShadow) }
                if layer.kind == .image {
                    ToolButton(title: "Remove BG", icon: "person.crop.rectangle") { Task { await model.removeBackground() } }
                }
                if layer.kind == .video {
                    ToolButton(title: "Extract audio", icon: "waveform") { Task { await model.extractAudio() } }
                }
            }
            if layer.kind == .group {
                ToolButton(title: "Ungroup", icon: "rectangle.3.group.bubble") { model.ungroupSelected() }
            } else {
                ToolButton(title: "Group", icon: "rectangle.3.group") { showingGroup = true }
            }
        }
    }
}

// MARK: - Grouping

struct GroupPicker: View {
    @ObservedObject var model: EditorModel
    let anchor: UUID
    @State private var chosen: Set<UUID> = []
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(model.project.layers) { layer in
                        Button {
                            if chosen.contains(layer.id) { chosen.remove(layer.id) } else { chosen.insert(layer.id) }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: chosen.contains(layer.id) ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                                    .foregroundColor(chosen.contains(layer.id) ? Theme.accent : .secondary)
                                Image(systemName: layer.kind.icon)
                                    .foregroundColor(layer.kind.tint)
                                Text(layer.name)
                                    .foregroundColor(Theme.text)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                } footer: {
                    Text("The group plays the layers together and can be moved, coloured and given effects as one.")
                }
            }
            .navigationTitle("Group layers")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Group \(chosen.count)") {
                        model.groupLayers(chosen)
                        dismiss()
                    }
                    .font(.headline)
                    .disabled(chosen.count < 2)
                }
            }
            .onAppear { chosen = [anchor] }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Sound effects

struct SoundEffectPicker: View {
    let onPick: (SoundEffect) -> Void
    @State private var player: AVAudioPlayer?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                    ForEach(SoundEffect.allCases) { effect in
                        HStack(spacing: 10) {
                            Button { preview(effect) } label: {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundColor(.black)
                                    .frame(width: 36, height: 36)
                                    .background(Circle().fill(Theme.accent))
                            }
                            .buttonStyle(PressableStyle())
                            Button { onPick(effect) } label: {
                                HStack {
                                    Image(systemName: effect.icon)
                                    Text(effect.title)
                                        .font(.subheadline.weight(.semibold))
                                        .lineLimit(1)
                                    Spacer(minLength: 0)
                                    Image(systemName: "plus")
                                }
                                .foregroundColor(Theme.text)
                            }
                            .buttonStyle(PressableStyle())
                        }
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.raised))
                    }
                }
                .padding(16)
                Text("Tap ▶ to listen, tap the name to add it at the playhead.")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Sound effects")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func preview(_ effect: SoundEffect) {
        guard let name = try? AudioTools.soundEffectFile(effect) else { return }
        player = try? AVAudioPlayer(contentsOf: Store.media(name))
        player?.play()
    }
}

// MARK: - Audio controls (Style tab for audio and video layers)

struct AudioControls: View {
    @ObservedObject var model: EditorModel
    let layer: Layer

    var body: some View {
        VStack(spacing: 12) {
            SectionHeader(title: "Sound")
            SliderRow(
                title: "Volume",
                value: model.binding(\.volume, fallback: layer.volume, undoKey: "volume"),
                range: 0...2,
                format: "%.2f")
            Toggle("Mute", isOn: model.binding(\.muted, fallback: layer.muted, undoKey: nil))
                .font(.subheadline.weight(.medium))
                .tint(Theme.accent)

            if layer.kind == .video {
                BigActionButton(title: "Extract audio", icon: "waveform", filled: false) {
                    Task { await model.extractAudio() }
                }
            }

            SectionHeader(title: "Voice & audio effects")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 8)], spacing: 8) {
                ForEach(AudioFX.allCases, id: \.self) { fx in
                    Button { Task { await model.setAudioFX(fx) } } label: {
                        VStack(spacing: 6) {
                            Image(systemName: fx.icon).font(.system(size: 18))
                            Text(fx.title).font(.caption.weight(.semibold)).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 62)
                        .background(RoundedRectangle(cornerRadius: 12).fill(layer.audioFX == fx ? Theme.accent : Theme.raised))
                        .foregroundColor(layer.audioFX == fx ? .black : Theme.text)
                    }
                    .buttonStyle(PressableStyle())
                }
            }
            if layer.kind == .video {
                Text("Effects on a clip's sound pull the audio onto its own layer first.")
                    .font(.footnote)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if layer.kind == .audio {
                SectionHeader(title: "Beats (\(layer.beats.count))")
                HStack(spacing: 8) {
                    BigActionButton(title: "Add beat", icon: "metronome", filled: false) { model.addBeatAtPlayhead() }
                    BigActionButton(title: "Auto", icon: "waveform.badge.magnifyingglass") { Task { await model.autoBeats() } }
                }
                if !layer.beats.isEmpty {
                    Button("Clear beats") { model.clearBeats() }
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.red)
                }
                Text("Beats show as marks on the clip, and other clips snap to them when you move them.")
                    .font(.footnote)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

/// Waveform and beat marks drawn inside an audio clip on the timeline.
struct AudioWaveView: View {
    let layer: Layer
    let pps: Double

    var body: some View {
        Canvas { context, size in
            let height = Double(size.height)
            let wave = layer.waveform
            if !wave.isEmpty, layer.sourceDuration > 0 {
                let perSecond = Double(wave.count) / layer.sourceDuration
                let step = 3.0
                var x = 0.0
                while x < Double(size.width) {
                    let sourceTime = layer.sourceIn + x / pps
                    let index = min(max(Int(sourceTime * perSecond), 0), wave.count - 1)
                    let h = max(2, Double(wave[index]) * (height - 8))
                    context.fill(
                        Path(CGRect(x: x, y: (height - h) / 2, width: 2, height: h)),
                        with: .color(.white.opacity(0.55)))
                    x += step
                }
            }
            for beat in layer.beats {
                let x = (beat - layer.sourceIn) * pps
                guard x >= 0, x <= Double(size.width) else { continue }
                context.fill(Path(CGRect(x: x - 1, y: 0, width: 2, height: height)), with: .color(Color(red: 1, green: 0.85, blue: 0.2)))
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Speed graph editor

struct GraphEditor: View {
    let onApply: ([CurvePoint]) -> Void
    @State private var points: [CurvePoint]
    @State private var selected: Int?
    @State private var dragging: Int?
    @Environment(\.dismiss) private var dismiss

    private let yMin = -0.4
    private let yMax = 1.4

    init(initial: [CurvePoint], onApply: @escaping ([CurvePoint]) -> Void) {
        self.onApply = onApply
        _points = State(initialValue: initial.filter { $0.x > 0.001 && $0.x < 0.999 })
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    graph
                        .frame(height: 300)
                    preview
                    presets
                    HStack(spacing: 10) {
                        BigActionButton(title: "Delete point", icon: "trash", filled: false) {
                            if let i = selected, i < points.count {
                                points.remove(at: i)
                                selected = nil
                            }
                        }
                        .disabled(selected == nil)
                        .opacity(selected == nil ? 0.4 : 1)
                        BigActionButton(title: "Reset", icon: "arrow.counterclockwise", filled: false) {
                            points = []
                            selected = nil
                        }
                    }
                    Text("Tap the graph to add a point, drag points to shape the speed. Steep parts move fast, flat parts move slowly. Going above the top line overshoots.")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
                .padding(16)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Speed graph")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        onApply(points)
                        dismiss()
                    }
                    .font(.headline)
                }
            }
        }
    }

    private func toView(_ p: CurvePoint, _ size: CGSize) -> CGPoint {
        CGPoint(
            x: p.x * Double(size.width),
            y: (1 - (p.y - yMin) / (yMax - yMin)) * Double(size.height))
    }

    private func toCurve(_ p: CGPoint, _ size: CGSize) -> CurvePoint {
        let x = min(max(Double(p.x) / max(Double(size.width), 1), 0.01), 0.99)
        let y = yMin + (1 - Double(p.y) / max(Double(size.height), 1)) * (yMax - yMin)
        return CurvePoint(x: x, y: min(max(y, yMin), yMax))
    }

    private var graph: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.panel)
                Canvas { context, canvasSize in
                    // Grid, plus the 0 and 1 lines.
                    for i in 0...4 {
                        let x = Double(canvasSize.width) * Double(i) / 4
                        context.fill(Path(CGRect(x: x, y: 0, width: 1, height: canvasSize.height)), with: .color(.gray.opacity(0.15)))
                    }
                    for value in [0.0, 1.0] {
                        let y = toView(CurvePoint(x: 0, y: value), canvasSize).y
                        context.fill(Path(CGRect(x: 0, y: y, width: canvasSize.width, height: 1)), with: .color(.gray.opacity(0.4)))
                    }
                    var path = Path()
                    for i in 0...120 {
                        let x = Double(i) / 120
                        let point = toView(CurvePoint(x: x, y: EaseCurve.evaluate(points, x)), canvasSize)
                        if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
                    }
                    context.stroke(path, with: .color(Theme.accent), lineWidth: 3)
                }
                ForEach(Array(EaseCurve.normalised(points).enumerated()), id: \.offset) { item in
                    let isEnd = item.offset == 0 || item.offset == points.count + 1
                    let innerIndex = item.offset - 1
                    Circle()
                        .fill(isEnd ? Color.gray : (innerIndex == selected ? Theme.keySelected : Theme.text))
                        .frame(width: isEnd ? 10 : 18, height: isEnd ? 10 : 18)
                        .overlay(Circle().stroke(Color.black.opacity(0.5), lineWidth: 1))
                        .position(toView(item.element, size))
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        if dragging == nil {
                            // Grab the nearest point, or add one.
                            var best: Int?
                            var bestDistance = 30.0
                            for (i, p) in points.enumerated() {
                                let v = toView(p, size)
                                let d = Double(hypot(v.x - gesture.startLocation.x, v.y - gesture.startLocation.y))
                                if d < bestDistance {
                                    best = i
                                    bestDistance = d
                                }
                            }
                            if let best {
                                dragging = best
                            } else {
                                points.append(toCurve(gesture.startLocation, size))
                                dragging = points.count - 1
                            }
                            selected = dragging
                            Haptics.select()
                        }
                        if let i = dragging, i < points.count {
                            points[i] = toCurve(gesture.location, size)
                        }
                    }
                    .onEnded { _ in
                        // Keep the list in time order, and keep the same point selected.
                        if let i = dragging, i < points.count {
                            let moved = points[i]
                            points.sort { $0.x < $1.x }
                            selected = points.firstIndex(of: moved)
                        }
                        dragging = nil
                    }
            )
        }
    }

    private var preview: some View {
        TimelineView(.animation) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let phase = (t / 1.6).truncatingRemainder(dividingBy: 1)
            let progress = EaseCurve.evaluate(points, min(phase * 1.25, 1))
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.raised).frame(height: 6)
                    Circle()
                        .fill(Theme.accent)
                        .frame(width: 26, height: 26)
                        .offset(x: progress * Double(geo.size.width - 26))
                }
                .frame(maxHeight: .infinity)
            }
        }
        .frame(height: 40)
    }

    private var presets: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(0..<EaseCurve.presets.count, id: \.self) { i in
                    Button {
                        points = EaseCurve.presets[i].1.filter { $0.x > 0.001 && $0.x < 0.999 }
                        selected = nil
                        Haptics.select()
                    } label: {
                        Text(EaseCurve.presets[i].0)
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14)
                            .frame(height: 36)
                            .background(Capsule().fill(Theme.raised))
                            .foregroundColor(Theme.text)
                    }
                    .buttonStyle(PressableStyle())
                }
            }
        }
    }
}

// MARK: - Move pad (Alight-style)

struct TransformPad: View {
    @ObservedObject var model: EditorModel
    var vector = false
    @State private var mode: PadMode = .move
    @State private var speed: Double = 1
    @State private var touch: CGPoint?

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                if !vector {
                    Picker("Mode", selection: $mode) {
                        ForEach(PadMode.allCases, id: \.self) { m in
                            Image(systemName: m.icon).tag(m)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                Picker("Speed", selection: $speed) {
                    Text("Fine").tag(0.3)
                    Text("Normal").tag(1.0)
                    Text("Fast").tag(2.5)
                }
                .pickerStyle(.segmented)
            }

            GeometryReader { geo in
                ZStack {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Theme.panel)
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(Theme.raisedHigh, lineWidth: 1.5)
                    Path { path in
                        let w = geo.size.width, h = geo.size.height
                        for i in 1..<4 {
                            path.move(to: CGPoint(x: w * CGFloat(i) / 4, y: 0))
                            path.addLine(to: CGPoint(x: w * CGFloat(i) / 4, y: h))
                            path.move(to: CGPoint(x: 0, y: h * CGFloat(i) / 4))
                            path.addLine(to: CGPoint(x: w, y: h * CGFloat(i) / 4))
                        }
                    }
                    .stroke(Color.gray.opacity(0.15), lineWidth: 1)
                    if let touch {
                        Circle()
                            .fill(Theme.accent.opacity(0.85))
                            .frame(width: 34, height: 34)
                            .position(touch)
                    } else {
                        VStack(spacing: 6) {
                            Image(systemName: vector ? "point.topleft.down.curvedto.point.bottomright.up" : mode.icon)
                                .font(.system(size: 22))
                            Text(vector ? (model.selectedNode == nil ? "Slide to move the shape" : "Slide to move the point") : "Slide to \(mode.title.lowercased())")
                                .font(.caption.weight(.semibold))
                        }
                        .foregroundColor(.secondary)
                    }
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { gesture in
                            touch = gesture.location
                            if vector {
                                model.vectorPadChanged(translation: gesture.translation, speed: speed)
                            } else {
                                model.padChanged(mode, translation: gesture.translation, speed: speed)
                            }
                        }
                        .onEnded { _ in
                            touch = nil
                            if vector { model.vectorPadEnded() } else { model.padEnded() }
                        }
                )
            }
            .frame(height: vector ? 150 : 170)
        }
    }
}

/// Shown in the bottom box while editing vector points, when the move pad is turned on.
struct VectorPadPanel: View {
    @ObservedObject var model: EditorModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(model.selectedNode == nil ? "Tap a point on the preview to select it" : "Point \((model.selectedNode ?? 0) + 1) selected")
                .font(.subheadline.weight(.semibold))
            TransformPad(model: model, vector: true)
        }
        .padding(14)
    }
}
