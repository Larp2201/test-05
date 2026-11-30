import SwiftUI
import AVFoundation

struct EditorView: View {
    @StateObject private var model: EditorModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var closing = false
    @State private var renaming = false
    @State private var renameText = ""
    @State private var showingCanvas = false
    let onClose: () -> Void

    init(projectID: UUID, onClose: @escaping () -> Void) {
        _model = StateObject(wrappedValue: EditorModel(projectID: projectID))
        self.onClose = onClose
    }

    var body: some View {
        VStack(spacing: 0) {
            EditorTopBar(model: model, onBack: close, onRename: {
                renameText = model.project.name
                renaming = true
            }, onCanvas: {
                model.pause()
                showingCanvas = true
            })
            PreviewArea(model: model)
                .frame(maxHeight: .infinity)
            TransportBar(model: model)
            TimelinePanel(model: model)
                .frame(height: model.panelExpanded ? 62 : 170)
            BottomPanel(model: model)
                .frame(height: (model.panelExpanded || (model.vectorEditing && AppSettings.shared.transformStyle != .direct)) ? 330 : 132)
        }
        .background(Theme.background.ignoresSafeArea())
        .animation(Theme.panelSpring, value: model.panelExpanded)
        .overlay(alignment: .top) {
            if let message = model.toast {
                Text(message)
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Capsule().fill(Theme.raisedHigh))
                    .padding(.top, 56)
            }
        }
        .overlay {
            if let message = model.busy {
                ZStack {
                    Color.black.opacity(0.45).ignoresSafeArea()
                    ProgressView(message)
                        .padding(24)
                        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.raised))
                }
            }
        }
        .overlay {
            if closing {
                ZStack {
                    Color.black.opacity(0.5).ignoresSafeArea()
                    ProgressView("Saving…")
                        .padding(24)
                        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.raised))
                }
            }
        }
        .sheet(isPresented: Binding(
            get: { model.exportState.isActive },
            set: { shown in if !shown { model.dismissExport() } }
        )) {
            ExportSheet(model: model)
        }
        .sheet(isPresented: $showingCanvas) {
            CanvasSheet(initial: model.canvasSettings) { settings in
                model.applyCanvas(settings)
            }
        }
        .alert("Rename project", isPresented: $renaming) {
            TextField("Name", text: $renameText)
            Button("Save") { model.renameProject(renameText) }
            Button("Cancel", role: .cancel) {}
        }
        .onChange(of: scenePhase) { phase in
            if phase != .active {
                model.pause()
                model.saveNow()
            }
        }
    }

    private func close() {
        guard !closing else { return }
        closing = true
        Task {
            await model.close()
            onClose()
            dismiss()
        }
    }
}

// MARK: - Top bar

struct EditorTopBar: View {
    @ObservedObject var model: EditorModel
    let onBack: () -> Void
    let onRename: () -> Void
    let onCanvas: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onBack) {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 17, weight: .semibold))
                    Text("Projects")
                        .font(.subheadline.weight(.medium))
                }
                .foregroundColor(Theme.text)
            }
            .buttonStyle(.plain)

            Button(action: onRename) {
                Text(model.project.name)
                    .font(.headline)
                    .lineLimit(1)
                    .foregroundColor(Theme.text)
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity)

            Button(action: onCanvas) {
                Image(systemName: "aspectratio")
                    .font(.system(size: 19))
                    .foregroundColor(Theme.text)
                    .frame(width: 38, height: 38)
            }
            .buttonStyle(PressableStyle())

            Menu {
                Button {
                    Task { await model.export() }
                } label: {
                    Label("Export video", systemImage: "film")
                }
                Button {
                    Task { await model.saveCurrentFrame() }
                } label: {
                    Label("Save current frame to Photos", systemImage: "photo")
                }
            } label: {
                Text("Export")
                    .font(.subheadline.bold())
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(Theme.accent))
                    .foregroundColor(.black)
            }
            .buttonStyle(.plain)
            .disabled(model.project.layers.isEmpty || model.exportState.isRunning)
            .opacity(model.project.layers.isEmpty ? 0.4 : 1)
        }
        .padding(.horizontal, 14)
        .frame(height: 48)
    }
}

