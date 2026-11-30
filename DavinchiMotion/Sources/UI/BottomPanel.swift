import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

/// The box at the bottom. Collapsed it shows big tool buttons; tap a tool and it
/// grows into a full panel with large controls.
struct BottomPanel: View {
    @ObservedObject var model: EditorModel

    var body: some View {
        Group {
            if let layer = model.selectedLayer {
                if model.vectorEditing && AppSettings.shared.transformStyle != .direct {
                    VectorPadPanel(model: model)
                } else if model.panelExpanded {
                    ExpandedPanel(model: model, layer: layer)
                } else {
                    LayerToolStrip(model: model, layer: layer)
                }
            } else {
                AddToolStrip(model: model)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Theme.panel.ignoresSafeArea(edges: .bottom))
    }
}

// MARK: - Nothing selected: add things

struct AddToolStrip: View {
    @ObservedObject var model: EditorModel
    @State private var pickerItem: PhotosPickerItem?
    @State private var importingAudio = false
    @State private var showingSFX = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Add layer")
                .font(.caption.weight(.bold))
                .foregroundColor(.secondary)
                .padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    PhotosPicker(selection: $pickerItem, matching: .any(of: [.videos, .images])) {
                        ToolButtonLabel(title: "Media", icon: "photo.on.rectangle")
                    }
                    .buttonStyle(PressableStyle())

                    ToolButton(title: "Text", icon: "textformat") { model.addText() }

                    Menu {
                        ForEach(ShapeKind.allCases, id: \.self) { shape in
                            Button { model.addShape(shape) } label: {
                                Label(shape.title, systemImage: shape.icon)
                            }
                        }
                    } label: {
                        ToolButtonLabel(title: "Shape", icon: "square.on.circle")
                    }

                    ToolButton(title: "Vector", icon: "point.topleft.down.curvedto.point.bottomright.up") { model.addVector() }

                    ToolButton(title: "Draw", icon: "scribble") { model.addDrawing() }

                    ToolButton(title: "Audio", icon: "music.note") { importingAudio = true }

                    ToolButton(title: "Sound FX", icon: "speaker.wave.2.fill") { showingSFX = true }
                }
                .padding(.horizontal, 16)
            }
        }
        .padding(.top, 10)
        .onChange(of: pickerItem) { item in
            guard let item else { return }
            pickerItem = nil
            Task { await model.importMedia(item) }
        }
        .fileImporter(isPresented: $importingAudio, allowedContentTypes: [.audio, .movie], allowsMultipleSelection: false) { result in
            if case .success(let urls) = result, let url = urls.first {
                Task { await model.importAudio(from: url) }
            }
        }
        .sheet(isPresented: $showingSFX) {
            SoundEffectPicker { effect in
                showingSFX = false
                Task { await model.addSoundEffect(effect) }
            }
        }
    }
}

// MARK: - Layer selected, collapsed

struct LayerToolStrip: View {
    @ObservedObject var model: EditorModel
    let layer: Layer
    @State private var showingGroup = false

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: layer.kind.icon)
                    .foregroundColor(layer.kind.tint)
                Text(layer.name)
                    .font(.subheadline.bold())
                    .lineLimit(1)
                Spacer()
                Button { model.select(nil) } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title2)
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    if model.selectedKey != nil {
                        ToolButton(title: "Delete key", icon: "trash", tint: Theme.keySelected) { model.deleteSelectedKey() }
                    }
                    if layer.kind == .drawing {
                        ToolButton(title: "Draw", icon: "scribble", tint: Theme.accent) { model.setDrawTool(.brush) }
                    }
                    Color.clear.frame(width: 0, height: 0)
                        .sheet(isPresented: $showingGroup) {
                            GroupPicker(model: model, anchor: layer.id)
                        }
                    if layer.kind == .vector {
                        ToolButton(title: "Edit points", icon: "point.topleft.down.curvedto.point.bottomright.up", tint: Theme.accent) { model.startVectorEditing() }
                    }
                    ForEach(PanelTab.tabs(for: layer.kind), id: \.self) { tab in
                        ToolButton(title: tab.title, icon: tab.icon) { model.openPanel(tab) }
                    }
                    Rectangle()
                        .fill(Color.white.opacity(0.15))
                        .frame(width: 1, height: 50)
                    Group {
                    QuickTools(model: model, layer: layer, showingGroup: $showingGroup)
                    ToolButton(title: "Split", icon: "scissors") { model.splitSelected() }
                    ToolButton(title: "Duplicate", icon: "plus.square.on.square") { model.duplicateSelected() }
                    ToolButton(title: "Up", icon: "arrow.up") { model.moveSelectedLayer(up: true) }
                    ToolButton(title: "Down", icon: "arrow.down") { model.moveSelectedLayer(up: false) }
                    ToolButton(title: layer.hidden ? "Show" : "Hide", icon: layer.hidden ? "eye" : "eye.slash") { model.toggleHidden() }
                    if layer.kind == .video {
                        ToolButton(title: layer.muted ? "Unmute" : "Mute", icon: layer.muted ? "speaker.wave.2" : "speaker.slash") { model.toggleMuted() }
                    }
                    ToolButton(title: "Delete", icon: "trash", tint: .red) { model.deleteSelected() }
                    }
                }
                .padding(.horizontal, 16)
            }
        }
        .padding(.top, 8)
    }
}

