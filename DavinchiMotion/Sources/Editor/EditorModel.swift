import SwiftUI
import AVFoundation
import PhotosUI
import Photos
import CoreImage
import UniformTypeIdentifiers

enum PanelTab: String, CaseIterable {
    case move, colour, effects, style, blend

    var title: String {
        switch self {
        case .move: return "Move"
        case .colour: return "Colour"
        case .effects: return "Effects"
        case .style: return "Style"
        case .blend: return "Blend"
        }
    }

    var icon: String {
        switch self {
        case .move: return "arrow.up.and.down.and.arrow.left.and.right"
        case .colour: return "paintpalette"
        case .effects: return "sparkles"
        case .style: return "paintbrush"
        case .blend: return "square.stack.3d.up"
        }
    }
}

enum DrawTool: String, CaseIterable {
    case brush, pen

    var title: String { self == .brush ? "Brush" : "Pen" }
    var icon: String { self == .brush ? "scribble" : "pencil.tip" }
}

enum ExportState {
    case idle
    case running(Double)
    case done(URL, Bool)
    case failed(String)

    var isActive: Bool {
        if case .idle = self { return false } else { return true }
    }

    var isRunning: Bool {
        if case .running = self { return true } else { return false }
    }
}

enum ImportError: LocalizedError {
    case unreadable, noVideoTrack

    var errorDescription: String? {
        switch self {
        case .unreadable: return "That file couldn't be read."
        case .noVideoTrack: return "That video has no picture track."
        }
    }
}

enum ExportError: LocalizedError {
    case sessionUnavailable, failed

    var errorDescription: String? {
        switch self {
        case .sessionUnavailable: return "The exporter couldn't start."
        case .failed: return "The export didn't finish."
        }
    }
}

/// A video picked from Photos, copied into the app's Media folder.
struct ImportedMovie: Transferable {
    let fileName: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(Store.media(movie.fileName))
        } importing: { received in
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let name = UUID().uuidString + "." + ext
            try FileManager.default.copyItem(at: received.file, to: Store.media(name))
            return ImportedMovie(fileName: name)
        }
    }
}

struct KeyRow: Identifiable {
    let id: String
    let ref: PropRef
    let title: String
    let times: [Double]
}

struct PenHandle: Identifiable {
    let strokeID: UUID
    let index: Int
    let point: CGPoint
    let active: Bool

    var id: String { "\(strokeID.uuidString)-\(index)" }
}

struct KeySelection: Equatable {
    let layerID: UUID
    /// nil means every property keyed at that time on the layer.
    let ref: PropRef?
    let time: Double
}

enum VectorDragTarget: Equatable {
    case node(Int)
    case handleIn(Int)
    case handleOut(Int)
    case newNode(Int)
}

/// Positions (in canvas pixels) for drawing the vector editor on the preview.
struct VectorHandles {
    var nodes: [CGPoint] = []
    var selected: Int?
    var inHandle: CGPoint?
    var outHandle: CGPoint?
    var closed = false
}

enum Haptics {
    static func light() {
        guard AppSettings.shared.haptics else { return }
        Task { @MainActor in UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    }

    static func medium() {
        guard AppSettings.shared.haptics else { return }
        Task { @MainActor in UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
    }

    static func select() {
        guard AppSettings.shared.haptics else { return }
        Task { @MainActor in UISelectionFeedbackGenerator().selectionChanged() }
    }
}

final class EditorModel: ObservableObject {
    let projectID: UUID

    @Published var project: Project {
        didSet { projectChanged(from: oldValue) }
    }
    @Published var selectedID: UUID?
    @Published var currentTime: Double = 0
    @Published var isPlaying = false
    /// Timeline zoom, in points per second.
    @Published var pps: Double = 90
    @Published var tab: PanelTab = .move
    @Published var panelExpanded = false
    @Published var expandedLayers: Set<UUID> = []
    @Published var toast: String?
    @Published var exportState: ExportState = .idle
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false

    // Drawing tools.
    @Published var drawTool: DrawTool?
    @Published var brushColor = RGBA.white
    @Published var brushWidth: Double = 14
    @Published var penSmooth = true
    @Published private(set) var penStrokeID: UUID?

    // Keyframe selection, clip moving and vector editing.
    @Published var selectedKey: KeySelection?
    @Published private(set) var movingClipID: UUID?
    @Published var vectorEditing = false
    @Published var selectedNode: Int?

    let player = AVPlayer()

    private struct CachedImage {
        let key: String
        let image: CIImage
    }

    private var undoStack: [Project] = [] { didSet { canUndo = !undoStack.isEmpty } }
    private var redoStack: [Project] = [] { didSet { canRedo = !redoStack.isEmpty } }
    private var lastUndoKey: String?
    private var source: FrameSource?
    private var trackInfo = TrackInfo()
    private var imageCache: [UUID: CachedImage] = [:]
    private var lutCache: [String: LUTData] = [:]
    private var rebuildTask: Task<Void, Never>?
    private var saveTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var dragOrigin: Layer?
    private var pinchOrigin: Layer?
    private var rotateOrigin: Layer?
    private var timelineOrigin: Layer?
    private var brushStrokeID: UUID?
    private var penDragUndoPushed = false
    private var vectorDrag: VectorDragTarget?
    private var vectorUndoPending = false
    private var flingTimer: Timer?
    private var flingVelocity: Double = 0
    private var flingLast: CFTimeInterval = 0
    private var isSeeking = false
    private var pendingSeek = false
    private var refreshScheduled = false
    private var rebuildAfterEdit = false
    private var backgroundCache: (name: String, image: CIImage)?
    private var snappedLast = false
    var padNodeOrigin: CGPoint?
    @Published var busy: String?

    init(projectID: UUID) {
        self.projectID = projectID
        var loaded = ProjectLibrary.load(projectID) ?? Project()
        loaded.id = projectID
        _project = Published(initialValue: loaded)
        player.actionAtItemEnd = .pause
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(value: 1, timescale: 60),
            queue: .main
        ) { [weak self] time in
            self?.playerTimeChanged(time.seconds)
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: nil,
            queue: .main
        ) { [weak self] note in
            self?.playerReachedEnd(note.object)
        }
        scheduleRebuild(delay: 0)
    }

    // MARK: - Derived values

    var duration: Double { project.duration }

    var selectedIndex: Int? {
        guard let id = selectedID else { return nil }
        return project.layers.firstIndex { $0.id == id }
    }

    var selectedLayer: Layer? {
        selectedIndex.map { project.layers[$0] }
    }

    var keyTolerance: Double { 0.5 / Double(project.fps) }

    /// Time inside a layer, snapped to the nearest frame.
    func localTime(of layer: Layer) -> Double {
        let fps = Double(project.fps)
        return ((currentTime - layer.start) * fps).rounded() / fps
    }

    // MARK: - Reacting to edits

    private func projectChanged(from old: Project) {
        if old.structureKey != project.structureKey {
            if timelineOrigin != nil {
                rebuildAfterEdit = true
            } else {
                scheduleRebuild()
            }
        }
        source?.snapshot = makeSnapshot(for: project, trackInfo: trackInfo)
        refreshPreview()
        scheduleSave()
        if currentTime > project.duration {
            currentTime = project.duration
        }
    }

    func makeSnapshot(for p: Project, trackInfo info: TrackInfo) -> RenderSnapshot {
        var images: [UUID: CIImage] = [:]
        var live = Set<UUID>()
        var luts: [String: LUTData] = [:]
        for layer in p.layers.flatMap({ $0.flattened }) {
            if let name = layer.lut {
                if let cached = lutCache[name] {
                    luts[name] = cached
                } else if let loaded = LUTLoader.load(url: Store.media(name)) {
                    lutCache[name] = loaded
                    luts[name] = loaded
                }
            }
            guard layer.kind != .video, layer.kind != .group, layer.kind != .audio else { continue }
            live.insert(layer.id)
            let key = layer.contentKey
            if let cached = imageCache[layer.id], cached.key == key {
                images[layer.id] = cached.image
            } else if let image = ContentRenderer.image(for: layer) {
                imageCache[layer.id] = CachedImage(key: key, image: image)
                images[layer.id] = image
            }
        }
        imageCache = imageCache.filter { live.contains($0.key) }
        var backgroundImage: CIImage?
        if let name = p.backgroundImage {
            if let cached = backgroundCache, cached.name == name {
                backgroundImage = cached.image
            } else if let loaded = CIImage(contentsOf: Store.media(name), options: [.applyOrientationProperty: true]) {
                backgroundCache = (name, loaded)
                backgroundImage = loaded
            }
        }
        return RenderSnapshot(
            canvas: p.canvasSize,
            background: p.background.ciColor,
            backgroundImage: backgroundImage,
            layers: p.layers,
            images: images,
            luts: luts,
            trackInfo: info,
            fps: p.fps)
    }

    /// When paused, re-assigning the video composition makes the player redraw the current frame.
    private func refreshPreview() {
        guard !isPlaying, !refreshScheduled else { return }
        refreshScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.016) { [weak self] in
            guard let self else { return }
            self.refreshScheduled = false
            guard !self.isPlaying,
                  let item = self.player.currentItem,
                  let composition = item.videoComposition,
                  let copy = composition.mutableCopy() as? AVVideoComposition else { return }
            item.videoComposition = copy
        }
    }