// MARK: - Preview

struct PreviewArea: View {
    @ObservedObject var model: EditorModel

    var body: some View {
        GeometryReader { geo in
            let canvasWidth = model.project.width
            let canvasHeight = model.project.height
            let fit = max(0.0001, min(Double(geo.size.width) / canvasWidth, Double(geo.size.height) / canvasHeight))
            let shownWidth = canvasWidth * fit
            let shownHeight = canvasHeight * fit
            let originX = (Double(geo.size.width) - shownWidth) / 2
            let originY = (Double(geo.size.height) - shownHeight) / 2
            let drawing = model.drawTool != nil || model.vectorEditing

            ZStack {
                PlayerView(player: model.player)
                    .frame(width: shownWidth, height: shownHeight)
                    .overlay(Rectangle().stroke(Color.white.opacity(0.12), lineWidth: 1))

                if !drawing, !model.isPlaying, let corners = model.selectionCorners {
                    SelectionOutline(corners: corners, fit: fit)
                        .frame(width: shownWidth, height: shownHeight)
                        .allowsHitTesting(false)
                }

                if model.drawTool != nil {
                    DrawingOverlay(model: model, fit: fit)
                        .frame(width: shownWidth, height: shownHeight)
                }

                if model.vectorEditing {
                    VectorEditOverlay(model: model, fit: fit)
                        .frame(width: shownWidth, height: shownHeight)
                }

                if model.project.layers.isEmpty {
                    Text("Add media, text, shapes or a drawing below")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .allowsHitTesting(false)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .contentShape(Rectangle())
            .onTapGesture(coordinateSpace: .local) { location in
                guard model.drawTool == nil, !model.vectorEditing else { return }
                let point = CGPoint(
                    x: (Double(location.x) - originX) / fit,
                    y: (Double(location.y) - originY) / fit)
                model.selectAt(point)
            }
            .gesture(
                DragGesture(minimumDistance: 2)
                    .onChanged { gesture in
                        model.dragCanvas(
                            dx: Double(gesture.translation.width) / fit,
                            dy: Double(gesture.translation.height) / fit)
                    }
                    .onEnded { _ in model.endCanvasDrag() },
                including: (drawing || AppSettings.shared.transformStyle == .pad) ? .subviews : .all
            )
            .simultaneousGesture(
                MagnificationGesture()
                    .onChanged { amount in model.pinchCanvas(Double(amount)) }
                    .onEnded { _ in model.endCanvasPinch() },
                including: (drawing || AppSettings.shared.transformStyle == .pad) ? .subviews : .all
            )
            .simultaneousGesture(
                RotationGesture()
                    .onChanged { angle in model.rotateCanvas(by: angle.degrees) }
                    .onEnded { _ in model.endCanvasRotate() },
                including: (drawing || AppSettings.shared.transformStyle == .pad) ? .subviews : .all
            )
            .overlay(alignment: .top) {
                if model.drawTool != nil {
                    DrawToolBar(model: model)
                        .padding(.top, 6)
                        .transition(.move(edge: .top).combined(with: .opacity))
                } else if model.vectorEditing {
                    VectorToolBar(model: model)
                        .padding(.top, 6)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .animation(Theme.panelSpring, value: drawing)
        }
        .padding(8)
    }
}

struct SelectionOutline: View {
    let corners: [CGPoint]
    let fit: Double

    var body: some View {
        let points = corners.map { CGPoint(x: Double($0.x) * fit, y: Double($0.y) * fit) }
        ZStack {
            Path { path in
                path.addLines(points)
                path.closeSubpath()
            }
            .stroke(Theme.accent, style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))

            ForEach(0..<points.count, id: \.self) { i in
                Rectangle()
                    .fill(Color.white)
                    .frame(width: 9, height: 9)
                    .overlay(Rectangle().stroke(Theme.accent, lineWidth: 1.5))
                    .position(points[i])
            }
        }
    }
}

// MARK: - Drawing on the preview

struct DrawingOverlay: View {
    @ObservedObject var model: EditorModel
    let fit: Double
    @State private var started = false
    @State private var dragging: PenHandle?

    var body: some View {
        ZStack {
            Color.white.opacity(0.001)
            ForEach(model.penHandles) { handle in
                Circle()
                    .fill(handle.active ? Theme.accent : Color.white)
                    .frame(width: 16, height: 16)
                    .overlay(Circle().stroke(Color.black.opacity(0.6), lineWidth: 1.5))
                    .position(x: Double(handle.point.x) * fit, y: Double(handle.point.y) * fit)
            }
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { gesture in
                    let point = CGPoint(x: Double(gesture.location.x) / fit, y: Double(gesture.location.y) / fit)
                    switch model.drawTool {
                    case .brush:
                        if !started {
                            started = true
                            model.beginBrushStroke(at: point)
                        } else {
                            model.extendBrushStroke(to: point)
                        }
                    case .pen:
                        if !started {
                            started = true
                            let start = CGPoint(x: Double(gesture.startLocation.x) / fit, y: Double(gesture.startLocation.y) / fit)
                            dragging = model.penHandle(near: start, radius: 26 / fit)
                        }
                        if let handle = dragging {
                            model.movePenPoint(handle, to: point)
                        }
                    case nil:
                        break
                    }
                }
                .onEnded { gesture in
                    if model.drawTool == .pen {
                        if dragging == nil {
                            let point = CGPoint(x: Double(gesture.location.x) / fit, y: Double(gesture.location.y) / fit)
                            model.addPenPoint(at: point)
                        } else {
                            model.endPenPointDrag()
                        }
                    }
                    if model.drawTool == .brush {
                        model.endBrushStroke()
                    }
                    started = false
                    dragging = nil
                }
        )
    }
}

struct DrawToolBar: View {
    @ObservedObject var model: EditorModel

    var body: some View {
        HStack(spacing: 6) {
            ForEach(DrawTool.allCases, id: \.self) { tool in
                Button { model.setDrawTool(tool) } label: {
                    Image(systemName: tool.icon)
                        .font(.system(size: 16, weight: .semibold))
                        .frame(width: 40, height: 36)
                        .background(RoundedRectangle(cornerRadius: 10).fill(model.drawTool == tool ? Theme.accent : Color.clear))
                        .foregroundColor(model.drawTool == tool ? .black : .white)
                }
                .buttonStyle(.plain)
            }

            ColorPicker("", selection: Binding(
                get: { model.brushColor.swiftUIColor },
                set: { model.brushColor = RGBA(uiColor: UIColor($0)) }
            ), supportsOpacity: false)
            .labelsHidden()
            .frame(width: 36)

            if model.drawTool == .pen && model.penStrokeID != nil {
                Button { model.closePenPath(fill: false) } label: {
                    Image(systemName: "circle.dashed").frame(width: 36, height: 36)
                }
                .buttonStyle(.plain)
                Button { model.finishPenPath() } label: {
                    Image(systemName: "checkmark").frame(width: 36, height: 36)
                }
                .buttonStyle(.plain)
            }

            Button { model.undoLastStroke() } label: {
                Image(systemName: "arrow.uturn.backward").frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)

            Button { model.setDrawTool(nil) } label: {
                Text("Done")
                    .font(.subheadline.bold())
                    .padding(.horizontal, 12)
                    .frame(height: 36)
                    .background(Capsule().fill(Color.white))
                    .foregroundColor(.black)
            }
            .buttonStyle(.plain)
        }
        .foregroundColor(.white)
        .padding(6)
        .background(Capsule().fill(Color.black.opacity(0.75)))
    }
}

struct PlayerView: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerContainerView {
        let view = PlayerContainerView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspect
        view.backgroundColor = .black
        return view
    }

    func updateUIView(_ uiView: PlayerContainerView, context: Context) {
        if uiView.playerLayer.player !== player {
            uiView.playerLayer.player = player
        }
    }
}

final class PlayerContainerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

// MARK: - Transport

struct TransportBar: View {
    @ObservedObject var model: EditorModel

    var body: some View {
        HStack(spacing: 14) {
            Button { model.undo() } label: {
                Image(systemName: "arrow.uturn.backward").frame(width: 34, height: 34)
            }
            .disabled(!model.canUndo)
            .opacity(model.canUndo ? 1 : 0.35)

            Button { model.redo() } label: {
                Image(systemName: "arrow.uturn.forward").frame(width: 34, height: 34)
            }
            .disabled(!model.canRedo)
            .opacity(model.canRedo ? 1 : 0.35)

            Spacer()

            Button { model.jumpToKeyframe(next: false) } label: {
                HStack(spacing: 1) {
                    Image(systemName: "chevron.left").font(.system(size: 12, weight: .bold))
                    Image(systemName: "diamond.fill").font(.system(size: 10))
                }
                .foregroundColor(Theme.keyframe)
                .frame(width: 38, height: 34)
            }

            Button { model.togglePlay() } label: {
                Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 22))
                    .frame(width: 48, height: 40)
                    .background(Circle().fill(Theme.raised))
            }
            .buttonStyle(PressableStyle())

            Button { model.jumpToKeyframe(next: true) } label: {
                HStack(spacing: 1) {
                    Image(systemName: "diamond.fill").font(.system(size: 10))
                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold))
                }
                .foregroundColor(Theme.keyframe)
                .frame(width: 38, height: 34)
            }