// MARK: - Layer selected, expanded

struct ExpandedPanel: View {
    @ObservedObject var model: EditorModel
    let layer: Layer
    @State private var showingGraph = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button { model.panelExpanded = false; model.selectedKey = nil } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 16, weight: .bold))
                        .frame(width: 38, height: 38)
                        .background(Circle().fill(Theme.raised))
                }
                .buttonStyle(.plain)
                Image(systemName: layer.kind.icon)
                    .foregroundColor(layer.kind.tint)
                Text(layer.name)
                    .font(.headline)
                    .lineLimit(1)
                Color.clear.frame(width: 0, height: 0)
                    .sheet(isPresented: $showingGraph) {
                        GraphEditor(initial: model.curveAtPlayhead ?? EaseCurve.linear) { points in
                            model.setCurveAtPlayhead(points)
                        }
                    }
                Spacer()
                if let ease = model.easeAtPlayhead {
                    Menu {
                        Button {
                            showingGraph = true
                        } label: {
                            Label(ease == .custom ? "Edit graph… ✓" : "Edit graph…", systemImage: "chart.xyaxis.line")
                        }
                        ForEach(Ease.allCases.filter { $0 != .custom }, id: \.self) { option in
                            Button {
                                model.setEaseAtPlayhead(option)
                            } label: {
                                Label(option.title, systemImage: option == ease ? "checkmark" : "circle")
                            }
                        }
                        if model.selectedKey != nil {
                            Button(role: .destructive) {
                                model.deleteSelectedKey()
                            } label: {
                                Label("Delete keyframe", systemImage: "trash")
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "diamond.fill").font(.system(size: 10))
                            Text(ease.title).font(.caption.bold())
                        }
                        .foregroundColor(model.selectedKey != nil ? .white : .black)
                        .padding(.horizontal, 10)
                        .frame(height: 30)
                        .background(Capsule().fill(model.selectedKey != nil ? Theme.keySelected : Theme.keyframe))
                    }
                }
            }
            .foregroundColor(Theme.text)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(PanelTab.tabs(for: layer.kind), id: \.self) { tab in
                        Button { model.tab = tab } label: {
                            HStack(spacing: 6) {
                                Image(systemName: tab.icon).font(.system(size: 14, weight: .semibold))
                                Text(tab.title).font(.subheadline.weight(.semibold))
                            }
                            .padding(.horizontal, 14)
                            .frame(height: 36)
                            .background(Capsule().fill(model.tab == tab ? Theme.accent : Theme.raised))
                            .foregroundColor(model.tab == tab ? .black : .white)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14)
            }

            Divider().padding(.top, 8)

            ScrollView {
                VStack(spacing: 12) {
                    switch model.tab {
                    case .move:
                        MoveTab(model: model)
                    case .colour:
                        ColourTab(model: model, layer: layer)
                    case .effects:
                        EffectsTab(model: model, layer: layer)
                    case .style:
                        StyleTab(model: model, layer: layer)
                    case .blend:
                        BlendTab(model: model, layer: layer)
                    }
                }
                .padding(16)
                .padding(.bottom, 20)
            }
        }
    }
}

// MARK: - Move

struct MoveTab: View {
    @ObservedObject var model: EditorModel