    func scheduleRebuild(delay: UInt64 = 120_000_000) {
        rebuildTask?.cancel()
        rebuildTask = Task { @MainActor [weak self] in
            if delay > 0 {
                try? await Task.sleep(nanoseconds: delay)
            }
            guard !Task.isCancelled else { return }
            await self?.rebuild()
        }
    }

    @MainActor
    private func rebuild() async {
        let buildProject = project
        do {
            let base = try await BaseClip.ensure()
            let built = try await CompositionBuilder.build(project: buildProject, base: base, renderScale: 0.5)
            if Task.isCancelled { return }
            trackInfo = built.trackInfo
            let newSource = FrameSource(makeSnapshot(for: project, trackInfo: built.trackInfo))
            let item = AVPlayerItem(asset: built.composition)
            item.videoComposition = built.makeVideoComposition(source: newSource)
            item.audioMix = built.audioMix
            item.seekingWaitsForVideoCompositionRendering = true
            source = newSource
            player.replaceCurrentItem(with: item)
            seekPlayer()
            if isPlaying { player.play() }
        } catch {
            showToast("Preview error: \(error.localizedDescription)")
        }
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    func saveNow() {
        ProjectLibrary.save(project)
    }

    func showToast(_ message: String?) {
        toast = message
        toastTask?.cancel()
        guard message != nil else { return }
        toastTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled else { return }
            self?.toast = nil
        }
    }