            Spacer()

            if model.selectedKey != nil {
                Button { model.deleteSelectedKey() } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Theme.text)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(Theme.keySelected))
                }
                .buttonStyle(PressableStyle())
                .transition(.scale.combined(with: .opacity))
            }

            VStack(alignment: .trailing, spacing: 0) {
                Text(Timecode.string(model.currentTime, fps: model.project.fps))
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                Text(Timecode.string(model.duration, fps: model.project.fps))
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundColor(.secondary)
            }
        }
        .buttonStyle(.plain)
        .foregroundColor(Theme.text)
        .padding(.horizontal, 14)
        .frame(height: 50)
        .animation(Theme.panelSpring, value: model.selectedKey != nil)
    }
}

// MARK: - Export sheet

struct ExportSheet: View {
    @ObservedObject var model: EditorModel

    var body: some View {
        VStack(spacing: 18) {
            switch model.exportState {
            case .idle:
                EmptyView()
            case .running(let progress):
                ProgressView(value: min(max(progress, 0), 1))
                    .tint(Theme.accent)
                Text("Exporting… \(Int(progress * 100))%")
                    .font(.headline)
                Text("Keep the app open until it finishes.")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            case .done(let url, let saved):
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 52))
                    .foregroundColor(.green)
                Text(saved ? "Saved to Photos" : "Export finished")
                    .font(.headline)
                ShareLink(item: url) {
                    Label("Share video", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.bordered)
                Button("Done") { model.dismissExport() }
            case .failed(let message):
                Image(systemName: "xmark.octagon.fill")
                    .font(.system(size: 52))
                    .foregroundColor(.red)
                Text("Export failed")
                    .font(.headline)
                Text(message)
                    .font(.footnote)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                Button("Close") { model.dismissExport() }
            }
        }
        .padding(28)
        .presentationDetents([.medium])
        .interactiveDismissDisabled(model.exportState.isRunning)
    }
}