    var body: some View {
        VStack(spacing: 12) {
            if AppSettings.shared.transformStyle != .direct {
                TransformPad(model: model)
            }
            HStack(spacing: 8) {
                smallButton("Centre", "scope") { model.centreSelected() }
                smallButton("Fit", "arrow.down.right.and.arrow.up.left") { model.fitFrame(fill: false) }
                smallButton("Fill", "arrow.up.left.and.arrow.down.right") { model.fitFrame(fill: true) }
                smallButton("Stretch", "arrow.left.and.right.square") { model.stretchSelected() }
            }
            ForEach(LayerProp.transformProps, id: \.self) { prop in
                PropRow(model: model, prop: prop)
            }
            Text("Tap ◆ to set a keyframe at the playhead. Once a setting has keyframes, changing it adds more. Tap a number to reset it.")
                .font(.footnote)
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func smallButton(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .frame(height: 40)
                .background(RoundedRectangle(cornerRadius: 10).fill(Theme.raised))
                .foregroundColor(Theme.text)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Colour

struct ColourTab: View {
    @ObservedObject var model: EditorModel
    let layer: Layer
    @State private var importingLUT = false

    private let curveNames = ["Blacks", "Shadows", "Midtones", "Lights", "Whites"]

    var body: some View {
        VStack(spacing: 12) {
            Group {
                SectionHeader(title: "Basic")
                ForEach(LayerProp.colourProps, id: \.self) { prop in
                    PropRow(model: model, prop: prop)
                }
            }

            Group {
            SectionHeader(title: "Colour wheels")
            HStack(alignment: .top, spacing: 12) {
                ColorWheelPad(title: "Lift", setting: model.binding(\.lift, fallback: layer.lift, undoKey: "lift"))
                ColorWheelPad(title: "Gamma", setting: model.binding(\.gamma, fallback: layer.gamma, undoKey: "gamma"))
                ColorWheelPad(title: "Gain", setting: model.binding(\.gain, fallback: layer.gain, undoKey: "gain"))
            }
            Text("Lift is shadows, Gamma is midtones, Gain is highlights. Double-tap a wheel to reset it.")
                .font(.footnote)
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Group {
                SectionHeader(title: "Curve")
                ForEach(0..<5, id: \.self) { i in
                    SliderRow(title: curveNames[i], value: curveBinding(i), range: 0...1, format: "%.2f")
                }
            }

            Group {
            SectionHeader(title: "LUT")
            if layer.lut != nil {
                HStack {
                    Image(systemName: "cube.fill").foregroundColor(Theme.accent)
                    Text(layer.lutTitle.isEmpty ? "LUT" : layer.lutTitle)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Spacer()
                    Button("Remove") { model.removeLUT() }
                        .foregroundColor(.red)
                }
                SliderRow(
                    title: "Strength",
                    value: model.binding(\.lutAmount, fallback: layer.lutAmount, undoKey: "lutAmount"),
                    range: 0...1,
                    format: "%.2f")
            }
            Button { importingLUT = true } label: {
                Label(layer.lut == nil ? "Import .cube LUT" : "Replace LUT", systemImage: "square.and.arrow.down")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Theme.raised))
                    .foregroundColor(Theme.text)
            }
            .buttonStyle(.plain)
            }

            Button { model.resetColour() } label: {
                Text("Reset all colour")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(Theme.accent)
                    .frame(maxWidth: .infinity, minHeight: 40)
            }
            .buttonStyle(.plain)
        }
        .fileImporter(isPresented: $importingLUT, allowedContentTypes: [.item], allowsMultipleSelection: false) { result in
            if case .success(let urls) = result, let url = urls.first {
                model.importLUT(from: url)
            }
        }
    }

    private func curveBinding(_ index: Int) -> Binding<Double> {
        Binding(
            get: {
                let curve = model.selectedLayer?.curve ?? Grade.neutralCurve
                return index < curve.count ? curve[index] : Grade.neutralCurve[index]
            },
            set: { newValue in
                model.pushUndo("curve-\(index)")
                model.updateSelected { edited in
                    if edited.curve.count != 5 { edited.curve = Grade.neutralCurve }
                    edited.curve[index] = newValue
                }
            })
    }
}

// MARK: - Effects

struct EffectsTab: View {
    @ObservedObject var model: EditorModel
    let layer: Layer
    @State private var showingPicker = false
    @State private var collapsed: Set<UUID> = []

    var body: some View {
        VStack(spacing: 12) {
            Button { showingPicker = true } label: {
                Label("Add effect", systemImage: "plus")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Theme.accent))
                    .foregroundColor(.black)
            }
            .buttonStyle(.plain)

            if layer.effects.isEmpty {
                Text("No effects yet. Effects stack from top to bottom, and every setting can be keyframed.")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.vertical, 12)
            }

            ForEach(layer.effects) { effect in
                effectCard(effect)
            }
        }
        .sheet(isPresented: $showingPicker) {
            EffectPicker { kind in
                model.addEffect(kind)
                showingPicker = false
            }
        }
    }