    /// Saves, writes a thumbnail for the home screen and stops playback.
    @MainActor
    func close() async {
        pause()
        rebuildTask?.cancel()
        saveTask?.cancel()
        saveNow()
        if let item = player.currentItem, let composition = item.videoComposition {
            let generator = AVAssetImageGenerator(asset: item.asset)
            generator.videoComposition = composition
            generator.maximumSize = CGSize(width: 480, height: 480)
            generator.requestedTimeToleranceBefore = .zero
            generator.requestedTimeToleranceAfter = .zero
            let seconds = min(currentTime, max(0, duration - 0.05))
            if let result = try? await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)) {
                let data = UIImage(cgImage: result.image).jpegData(compressionQuality: 0.8)
                try? data?.write(to: Store.thumbnailFile(projectID), options: .atomic)
            }
        }
        player.replaceCurrentItem(with: nil)
        if let observer = timeObserver {
            player.removeTimeObserver(observer)
            timeObserver = nil
        }
        if let observer = endObserver {
            NotificationCenter.default.removeObserver(observer)
            endObserver = nil
        }
    }

    // MARK: - Undo

    func pushUndo(_ key: String? = nil) {
        if let key, key == lastUndoKey { return }
        lastUndoKey = key
        undoStack.append(project)
        if undoStack.count > 80 { undoStack.removeFirst() }
        redoStack.removeAll()
    }

    func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(project)
        lastUndoKey = nil
        project = previous
        fixSelection()
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(project)
        lastUndoKey = nil
        project = next
        fixSelection()
    }

    private func fixSelection() {
        if selectedIndex == nil { select(nil) }
        if let id = penStrokeID, selectedLayer?.strokes.contains(where: { $0.id == id }) != true {
            penStrokeID = nil
        }
    }

    // MARK: - Playback

    func togglePlay() {
        isPlaying ? pause() : play()
    }

    func play() {
        guard player.currentItem != nil else { return }
        if currentTime >= duration - project.frameStep {
            currentTime = 0
            seekPlayer()
        }
        isPlaying = true
        player.play()
    }

    func pause() {
        let wasPlaying = isPlaying
        player.pause()
        isPlaying = false
        if wasPlaying {
            let t = player.currentTime().seconds
            if t.isFinite { currentTime = min(max(0, t), duration) }
        }
    }

    func scrub(to time: Double) {
        if isPlaying { pause() }
        currentTime = min(max(0, time), duration)
        seekPlayer()
    }

    /// Only one seek runs at a time; while it runs, the newest request waits.
    /// This keeps scrubbing smooth instead of piling up seeks.
    private func seekPlayer() {
        if isSeeking {
            pendingSeek = true
            return
        }
        isSeeking = true
        let target = currentTime
        player.seek(
            to: CMTime(seconds: target, preferredTimescale: 600),
            toleranceBefore: .zero,
            toleranceAfter: .zero
        ) { [weak self] _ in
            guard let self else { return }
            DispatchQueue.main.async {
                self.isSeeking = false
                if self.pendingSeek {
                    self.pendingSeek = false
                    if abs(self.currentTime - target) > 0.0001 {
                        self.seekPlayer()
                    }
                }
            }
        }
    }

    // MARK: - Scrubbing with momentum

    var isTimelineEditing: Bool { timelineOrigin != nil }

    func beginScrub() {
        stopFling()
        selectedKey = nil
        if isPlaying { pause() }
    }

    /// Keeps the timeline gliding after a flick, slowing down like a scroll view.
    func fling(velocity: Double) {
        stopFling()
        guard abs(velocity) > 0.2 else { return }
        flingVelocity = velocity
        flingLast = CACurrentMediaTime()
        flingTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            self?.flingStep()
        }
    }

    private func flingStep() {
        let now = CACurrentMediaTime()
        let dt = min(now - flingLast, 0.05)
        flingLast = now
        let next = currentTime + flingVelocity * dt
        flingVelocity *= exp(-dt * 4.5)
        currentTime = min(max(0, next), duration)
        seekPlayer()
        if abs(flingVelocity) < 0.03 || next <= 0 || next >= duration {
            stopFling()
        }
    }

    func stopFling() {
        flingTimer?.invalidate()
        flingTimer = nil
        flingVelocity = 0
    }

    private func playerTimeChanged(_ t: Double) {
        guard isPlaying, t.isFinite else { return }
        currentTime = min(max(0, t), duration)
    }

    private func playerReachedEnd(_ object: Any?) {
        guard let item = object as? AVPlayerItem, item === player.currentItem else { return }
        isPlaying = false
        currentTime = duration
    }

    // MARK: - Keyframe navigation

    func jumpToKeyframe(next: Bool) {
        let layers = selectedLayer.map { [$0] } ?? project.layers
        let times = layers.flatMap { layer in layer.keyframeTimes.map { $0 + layer.start } }.sorted()
        let eps = 0.5 / Double(project.fps)
        if next {
            if let t = times.first(where: { $0 > currentTime + eps }) { scrub(to: t) }
        } else {
            if let t = times.last(where: { $0 < currentTime - eps }) { scrub(to: t) }
        }
    }

    func selectKey(layer: Layer, ref: PropRef?, time: Double) {
        if selectedID != layer.id { select(layer.id) }
        stopFling()
        if isPlaying { pause() }
        currentTime = min(max(0, layer.start + time), duration)
        seekPlayer()
        selectedKey = KeySelection(layerID: layer.id, ref: ref, time: time)
        Haptics.select()
    }

    func isKeySelected(layerID: UUID, ref: PropRef?, time: Double) -> Bool {
        guard let s = selectedKey, s.layerID == layerID, abs(s.time - time) <= keyTolerance else { return false }
        guard let selectedRef = s.ref, let ref else { return true }
        return selectedRef == ref
    }

    /// Is this property's keyframe at the playhead the selected one?
    func isSelectedKeyAtPlayhead(_ ref: PropRef) -> Bool {
        guard let layer = selectedLayer else { return false }
        return isKeySelected(layerID: layer.id, ref: ref, time: localTime(of: layer))
    }

    func deleteSelectedKey() {
        guard let s = selectedKey, let index = project.layers.firstIndex(where: { $0.id == s.layerID }) else { return }
        let tolerance = keyTolerance
        pushUndo()
        var layer = project.layers[index]
        let refs = s.ref.map { [$0] } ?? layer.allRefs
        for ref in refs {
            layer.modifyProp(ref) { prop in
                if let i = prop.keyIndex(at: s.time, tolerance: tolerance) {
                    let held = prop.at(s.time)
                    prop.keys.remove(at: i)
                    if prop.keys.isEmpty { prop.value = held }
                }
            }
        }
        project.layers[index] = layer
        selectedKey = nil
        Haptics.medium()
    }

    func toggleExpanded(_ id: UUID) {
        if expandedLayers.contains(id) {
            expandedLayers.remove(id)
        } else {
            expandedLayers.insert(id)
        }
    }

    func keyRows(for layer: Layer) -> [KeyRow] {
        layer.allRefs.compactMap { ref in
            guard let prop = layer.prop(ref), prop.isAnimated else { return nil }
            return KeyRow(id: "\(layer.id.uuidString)-\(ref)", ref: ref, title: layer.title(of: ref), times: prop.keys.map(\.time))
        }
    }

    // MARK: - Selection and layer edits

    func select(_ id: UUID?) {
        if id != selectedID {
            selectedKey = nil
            selectedNode = nil
            if id != nil { Haptics.select() }
        }
        selectedID = id
        lastUndoKey = nil
        if selectedLayer?.kind == .audio { tab = .style }
        if selectedLayer?.kind != .drawing {
            drawTool = nil
            penStrokeID = nil
        }
        if selectedLayer?.kind != .vector {
            vectorEditing = false
        }
        if id == nil { panelExpanded = false }
    }

    func openPanel(_ newTab: PanelTab) {
        tab = newTab
        panelExpanded = true
    }

    func updateSelected(_ change: (inout Layer) -> Void) {
        guard let index = selectedIndex else { return }
        var layer = project.layers[index]
        change(&layer)
        project.layers[index] = layer
    }

    func binding<T>(_ key: WritableKeyPath<Layer, T>, fallback: T, undoKey: String?) -> Binding<T> {
        Binding(
            get: { [weak self] in self?.selectedLayer?[keyPath: key] ?? fallback },
            set: { [weak self] newValue in
                guard let self else { return }
                self.pushUndo(undoKey)
                self.updateSelected { $0[keyPath: key] = newValue }
            })
    }

    func setColour(_ colour: RGBA, for key: WritableKeyPath<Layer, RGBA>) {
        pushUndo("colour-\(key.hashValue)")
        updateSelected { $0[keyPath: key] = colour }
    }

    func renameProject(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != project.name else { return }
        project.name = trimmed
    }

    // MARK: - Keyframeable properties

    func value(_ ref: PropRef) -> Double {
        guard let layer = selectedLayer, let prop = layer.prop(ref) else { return 0 }
        return prop.at(localTime(of: layer))
    }

    func setValue(_ newValue: Double, for ref: PropRef) {
        guard let layer = selectedLayer else { return }
        if isPlaying { pause() }
        let t = localTime(of: layer)
        let tolerance = keyTolerance
        updateSelected { edited in
            edited.modifyProp(ref) { prop in prop.set(newValue, at: t, tolerance: tolerance) }
        }
    }

    func hasKeyAtPlayhead(_ ref: PropRef) -> Bool {
        guard let layer = selectedLayer, let prop = layer.prop(ref) else { return false }
        return prop.keyIndex(at: localTime(of: layer), tolerance: keyTolerance) != nil
    }

    func isAnimated(_ ref: PropRef) -> Bool {
        selectedLayer?.prop(ref)?.isAnimated ?? false
    }

    func toggleKey(_ ref: PropRef) {
        guard let layer = selectedLayer else { return }
        if isPlaying { pause() }
        let t = localTime(of: layer)
        let tolerance = keyTolerance
        pushUndo()
        updateSelected { edited in
            edited.modifyProp(ref) { prop in prop.toggleKey(at: t, tolerance: tolerance) }
        }
        expandedLayers.insert(layer.id)
        if hasKeyAtPlayhead(ref) {
            selectedKey = KeySelection(layerID: layer.id, ref: ref, time: t)
        } else {
            selectedKey = nil
        }
        Haptics.light()
    }

    func resetProp(_ ref: PropRef) {
        guard let layer = selectedLayer else { return }
        let fallback: Double
        switch ref {
        case .layer(let p):
            fallback = p.defaultValue(canvas: project.canvasSize)
        case .effect(let id, let index):
            let schema = layer.effects.first(where: { $0.id == id })?.kind.params ?? []
            fallback = index < schema.count ? schema[index].defaultValue : 0
        }
        pushUndo()
        updateSelected { edited in
            edited.modifyProp(ref) { prop in prop = AnimProp(fallback) }
        }
    }

    var easeAtPlayhead: Ease? {
        guard let layer = selectedLayer else { return nil }
        let t = localTime(of: layer)
        for ref in layer.allRefs {
            guard let prop = layer.prop(ref) else { continue }
            if let i = prop.keyIndex(at: t, tolerance: keyTolerance) {
                return prop.keys[i].ease
            }
        }
        return nil
    }

    func setEaseAtPlayhead(_ ease: Ease) {
        guard let layer = selectedLayer else { return }
        let t = localTime(of: layer)
        let tolerance = keyTolerance
        pushUndo()
        updateSelected { edited in
            for ref in edited.allRefs {
                edited.modifyProp(ref) { prop in
                    if let i = prop.keyIndex(at: t, tolerance: tolerance) {
                        prop.keys[i].ease = ease
                    }
                }
            }
        }
    }

    func resetColour() {
        pushUndo()
        updateSelected { layer in
            for p in LayerProp.colourProps {
                layer[keyPath: p.keyPath] = AnimProp(p.defaultValue(canvas: .zero))
            }
            layer.lift = WheelSetting()
            layer.gamma = WheelSetting()
            layer.gain = WheelSetting()
            layer.curve = Grade.neutralCurve
            layer.lut = nil
            layer.lutTitle = ""
            layer.lutAmount = 1
        }
    }

    func centreSelected() {
        guard let layer = selectedLayer else { return }
        let t = localTime(of: layer)
        let tolerance = keyTolerance
        let cx = project.width / 2
        let cy = project.height / 2
        pushUndo()
        updateSelected { edited in
            edited.x.set(cx, at: t, tolerance: tolerance)
            edited.y.set(cy, at: t, tolerance: tolerance)
        }
    }

    func fitSelected(fill: Bool) {
        guard let layer = selectedLayer, let size = contentSize(of: layer), size.width > 0, size.height > 0 else { return }
        let sx = project.width / Double(size.width)
        let sy = project.height / Double(size.height)
        let newScale = fill ? max(sx, sy) : min(sx, sy)
        let t = localTime(of: layer)
        let tolerance = keyTolerance
        pushUndo()
        updateSelected { edited in
            edited.scale.set(newScale, at: t, tolerance: tolerance)
        }
    }

    // MARK: - On-canvas selection

    /// The size of the layer's own picture, which its transform is based on.
    func contentSize(of layer: Layer) -> CGSize? {
        switch layer.kind {
        case .video:
            return layer.contentWidth > 0 ? CGSize(width: layer.contentWidth, height: layer.contentHeight) : nil
        case .drawing, .vector:
            return CGSize(width: layer.drawingWidth, height: layer.drawingHeight)
        case .group:
            return project.canvasSize
        case .audio:
            return nil
        default:
            return imageCache[layer.id]?.image.extent.size
        }
    }

    /// The part of the picture that has something in it (used for drawings).
    private func visibleBox(of layer: Layer, size: CGSize) -> CGRect? {
        if layer.kind == .vector {
            guard let first = layer.nodes.first else { return nil }
            var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
            for n in layer.nodes {
                for (px, py) in [(n.x, n.y), (n.x + n.inX, n.y + n.inY), (n.x + n.outX, n.y + n.outY)] {
                    minX = min(minX, px); maxX = max(maxX, px)
                    minY = min(minY, py); maxY = max(maxY, py)
                }
            }
            let pad = (layer.strokeEnabled ? layer.strokeWidth / 2 : 0) + 8
            return CGRect(x: minX - pad, y: minY - pad, width: maxX - minX + pad * 2, height: maxY - minY + pad * 2)
        }
        guard layer.kind == .drawing else { return CGRect(origin: .zero, size: size) }
        let points = layer.strokes.flatMap { $0.points }
        guard let first = points.first else { return nil }
        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for p in points {
            minX = min(minX, p.x); maxX = max(maxX, p.x)
            minY = min(minY, p.y); maxY = max(maxY, p.y)
        }
        let pad = (layer.strokes.map(\.width).max() ?? 10) / 2 + 6
        return CGRect(x: minX - pad, y: minY - pad, width: maxX - minX + pad * 2, height: maxY - minY + pad * 2)
    }

    func corners(of layer: Layer) -> [CGPoint]? {
        guard let size = contentSize(of: layer), size.width > 0,
              let box = visibleBox(of: layer, size: size) else { return nil }
        let pose = LayerGeometry.pose(layer, at: currentTime - layer.start)
        let local = [
            CGPoint(x: box.minX, y: box.minY),
            CGPoint(x: box.maxX, y: box.minY),
            CGPoint(x: box.maxX, y: box.maxY),
            CGPoint(x: box.minX, y: box.maxY)
        ]
        return local.map { LayerGeometry.canvasPoint($0, pose: pose, size: size, canvasHeight: project.height) }
    }

    var selectionCorners: [CGPoint]? {
        guard let layer = selectedLayer, currentTime >= layer.start, currentTime <= layer.end else { return nil }
        return corners(of: layer)
    }

    func selectAt(_ point: CGPoint) {
        for layer in project.layers where !layer.hidden && currentTime >= layer.start && currentTime < layer.end {
            if let c = corners(of: layer), EditorModel.polygon(c, contains: point) {
                select(layer.id)
                return
            }
        }
        select(nil)
    }

    static func polygon(_ points: [CGPoint], contains p: CGPoint) -> Bool {
        guard points.count >= 3 else { return false }
        var inside = false
        var j = points.count - 1
        for i in 0..<points.count {
            let a = points[i]
            let b = points[j]
            if (a.y > p.y) != (b.y > p.y) {
                let x = (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x
                if p.x < x { inside.toggle() }
            }
            j = i
        }
        return inside
    }

    // MARK: - Gestures on the preview

    func dragCanvas(dx: Double, dy: Double) {
        if dragOrigin == nil {
            guard let layer = selectedLayer else { return }
            if isPlaying { pause() }
            dragOrigin = layer
            pushUndo()
        }
        guard let origin = dragOrigin else { return }
        let t = localTime(of: origin)
        let tolerance = keyTolerance
        let newX = origin.x.at(t) + dx
        let newY = origin.y.at(t) + dy
        updateSelected { layer in
            layer.x.set(newX, at: t, tolerance: tolerance)
            layer.y.set(newY, at: t, tolerance: tolerance)
        }
    }

    func endCanvasDrag() { dragOrigin = nil }

    func pinchCanvas(_ magnification: Double) {
        if pinchOrigin == nil {
            guard let layer = selectedLayer else { return }
            if isPlaying { pause() }
            pinchOrigin = layer
            pushUndo()
        }
        guard let origin = pinchOrigin else { return }
        let t = localTime(of: origin)
        let tolerance = keyTolerance
        let newScale = max(0.01, origin.scale.at(t) * magnification)
        updateSelected { $0.scale.set(newScale, at: t, tolerance: tolerance) }
    }

    func endCanvasPinch() { pinchOrigin = nil }

    func rotateCanvas(by degrees: Double) {
        if rotateOrigin == nil {
            guard let layer = selectedLayer else { return }
            if isPlaying { pause() }
            rotateOrigin = layer
            pushUndo()
        }
        guard let origin = rotateOrigin else { return }
        let t = localTime(of: origin)
        let tolerance = keyTolerance
        let newRotation = origin.rotation.at(t) + degrees
        updateSelected { $0.rotation.set(newRotation, at: t, tolerance: tolerance) }
    }

    func endCanvasRotate() { rotateOrigin = nil }

    // MARK: - Timeline edits

    private func beginTimelineEdit() {
        guard timelineOrigin == nil, let layer = selectedLayer else { return }
        if isPlaying { pause() }
        timelineOrigin = layer
        pushUndo()
    }

    func moveSelected(by delta: Double) {
        beginTimelineEdit()
        guard let origin = timelineOrigin else { return }
        let snap = 10 / pps
        var newStart = max(0, origin.start + delta)
        var snapped = false
        let beatTimes = beatMarkers.filter { $0.layerID != origin.id }.map(\.time)
        if let beat = beatTimes.min(by: { abs($0 - newStart) < abs($1 - newStart) }), abs(beat - newStart) < snap {
            newStart = beat
            snapped = true
        } else if abs(newStart - currentTime) < snap {
            newStart = currentTime
            snapped = true
        } else if abs(newStart + origin.duration - currentTime) < snap {
            newStart = max(0, currentTime - origin.duration)
            snapped = true
        } else if newStart < snap {
            newStart = 0
            snapped = true
        }
        if snapped && !snappedLast { Haptics.light() }
        snappedLast = snapped
        let finalStart = newStart
        let shift = finalStart - origin.start
        updateSelected { layer in
            layer.start = finalStart
            if layer.kind == .group {
                layer.children = origin.children.map { EditorModel.shiftedInTime($0, by: shift) }
            }
        }
    }

    func trimStart(by delta: Double) {
        beginTimelineEdit()
        guard let origin = timelineOrigin else { return }
        let minDuration = project.frameStep * 2
        let lower = origin.kind == .video ? max(0, origin.start - origin.sourceIn) : 0
        let newStart = min(max(origin.start + delta, lower), origin.end - minDuration)
        let shift = newStart - origin.start
        let shiftedOrigin = origin.shiftKeyframes(by: -shift)
        updateSelected { layer in
            layer = shiftedOrigin
            layer.start = newStart
            layer.duration = origin.duration - shift
            if layer.kind == .video { layer.sourceIn = origin.sourceIn + shift }
        }
    }

    func trimEnd(by delta: Double) {
        beginTimelineEdit()
        guard let origin = timelineOrigin else { return }
        let minDuration = project.frameStep * 2
        let maxDuration = origin.kind == .video ? max(minDuration, origin.sourceDuration - origin.sourceIn) : 3600
        let newDuration = min(max(origin.duration + delta, minDuration), maxDuration)
        updateSelected { $0.duration = newDuration }
    }

    func beginClipMove(_ id: UUID) {
        if selectedID != id { select(id) }
        stopFling()
        movingClipID = id
        Haptics.medium()
    }

    func endTimelineEdit() {
        timelineOrigin = nil
        movingClipID = nil
        snappedLast = false
        if rebuildAfterEdit {
            rebuildAfterEdit = false
            scheduleRebuild(delay: 0)
        }
    }

    func splitSelected() {
        guard let index = selectedIndex else { return }
        let layer = project.layers[index]
        let cut = currentTime - layer.start
        guard cut > project.frameStep, cut < layer.duration - project.frameStep else {
            showToast("Move the playhead inside the layer to split it")
            return
        }
        if isPlaying { pause() }
        pushUndo()
        var first = layer
        first.duration = cut
        var second = layer.shiftKeyframes(by: -cut)
        second.id = UUID()
        second.children = second.children.map { EditorModel.withNewIDs($0) }
        second.start = currentTime
        second.duration = layer.duration - cut
        if second.kind == .video { second.sourceIn += cut }
        var layers = project.layers
        layers[index] = first
        layers.insert(second, at: index)
        project.layers = layers
        selectedID = second.id
    }

    func duplicateSelected() {
        guard let index = selectedIndex else { return }
        pushUndo()
        var copy = project.layers[index]
        copy.id = UUID()
        copy.children = copy.children.map { EditorModel.withNewIDs($0) }
        copy.name += " copy"
        for i in copy.effects.indices { copy.effects[i].id = UUID() }
        project.layers.insert(copy, at: index)
        selectedID = copy.id
    }

    func moveSelectedLayer(up: Bool) {
        guard let index = selectedIndex else { return }
        let target = up ? index - 1 : index + 1
        guard project.layers.indices.contains(target) else { return }
        pushUndo()
        project.layers.swapAt(index, target)
    }

    func toggleHidden() {
        pushUndo()
        updateSelected { $0.hidden.toggle() }
    }

    func toggleMuted() {
        pushUndo()
        updateSelected { $0.muted.toggle() }
    }

    func deleteSelected() {
        guard let index = selectedIndex else { return }
        pushUndo()
        project.layers.remove(at: index)
        select(nil)
    }

    // MARK: - Effects

    func addEffect(_ kind: EffectKind) {
        guard selectedLayer != nil else { return }
        pushUndo()
        updateSelected { $0.effects.append(Effect(kind: kind)) }
    }

    func removeEffect(_ id: UUID) {
        pushUndo()
        updateSelected { $0.effects.removeAll { $0.id == id } }
    }

    func moveEffect(_ id: UUID, up: Bool) {
        guard let layer = selectedLayer, let index = layer.effects.firstIndex(where: { $0.id == id }) else { return }
        let target = up ? index - 1 : index + 1
        guard layer.effects.indices.contains(target) else { return }
        pushUndo()
        updateSelected { $0.effects.swapAt(index, target) }
    }

    func setEffectEnabled(_ id: UUID, _ enabled: Bool) {
        pushUndo()
        updateSelected { layer in
            if let i = layer.effects.firstIndex(where: { $0.id == id }) {
                layer.effects[i].enabled = enabled
            }
        }
    }

    // MARK: - LUTs

    func importLUT(from url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let lut = LUTLoader.load(url: url) else {
            showToast("That file isn't a 3D .cube LUT")
            return
        }
        let name = UUID().uuidString + ".cube"
        do {
            try FileManager.default.copyItem(at: url, to: Store.media(name))
        } catch {
            showToast("Couldn't copy the LUT")
            return
        }
        lutCache[name] = lut
        let title = url.deletingPathExtension().lastPathComponent
        pushUndo()
        updateSelected { layer in
            layer.lut = name
            layer.lutTitle = title
            layer.lutAmount = 1
        }
    }

    func removeLUT() {
        pushUndo()
        updateSelected { layer in
            layer.lut = nil
            layer.lutTitle = ""
        }
    }

    // MARK: - Drawing

    func setDrawTool(_ tool: DrawTool?) {
        drawTool = tool
        if tool != .pen { penStrokeID = nil }
        if tool != nil { panelExpanded = false }
    }

    func drawingLocal(_ canvasPoint: CGPoint) -> CGPoint? {
        guard let layer = selectedLayer, layer.kind == .drawing || layer.kind == .vector else { return nil }
        let pose = LayerGeometry.pose(layer, at: currentTime - layer.start)
        let size = CGSize(width: layer.drawingWidth, height: layer.drawingHeight)
        return LayerGeometry.localPoint(canvasPoint, pose: pose, size: size, canvasHeight: project.height)
    }

    func beginBrushStroke(at canvasPoint: CGPoint) {
        guard let local = drawingLocal(canvasPoint) else { return }
        if isPlaying { pause() }
        pushUndo()
        var stroke = VectorStroke()
        stroke.points = [VPoint(x: Double(local.x), y: Double(local.y))]
        stroke.color = brushColor
        stroke.width = brushWidth
        stroke.smooth = true
        brushStrokeID = stroke.id
        penStrokeID = nil
        updateSelected { $0.strokes.append(stroke) }
    }

    func extendBrushStroke(to canvasPoint: CGPoint) {
        guard let id = brushStrokeID, let local = drawingLocal(canvasPoint) else { return }
        let point = VPoint(x: Double(local.x), y: Double(local.y))
        guard let layer = selectedLayer,
              let i = layer.strokes.firstIndex(where: { $0.id == id }) else { return }
        if let last = layer.strokes[i].points.last, hypot(last.x - point.x, last.y - point.y) < 3 { return }
        updateSelected { edited in
            if i < edited.strokes.count { edited.strokes[i].points.append(point) }
        }
    }

    func endBrushStroke() {
        brushStrokeID = nil
    }

    func addPenPoint(at canvasPoint: CGPoint) {
        guard let local = drawingLocal(canvasPoint) else { return }
        if isPlaying { pause() }
        pushUndo()
        let point = VPoint(x: Double(local.x), y: Double(local.y))
        if let id = penStrokeID, selectedLayer?.strokes.contains(where: { $0.id == id }) == true {
            updateSelected { layer in
                if let i = layer.strokes.firstIndex(where: { $0.id == id }) {
                    layer.strokes[i].points.append(point)
                }
            }
        } else {
            var stroke = VectorStroke()
            stroke.isPen = true
            stroke.points = [point]
            stroke.color = brushColor
            stroke.fillColor = brushColor
            stroke.width = brushWidth
            stroke.smooth = penSmooth
            penStrokeID = stroke.id
            updateSelected { $0.strokes.append(stroke) }
        }
    }

    var penHandles: [PenHandle] {
        guard drawTool == .pen, let layer = selectedLayer, layer.kind == .drawing else { return [] }
        let pose = LayerGeometry.pose(layer, at: currentTime - layer.start)
        let size = CGSize(width: layer.drawingWidth, height: layer.drawingHeight)
        var handles: [PenHandle] = []
        for stroke in layer.strokes where stroke.isPen {
            for (i, pt) in stroke.points.enumerated() {
                let point = LayerGeometry.canvasPoint(CGPoint(x: pt.x, y: pt.y), pose: pose, size: size, canvasHeight: project.height)
                handles.append(PenHandle(strokeID: stroke.id, index: i, point: point, active: stroke.id == penStrokeID))
            }
        }
        return handles
    }

    func penHandle(near canvasPoint: CGPoint, radius: Double) -> PenHandle? {
        var best: PenHandle?
        var bestDistance = radius
        for handle in penHandles {
            let d = Double(hypot(handle.point.x - canvasPoint.x, handle.point.y - canvasPoint.y))
            if d <= bestDistance {
                best = handle
                bestDistance = d
            }
        }
        return best
    }

    func movePenPoint(_ handle: PenHandle, to canvasPoint: CGPoint) {
        guard let local = drawingLocal(canvasPoint) else { return }
        if !penDragUndoPushed {
            pushUndo()
            penDragUndoPushed = true
        }
        let point = VPoint(x: Double(local.x), y: Double(local.y))
        updateSelected { layer in
            guard let i = layer.strokes.firstIndex(where: { $0.id == handle.strokeID }),
                  handle.index < layer.strokes[i].points.count else { return }
            layer.strokes[i].points[handle.index] = point
        }
    }

    func endPenPointDrag() {
        penDragUndoPushed = false
    }

    func finishPenPath() {
        penStrokeID = nil
    }

    func closePenPath(fill: Bool) {
        guard let id = penStrokeID else { return }
        let fillColour = brushColor
        pushUndo()
        updateSelected { layer in
            if let i = layer.strokes.firstIndex(where: { $0.id == id }) {
                layer.strokes[i].closed = true
                layer.strokes[i].filled = fill
                layer.strokes[i].fillColor = fillColour
            }
        }
        penStrokeID = nil
    }

    func undoLastStroke() {
        guard let layer = selectedLayer, !layer.strokes.isEmpty else { return }
        pushUndo()
        updateSelected { _ = $0.strokes.popLast() }
        if let id = penStrokeID, selectedLayer?.strokes.contains(where: { $0.id == id }) != true {
            penStrokeID = nil
        }
    }

    func clearDrawing() {
        pushUndo()
        updateSelected { $0.strokes.removeAll() }
        penStrokeID = nil
    }

    // MARK: - Vector shapes

    func startVectorEditing() {
        guard selectedLayer?.kind == .vector else { return }
        setDrawTool(nil)
        vectorEditing = true
        panelExpanded = false
    }

    func stopVectorEditing() {
        vectorEditing = false
        vectorDrag = nil
    }

    var vectorHandles: VectorHandles {
        guard vectorEditing, let layer = selectedLayer, layer.kind == .vector else { return VectorHandles() }
        let pose = LayerGeometry.pose(layer, at: currentTime - layer.start)
        let size = CGSize(width: layer.drawingWidth, height: layer.drawingHeight)
        let canvasHeight = project.height
        func canvas(_ x: Double, _ y: Double) -> CGPoint {
            LayerGeometry.canvasPoint(CGPoint(x: x, y: y), pose: pose, size: size, canvasHeight: canvasHeight)
        }
        var handles = VectorHandles()
        handles.nodes = layer.nodes.map { canvas($0.x, $0.y) }
        handles.closed = layer.pathClosed
        if let i = selectedNode, i < layer.nodes.count {
            let n = layer.nodes[i]
            handles.selected = i
            if n.inX != 0 || n.inY != 0 { handles.inHandle = canvas(n.x + n.inX, n.y + n.inY) }
            if n.outX != 0 || n.outY != 0 { handles.outHandle = canvas(n.x + n.outX, n.y + n.outY) }
        }
        return handles
    }

    var selectedNodeHasCurve: Bool {
        guard let i = selectedNode, let layer = selectedLayer, i < layer.nodes.count else { return false }
        return layer.nodes[i].hasCurve
    }

    private func vectorTarget(at p: CGPoint, radius: Double) -> VectorDragTarget? {
        let handles = vectorHandles
        func near(_ q: CGPoint?) -> Bool {
            guard let q else { return false }
            return Double(hypot(q.x - p.x, q.y - p.y)) <= radius
        }
        if let i = handles.selected {
            if near(handles.outHandle) { return .handleOut(i) }
            if near(handles.inHandle) { return .handleIn(i) }
        }
        var best: Int?
        var bestDistance = radius
        for (i, q) in handles.nodes.enumerated() {
            let d = Double(hypot(q.x - p.x, q.y - p.y))
            if d <= bestDistance {
                best = i
                bestDistance = d
            }
        }
        return best.map { .node($0) }
    }

    /// Touch down on the preview while editing a vector: grab a point or handle, or place a new point.
    func vectorBegin(at p: CGPoint, radius: Double) {
        guard let layer = selectedLayer, layer.kind == .vector, let local = drawingLocal(p) else { return }
        if isPlaying { pause() }
        if let target = vectorTarget(at: p, radius: radius) {
            let previous = selectedNode
            if case .node(let i) = target {
                // Tapping the first point after the last one closes the shape.
                if i == 0, previous == layer.nodes.count - 1, layer.nodes.count >= 3, !layer.pathClosed {
                    pushUndo()
                    updateSelected { $0.pathClosed = true }
                    showToast("Shape closed")
                    Haptics.medium()
                }
                selectedNode = i
                Haptics.select()
            }
            vectorDrag = target
            vectorUndoPending = true
            return
        }
        pushUndo()
        let node = VNode(x: Double(local.x), y: Double(local.y))
        let index = min((selectedNode ?? (layer.nodes.count - 1)) + 1, layer.nodes.count)
        updateSelected { $0.nodes.insert(node, at: index) }
        selectedNode = index
        vectorDrag = .newNode(index)
        vectorUndoPending = false
        Haptics.light()
    }

    func vectorMove(to p: CGPoint) {
        guard let drag = vectorDrag, let local = drawingLocal(p) else { return }
        if vectorUndoPending {
            pushUndo()
            vectorUndoPending = false
        }
        let lx = Double(local.x)
        let ly = Double(local.y)
        updateSelected { layer in
            switch drag {
            case .node(let i):
                guard i < layer.nodes.count else { return }
                layer.nodes[i].x = lx
                layer.nodes[i].y = ly
            case .handleOut(let i), .newNode(let i):
                guard i < layer.nodes.count else { return }
                let n = layer.nodes[i]
                let ox = lx - n.x
                let oy = ly - n.y
                if case .newNode = drag, hypot(ox, oy) < 8 { return }
                layer.nodes[i].outX = ox
                layer.nodes[i].outY = oy
                if n.smooth || drag == .newNode(i) {
                    layer.nodes[i].inX = -ox
                    layer.nodes[i].inY = -oy
                    layer.nodes[i].smooth = true
                }
            case .handleIn(let i):
                guard i < layer.nodes.count else { return }
                let n = layer.nodes[i]
                let ix = lx - n.x
                let iy = ly - n.y
                layer.nodes[i].inX = ix
                layer.nodes[i].inY = iy
                if n.smooth {
                    layer.nodes[i].outX = -ix
                    layer.nodes[i].outY = -iy
                }
            }
        }
    }

    func vectorEnd() {
        vectorDrag = nil
        vectorUndoPending = false
    }

    func deleteSelectedNode() {
        guard let i = selectedNode, let layer = selectedLayer, i < layer.nodes.count else { return }
        pushUndo()
        updateSelected { $0.nodes.remove(at: i) }
        selectedNode = layer.nodes.count > 1 ? max(0, i - 1) : nil
        Haptics.medium()
    }

    /// Switches the selected point between a sharp corner and a smooth curve.
    func toggleSelectedNodeSmooth() {
        guard let i = selectedNode, let layer = selectedLayer, i < layer.nodes.count else { return }
        pushUndo()
        let nodes = layer.nodes
        let n = nodes[i]
        let closed = layer.pathClosed
        updateSelected { edited in
            if n.hasCurve {
                edited.nodes[i].inX = 0
                edited.nodes[i].inY = 0
                edited.nodes[i].outX = 0
                edited.nodes[i].outY = 0
                edited.nodes[i].smooth = false
            } else {
                let prev = i > 0 ? nodes[i - 1] : (closed ? nodes[nodes.count - 1] : n)
                let next = i < nodes.count - 1 ? nodes[i + 1] : (closed ? nodes[0] : n)
                var tx = (next.x - prev.x) / 4
                var ty = (next.y - prev.y) / 4
                if tx == 0 && ty == 0 {
                    tx = 60
                    ty = 0
                }
                edited.nodes[i].outX = tx
                edited.nodes[i].outY = ty
                edited.nodes[i].inX = -tx
                edited.nodes[i].inY = -ty
                edited.nodes[i].smooth = true
            }
        }
        Haptics.light()
    }

    func toggleVectorClosed() {
        pushUndo()
        updateSelected { $0.pathClosed.toggle() }
        Haptics.light()
    }

    func addVector() {
        var layer = Layer(name: nextName("Vector", kind: .vector), kind: .vector)
        layer.drawingWidth = project.width
        layer.drawingHeight = project.height
        layer.color = .ember
        layer.fillEnabled = true
        layer.strokeEnabled = true
        layer.strokeColor = .white
        layer.strokeWidth = 8
        centre(&layer)
        insert(layer)
        selectedNode = nil
        startVectorEditing()
        showToast("Tap to add points. Drag while placing a point to curve it.")
    }

    // MARK: - Canvas settings

    var canvasSettings: CanvasSettings {
        CanvasSettings(
            width: project.width,
            height: project.height,
            fps: project.fps,
            background: project.background,
            backgroundImage: project.backgroundImage)
    }

    func applyCanvas(_ settings: CanvasSettings) {
        guard settings != canvasSettings else { return }
        pushUndo()
        var updated = project
        let dx = (settings.width - updated.width) / 2
        let dy = (settings.height - updated.height) / 2
        if dx != 0 || dy != 0 {
            for i in updated.layers.indices {
                updated.layers[i].x = updated.layers[i].x.offsetValues(by: dx)
                updated.layers[i].y = updated.layers[i].y.offsetValues(by: dy)
            }
        }
        updated.width = settings.width
        updated.height = settings.height
        updated.fps = settings.fps
        updated.background = settings.background
        updated.backgroundImage = settings.backgroundImage
        project = updated
    }

    // MARK: - Adding layers

    func nextName(_ base: String, kind: LayerKind) -> String {
        "\(base) \(project.layers.filter { $0.kind == kind }.count + 1)"
    }

    func centre(_ layer: inout Layer) {
        layer.x = AnimProp(project.width / 2)
        layer.y = AnimProp(project.height / 2)
    }

    func fitScale(width: Double, height: Double) -> Double {
        guard width > 0, height > 0 else { return 1 }
        return min(project.width / width, project.height / height)
    }

    func insert(_ layer: Layer, openTab: PanelTab? = nil) {
        if isPlaying { pause() }
        pushUndo()
        var newLayer = layer
        newLayer.start = currentTime
        project.layers.insert(newLayer, at: 0)
        select(newLayer.id)
        if let openTab { openPanel(openTab) }
    }

    func addText() {
        var layer = Layer(name: nextName("Text", kind: .text), kind: .text)
        centre(&layer)
        insert(layer, openTab: .style)
    }

    func addShape(_ shape: ShapeKind) {
        var layer = Layer(name: nextName(shape.title, kind: .shape), kind: .shape)
        layer.shape = shape
        layer.color = .ember
        switch shape {
        case .line:
            layer.fillEnabled = false
            layer.strokeEnabled = true
            layer.strokeColor = .white
            layer.strokeWidth = 16
            layer.shapeWidth = 600
        case .star:
            layer.sides = 5
        case .polygon:
            layer.sides = 6
        default:
            break
        }
        centre(&layer)
        insert(layer)
    }

    func addDrawing() {
        var layer = Layer(name: nextName("Drawing", kind: .drawing), kind: .drawing)
        layer.drawingWidth = project.width
        layer.drawingHeight = project.height
        centre(&layer)
        insert(layer)
        setDrawTool(.brush)
    }

    @MainActor
    func importMedia(_ item: PhotosPickerItem) async {
        showToast("Importing…")
        do {
            if item.supportedContentTypes.contains(where: { $0.conforms(to: .movie) }) {
                guard let movie = try await item.loadTransferable(type: ImportedMovie.self) else {
                    throw ImportError.unreadable
                }
                try await addVideo(fileName: movie.fileName)
            } else {
                guard let data = try await item.loadTransferable(type: Data.self) else {
                    throw ImportError.unreadable
                }
                let ext = item.supportedContentTypes.first?.preferredFilenameExtension ?? "jpg"
                let name = UUID().uuidString + "." + ext
                try data.write(to: Store.media(name), options: .atomic)
                try addImage(fileName: name)
            }
            showToast(nil)
        } catch {
            showToast("Import failed: \(error.localizedDescription)")
        }
    }

    @MainActor
    private func addVideo(fileName: String) async throws {
        let asset = AVURLAsset(url: Store.media(fileName))
        let length = try await asset.load(.duration).seconds
        guard length.isFinite, length > 0,
              let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw ImportError.noVideoTrack
        }
        let (natural, transform) = try await track.load(.naturalSize, .preferredTransform)
        let shown = CGRect(origin: .zero, size: natural).applying(transform)
        let width = Double(abs(shown.width))
        let height = Double(abs(shown.height))

        var layer = Layer(name: nextName("Video", kind: .video), kind: .video)
        layer.media = fileName
        layer.duration = length
        layer.sourceDuration = length
        layer.contentWidth = width
        layer.contentHeight = height
        centre(&layer)
        layer.scale = AnimProp(fitScale(width: width, height: height))
        insert(layer)
    }

    private func addImage(fileName: String) throws {
        guard let picture = CIImage(contentsOf: Store.media(fileName), options: [.applyOrientationProperty: true]) else {
            throw ImportError.unreadable
        }
        var layer = Layer(name: nextName("Image", kind: .image), kind: .image)
        layer.media = fileName
        centre(&layer)
        layer.scale = AnimProp(fitScale(width: Double(picture.extent.width), height: Double(picture.extent.height)))
        insert(layer)
    }

    // MARK: - Project settings

    func isAspect(_ preset: AspectPreset) -> Bool {
        preset.size.0 == project.width && preset.size.1 == project.height
    }

    func setAspect(_ preset: AspectPreset) {
        let (newWidth, newHeight) = preset.size
        guard newWidth != project.width || newHeight != project.height else { return }
        pushUndo()
        var updated = project
        let dx = (newWidth - updated.width) / 2
        let dy = (newHeight - updated.height) / 2
        updated.width = newWidth
        updated.height = newHeight
        for i in updated.layers.indices {
            updated.layers[i].x = updated.layers[i].x.offsetValues(by: dx)
            updated.layers[i].y = updated.layers[i].y.offsetValues(by: dy)
        }
        project = updated
    }

    func setFPS(_ fps: Int) {
        guard fps != project.fps else { return }
        pushUndo()
        project.fps = fps
    }

    func setBackground(_ colour: RGBA) {
        guard colour != project.background else { return }
        pushUndo()
        project.background = colour
    }

    // MARK: - Export

    func dismissExport() {
        if !exportState.isRunning { exportState = .idle }
    }

    @MainActor
    func export() async {
        guard !project.layers.isEmpty, !exportState.isRunning else { return }
        pause()
        setDrawTool(nil)
        stopVectorEditing()
        exportState = .running(0)
        let exportProject = project
        do {
            let base = try await BaseClip.ensure()
            let built = try await CompositionBuilder.build(project: exportProject, base: base, renderScale: 1)
            let frozen = FrameSource(makeSnapshot(for: exportProject, trackInfo: built.trackInfo))

            guard let session = AVAssetExportSession(asset: built.composition, presetName: AVAssetExportPresetHighestQuality) else {
                throw ExportError.sessionUnavailable
            }
            let safeName = exportProject.name
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { !$0.isEmpty }
                .joined(separator: "-")
            let url = Store.exportsDirectory.appendingPathComponent("\(safeName.isEmpty ? "Davinchi" : safeName)-\(EditorModel.timestamp()).mp4")
            try? FileManager.default.removeItem(at: url)
            session.outputURL = url
            session.outputFileType = .mp4
            session.videoComposition = built.makeVideoComposition(source: frozen)
            session.audioMix = built.audioMix

            let progressTask = Task { @MainActor [weak self] in
                while !Task.isCancelled {
                    self?.exportState = .running(Double(session.progress))
                    try? await Task.sleep(nanoseconds: 200_000_000)
                }
            }
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                session.exportAsynchronously { continuation.resume() }
            }
            progressTask.cancel()

            guard session.status == .completed else {
                throw session.error ?? ExportError.failed
            }

            var saved = false
            let access = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            if access == .authorized || access == .limited {
                do {
                    try await PHPhotoLibrary.shared().performChanges {
                        _ = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
                    }
                    saved = true
                } catch {
                    saved = false
                }
            }
            exportState = .done(url, saved)
        } catch {
            exportState = .failed(error.localizedDescription)
        }
    }

    private static func timestamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: Date())
    }
}