    private func effectCard(_ effect: Effect) -> some View {
        let isCollapsed = collapsed.contains(effect.id)
        return VStack(spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    if isCollapsed { collapsed.remove(effect.id) } else { collapsed.insert(effect.id) }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                            .font(.system(size: 12, weight: .bold))
                        EffectThumb(kind: effect.kind)
                            .frame(width: 40, height: 40)
                        Text(effect.kind.title)
                            .font(.headline)
                            .lineLimit(1)
                    }
                    .foregroundColor(Theme.text)
                }
                .buttonStyle(.plain)
                Spacer()
                Toggle("", isOn: Binding(
                    get: { effect.enabled },
                    set: { model.setEffectEnabled(effect.id, $0) }))
                    .labelsHidden()
                    .tint(Theme.accent)
                Menu {
                    Button { model.moveEffect(effect.id, up: true) } label: { Label("Move up", systemImage: "arrow.up") }
                    Button { model.moveEffect(effect.id, up: false) } label: { Label("Move down", systemImage: "arrow.down") }
                    Button(role: .destructive) { model.removeEffect(effect.id) } label: { Label("Remove", systemImage: "trash") }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 22))
                        .foregroundColor(Theme.text)
                        .frame(width: 36, height: 36)
                }
            }

            if !isCollapsed {
                let schema = effect.kind.params
                if schema.isEmpty {
                    Text("This effect has no settings.")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(0..<schema.count, id: \.self) { i in
                    PropRow(
                        model: model,
                        ref: .effect(effect.id, i),
                        label: schema[i].name,
                        range: schema[i].range,
                        format: schema[i].format)
                }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.raised.opacity(0.6)))
        .opacity(effect.enabled ? 1 : 0.6)
    }
}

// MARK: - Style (depends on the layer kind)

struct StyleTab: View {
    @ObservedObject var model: EditorModel
    let layer: Layer
    @FocusState private var typing: Bool

    var body: some View {
        VStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Layer name").font(.subheadline.weight(.medium))
                TextField("Name", text: model.binding(\.name, fallback: layer.name, undoKey: "name"))
                    .font(.body)
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Theme.raised))
                    .focused($typing)
            }

            switch layer.kind {
            case .text:
                textControls
            case .shape:
                shapeControls
            case .drawing:
                drawingControls
            case .vector:
                vectorControls
            case .video:
                Text("Using \(String(format: "%.1f", layer.duration))s of a \(String(format: "%.1f", layer.sourceDuration))s clip. Drag the white handles on the timeline to trim.")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                AudioControls(model: model, layer: layer)
            case .image:
                Text("Drag the white handles on the timeline to change how long the image shows.")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                BigActionButton(
                    title: layer.originalMedia == nil ? "Remove background" : "Remove background again",
                    icon: "person.crop.rectangle"
                ) { Task { await model.removeBackground() } }
                if layer.originalMedia != nil {
                    BigActionButton(title: "Restore original", icon: "arrow.uturn.backward", filled: false) { model.restoreBackground() }
                }
            case .group:
                Text("\(layer.children.count) layers grouped. Moving, colour and effects on this layer apply to everything inside.")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                BigActionButton(title: "Ungroup", icon: "rectangle.3.group.bubble", filled: false) { model.ungroupSelected() }
            case .audio:
                AudioControls(model: model, layer: layer)
            }

            if typing {
                Button("Done typing") { typing = false }
                    .font(.headline)
                    .foregroundColor(Theme.accent)
            }
        }
    }

    private func colourBinding(_ key: WritableKeyPath<Layer, RGBA>, fallback: RGBA) -> Binding<Color> {
        Binding(
            get: { (model.selectedLayer?[keyPath: key] ?? fallback).swiftUIColor },
            set: { model.setColour(RGBA(uiColor: UIColor($0)), for: key) })
    }

    @ViewBuilder
    private var textControls: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Text").font(.subheadline.weight(.medium))
            TextField("Text", text: model.binding(\.text, fallback: layer.text, undoKey: "text"), axis: .vertical)
                .font(.title3)
                .lineLimit(1...5)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 10).fill(Theme.raised))
                .focused($typing)
        }
        Picker("Font", selection: model.binding(\.fontStyle, fallback: layer.fontStyle, undoKey: nil)) {
            ForEach(FontStyle.allCases, id: \.self) { style in
                Text(style.title).tag(style)
            }
        }
        .pickerStyle(.segmented)
        Picker("Weight", selection: model.binding(\.fontWeight, fallback: layer.fontWeight, undoKey: nil)) {
            ForEach(FontWeightOption.allCases, id: \.self) { weight in
                Text(weight.title).tag(weight)
            }
        }
        .pickerStyle(.segmented)
        Picker("Align", selection: model.binding(\.textAlign, fallback: layer.textAlign, undoKey: nil)) {
            ForEach(TextAlign.allCases, id: \.self) { align in
                Image(systemName: align.icon).tag(align)
            }
        }
        .pickerStyle(.segmented)
        Group {
        SliderRow(title: "Size", value: model.binding(\.fontSize, fallback: layer.fontSize, undoKey: "fontSize"), range: 10...800, format: "%.0f")
        SliderRow(title: "Letter spacing", value: model.binding(\.letterSpacing, fallback: layer.letterSpacing, undoKey: "letterSpacing"), range: -20...100, format: "%.0f")
        SliderRow(title: "Line spacing", value: model.binding(\.lineSpacing, fallback: layer.lineSpacing, undoKey: "lineSpacing"), range: -40...200, format: "%.0f")
        ColourRow(title: "Colour", colour: colourBinding(\.color, fallback: layer.color))
        SliderRow(title: "Outline", value: model.binding(\.textStrokeWidth, fallback: layer.textStrokeWidth, undoKey: "textStroke"), range: 0...40, format: "%.0f")
        if layer.textStrokeWidth > 0 {
            ColourRow(title: "Outline colour", colour: colourBinding(\.textStrokeColor, fallback: layer.textStrokeColor))
        }
        }
    }

    @ViewBuilder
    private var shapeControls: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 70), spacing: 8)], spacing: 8) {
            ForEach(ShapeKind.allCases, id: \.self) { shape in
                Button {
                    model.pushUndo()
                    model.updateSelected { $0.shape = shape }
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: shape.icon).font(.system(size: 20))
                        Text(shape.title).font(.caption2.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 58)
                    .background(RoundedRectangle(cornerRadius: 12).fill(layer.shape == shape ? Theme.accent : Theme.raised))
                    .foregroundColor(layer.shape == shape ? .black : .white)
                }
                .buttonStyle(.plain)
            }
        }
        SliderRow(title: layer.shape == .line ? "Length" : "Width", value: model.binding(\.shapeWidth, fallback: layer.shapeWidth, undoKey: "shapeWidth"), range: 10...3000, format: "%.0f")
        if layer.shape != .line {
            SliderRow(title: "Height", value: model.binding(\.shapeHeight, fallback: layer.shapeHeight, undoKey: "shapeHeight"), range: 10...3000, format: "%.0f")
        }
        if layer.shape == .rounded {
            SliderRow(title: "Corner radius", value: model.binding(\.cornerRadius, fallback: layer.cornerRadius, undoKey: "corner"), range: 0...800, format: "%.0f")
        }
        if layer.shape == .polygon || layer.shape == .star {
            SliderRow(title: layer.shape == .star ? "Points" : "Sides", value: model.binding(\.sides, fallback: layer.sides, undoKey: "sides"), range: 3...24, format: "%.0f")
        }
        if layer.shape == .star {
            SliderRow(title: "Inner size", value: model.binding(\.innerRatio, fallback: layer.innerRatio, undoKey: "inner"), range: 0.05...1, format: "%.2f")
        }
        if layer.shape != .line {
            Toggle("Fill", isOn: model.binding(\.fillEnabled, fallback: layer.fillEnabled, undoKey: nil))
                .font(.subheadline.weight(.medium))
                .tint(Theme.accent)
            if layer.fillEnabled {
                ColourRow(title: "Fill colour", colour: colourBinding(\.color, fallback: layer.color))
            }
            Toggle("Stroke", isOn: model.binding(\.strokeEnabled, fallback: layer.strokeEnabled, undoKey: nil))
                .font(.subheadline.weight(.medium))
                .tint(Theme.accent)
        }
        if layer.strokeEnabled || layer.shape == .line {
            ColourRow(title: "Stroke colour", colour: colourBinding(\.strokeColor, fallback: layer.strokeColor))
            SliderRow(title: "Stroke width", value: model.binding(\.strokeWidth, fallback: layer.strokeWidth, undoKey: "strokeWidth"), range: 1...200, format: "%.0f")
        }
    }

    @ViewBuilder
    private var drawingControls: some View {
        HStack(spacing: 10) {
            ForEach(DrawTool.allCases, id: \.self) { tool in
                Button { model.setDrawTool(tool) } label: {
                    Label(tool.title, systemImage: tool.icon)
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(RoundedRectangle(cornerRadius: 12).fill(model.drawTool == tool ? Theme.accent : Theme.raised))
                        .foregroundColor(model.drawTool == tool ? .black : .white)
                }
                .buttonStyle(.plain)
            }
        }
        Text("Brush: draw with your finger. Pen: tap to place points, drag a point to move it, then tap ✓ or close the path.")
            .font(.footnote)
            .foregroundColor(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
        ColourRow(title: "Brush colour", colour: Binding(
            get: { model.brushColor.swiftUIColor },
            set: { model.brushColor = RGBA(uiColor: UIColor($0)) }))
        SliderRow(title: "Brush size", value: $model.brushWidth, range: 1...120, format: "%.0f")
        Toggle("Smooth pen curves", isOn: $model.penSmooth)
            .font(.subheadline.weight(.medium))
            .tint(Theme.accent)
        if model.penStrokeID != nil {
            HStack(spacing: 10) {
                pathButton("Close path", "circle.dashed") { model.closePenPath(fill: false) }
                pathButton("Close & fill", "circle.fill") { model.closePenPath(fill: true) }
                pathButton("Finish", "checkmark") { model.finishPenPath() }
            }
        }
        HStack(spacing: 10) {
            pathButton("Undo stroke", "arrow.uturn.backward") { model.undoLastStroke() }
            pathButton("Clear all", "trash") { model.clearDrawing() }
        }
    }

    @ViewBuilder
    private var vectorControls: some View {
        Button { model.startVectorEditing() } label: {
            Label("Edit points", systemImage: "point.topleft.down.curvedto.point.bottomright.up")
                .font(.headline)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.accent))
                .foregroundColor(.black)
        }
        .buttonStyle(PressableStyle())
        Text("Tap the preview to add points. Drag while placing a point to curve it. Drag a point to move it, and drag its blue handles to bend it. Tap the first point to close the shape.")
            .font(.footnote)
            .foregroundColor(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
        Toggle("Closed shape", isOn: model.binding(\.pathClosed, fallback: layer.pathClosed, undoKey: nil))
            .font(.subheadline.weight(.medium))
            .tint(Theme.accent)
        Toggle("Fill", isOn: model.binding(\.fillEnabled, fallback: layer.fillEnabled, undoKey: nil))
            .font(.subheadline.weight(.medium))
            .tint(Theme.accent)
        if layer.fillEnabled {
            ColourRow(title: "Fill colour", colour: colourBinding(\.color, fallback: layer.color))
        }
        Toggle("Stroke", isOn: model.binding(\.strokeEnabled, fallback: layer.strokeEnabled, undoKey: nil))
            .font(.subheadline.weight(.medium))
            .tint(Theme.accent)
        if layer.strokeEnabled {
            ColourRow(title: "Stroke colour", colour: colourBinding(\.strokeColor, fallback: layer.strokeColor))
            SliderRow(title: "Stroke width", value: model.binding(\.strokeWidth, fallback: layer.strokeWidth, undoKey: "strokeWidth"), range: 1...200, format: "%.0f")
        }
    }

    private func pathButton(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .frame(height: 42)
                .background(RoundedRectangle(cornerRadius: 10).fill(Theme.raised))
                .foregroundColor(Theme.text)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Blend

struct BlendTab: View {
    @ObservedObject var model: EditorModel
    let layer: Layer

    var body: some View {
        VStack(spacing: 12) {
            PropRow(model: model, prop: .opacity)
            SectionHeader(title: "Blend mode")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 8)], spacing: 8) {
                ForEach(BlendMode.allCases, id: \.self) { mode in
                    Button {
                        model.pushUndo()
                        model.updateSelected { $0.blend = mode }
                    } label: {
                        Text(mode.title)
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(RoundedRectangle(cornerRadius: 10).fill(layer.blend == mode ? Theme.accent : Theme.raised))
                            .foregroundColor(layer.blend == mode ? .black : .white)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}
