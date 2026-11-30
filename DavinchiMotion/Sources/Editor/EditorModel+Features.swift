import SwiftUI
import AVFoundation
import Photos
import UniformTypeIdentifiers

enum PadMode: String, CaseIterable {
    case move, scale, rotate

    var title: String { rawValue.capitalized }

    var icon: String {
        switch self {
        case .move: return "arrow.up.and.down.and.arrow.left.and.right"
        case .scale: return "arrow.up.left.and.arrow.down.right"
        case .rotate: return "arrow.triangle.2.circlepath"
        }
    }
}

struct BeatMarker {
    let layerID: UUID
    let time: Double
}

extension EditorModel {
    // MARK: - Helpers

    static func withNewIDs(_ layer: Layer) -> Layer {
        var copy = layer
        copy.id = UUID()
        for i in copy.effects.indices { copy.effects[i].id = UUID() }
        copy.children = copy.children.map { withNewIDs($0) }
        return copy
    }

    static func shiftedInTime(_ layer: Layer, by delta: Double) -> Layer {
        var copy = layer
        copy.start += delta
        copy.children = copy.children.map { shiftedInTime($0, by: delta) }
        return copy
    }

    /// Every beat on the timeline, in project time.
    var beatMarkers: [BeatMarker] {
        project.layers.filter { $0.kind == .audio }.flatMap { layer in
            layer.beats.compactMap { beat -> BeatMarker? in
                let t = layer.start + (beat - layer.sourceIn)
                guard t >= layer.start, t <= layer.end else { return nil }
                return BeatMarker(layerID: layer.id, time: t)
            }
        }
    }

    // MARK: - Fit, fill, stretch

    func stretchSelected() {
        guard let layer = selectedLayer, let size = contentSize(of: layer), size.width > 0, size.height > 0 else { return }
        let t = localTime(of: layer)
        let tolerance = keyTolerance
        let sx = project.width / Double(size.width)
        let sy = project.height / Double(size.height)
        let cx = project.width / 2
        let cy = project.height / 2
        pushUndo()
        updateSelected { edited in
            edited.scale.set(1, at: t, tolerance: tolerance)
            edited.scaleX.set(sx, at: t, tolerance: tolerance)
            edited.scaleY.set(sy, at: t, tolerance: tolerance)
            edited.rotation.set(0, at: t, tolerance: tolerance)
            edited.anchorX.set(0, at: t, tolerance: tolerance)
            edited.anchorY.set(0, at: t, tolerance: tolerance)
            edited.x.set(cx, at: t, tolerance: tolerance)
            edited.y.set(cy, at: t, tolerance: tolerance)
        }
        Haptics.light()
    }

    /// Fit or fill the frame, centred and straight.
    func fitFrame(fill: Bool) {
        guard let layer = selectedLayer else { return }
        let t = localTime(of: layer)
        let tolerance = keyTolerance
        let cx = project.width / 2
        let cy = project.height / 2
        fitSelected(fill: fill)
        updateSelected { edited in
            edited.scaleX.set(1, at: t, tolerance: tolerance)
            edited.scaleY.set(1, at: t, tolerance: tolerance)
            edited.rotation.set(0, at: t, tolerance: tolerance)
            edited.x.set(cx, at: t, tolerance: tolerance)
            edited.y.set(cy, at: t, tolerance: tolerance)
        }
        Haptics.light()
    }

    // MARK: - Stroke and shadow shortcuts

    func addQuickEffect(_ kind: EffectKind) {
        addEffect(kind)
        openPanel(.effects)
    }

    // MARK: - Groups

    func groupLayers(_ ids: Set<UUID>) {
        let members = project.layers.filter { ids.contains($0.id) }
        guard members.count >= 2 else {
            showToast("Pick at least two layers to group")
            return
        }
        if isPlaying { pause() }
        pushUndo()
        let firstIndex = project.layers.firstIndex { ids.contains($0.id) } ?? 0
        var group = Layer(name: nextName("Group", kind: .group), kind: .group)
        group.children = members
        let start = members.map(\.start).min() ?? 0
        group.start = start
        group.duration = max((members.map(\.end).max() ?? start + 1) - start, project.frameStep * 2)
        centre(&group)
        var layers = project.layers.filter { !ids.contains($0.id) }
        layers.insert(group, at: min(firstIndex, layers.count))
        project.layers = layers
        select(group.id)
        Haptics.medium()
    }

    func ungroupSelected() {
        guard let index = selectedIndex, project.layers[index].kind == .group else { return }
        if isPlaying { pause() }
        pushUndo()
        var layers = project.layers
        let group = layers.remove(at: index)
        layers.insert(contentsOf: group.children, at: index)
        project.layers = layers
        select(nil)
        if !group.effects.isEmpty || group.keyframeTimes.count > 0 {
            showToast("Ungrouped. The group's own movement and effects were removed.")
        }
        Haptics.medium()
    }

    // MARK: - Audio

    @MainActor
    func importAudio(from url: URL) async {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let ext = url.pathExtension.isEmpty ? "m4a" : url.pathExtension
        let name = UUID().uuidString + "." + ext
        do {
            try FileManager.default.copyItem(at: url, to: Store.media(name))
            await addAudioLayer(media: name, title: url.deletingPathExtension().lastPathComponent)
        } catch {
            showToast("Couldn't add that sound")
        }
    }

    @MainActor
    func addAudioLayer(media: String, title: String, sourceIn: Double = 0, length: Double? = nil, start: Double? = nil, select shouldSelect: Bool = true) async {
        let asset = AVURLAsset(url: Store.media(media))
        guard let total = try? await asset.load(.duration).seconds, total.isFinite, total > 0 else {
            showToast("That file has no sound")
            return
        }
        if isPlaying { pause() }
        pushUndo()
        var layer = Layer(name: title.isEmpty ? nextName("Audio", kind: .audio) : title, kind: .audio)
        layer.media = media
        layer.sourceDuration = total
        layer.sourceIn = sourceIn
        layer.duration = min(length ?? total, total - sourceIn)
        layer.start = start ?? currentTime
        project.layers.append(layer)
        if shouldSelect { select(layer.id) }
        await refreshWaveform(layer.id)
    }

    @MainActor
    func refreshWaveform(_ id: UUID) async {
        guard let layer = project.layers.first(where: { $0.id == id }), let media = layer.media else { return }
        guard let samples = try? await AudioTools.loadMono(url: Store.media(media)) else { return }
        let wave = AudioTools.waveform(samples)
        if let i = project.layers.firstIndex(where: { $0.id == id }) {
            project.layers[i].waveform = wave
        }
    }

    @MainActor
    func extractAudio() async {
        guard let layer = selectedLayer, layer.kind == .video, let media = layer.media else { return }
        let asset = AVURLAsset(url: Store.media(media))
        guard let tracks = try? await asset.loadTracks(withMediaType: .audio), !tracks.isEmpty else {
            showToast("This clip has no sound")
            return
        }
        let videoID = layer.id
        await addAudioLayer(
            media: media,
            title: "\(layer.name) audio",
            sourceIn: layer.sourceIn,
            length: layer.duration,
            start: layer.start,
            select: false)
        if let i = project.layers.firstIndex(where: { $0.id == videoID }) {
            project.layers[i].muted = true
        }
        showToast("Audio pulled out onto its own layer")
        Haptics.medium()
    }

    @MainActor
    func addSoundEffect(_ effect: SoundEffect) async {
        do {
            let name = try AudioTools.soundEffectFile(effect)
            await addAudioLayer(media: name, title: effect.title)
        } catch {
            showToast("Couldn't make that sound")
        }
    }

    func addBeatAtPlayhead() {
        guard let layer = selectedLayer, layer.kind == .audio else { return }
        let sourceTime = layer.sourceIn + (currentTime - layer.start)
        pushUndo()
        updateSelected { edited in
            edited.beats.removeAll { abs($0 - sourceTime) < 0.05 }
            edited.beats.append(sourceTime)
            edited.beats.sort()
        }
        Haptics.light()
    }

    func clearBeats() {
        pushUndo()
        updateSelected { $0.beats.removeAll() }
    }

    @MainActor
    func autoBeats() async {
        guard let layer = selectedLayer, layer.kind == .audio, let media = layer.media else { return }
        busy = "Finding beats…"
        defer { busy = nil }
        guard let samples = try? await AudioTools.loadMono(url: Store.media(media)) else {
            showToast("Couldn't read the sound")
            return
        }
        let found = await Task.detached { AudioTools.detectBeats(samples) }.value
        guard !found.isEmpty else {
            showToast("No clear beats found")
            return
        }
        pushUndo()
        if let i = project.layers.firstIndex(where: { $0.id == layer.id }) {
            project.layers[i].beats = found
        }
        showToast("Found \(found.count) beats. Clips snap to them when you move them.")
        Haptics.medium()
    }

    @MainActor
    func setAudioFX(_ fx: AudioFX) async {
        guard let layer = selectedLayer, layer.kind == .audio || layer.kind == .video, let media = layer.media else { return }
        guard fx != layer.audioFX else { return }
        if layer.kind == .video {
            // Pull the sound out first so the picture isn't touched.
            await extractAudio()
            guard let audio = project.layers.last(where: { $0.kind == .audio }) else { return }
            select(audio.id)
            await setAudioFX(fx)
            return
        }
        let original = layer.originalMedia ?? media
        if fx == .none {
            pushUndo()
            updateSelected { edited in
                edited.media = original
                edited.originalMedia = nil
                edited.audioFX = .none
            }
            return
        }
        busy = "Applying \(fx.title.lowercased())…"
        defer { busy = nil }
        do {
            let output = try await AudioTools.process(source: Store.media(original), fx: fx)
            let id = layer.id
            pushUndo()
            if let i = project.layers.firstIndex(where: { $0.id == id }) {
                project.layers[i].media = output.lastPathComponent
                project.layers[i].originalMedia = original
                project.layers[i].audioFX = fx
                if project.layers[i].sourceDuration < project.layers[i].sourceIn + project.layers[i].duration {
                    project.layers[i].sourceDuration = project.layers[i].sourceIn + project.layers[i].duration
                }
            }
            Haptics.medium()
        } catch {
            showToast(error.localizedDescription)
        }
    }

    // MARK: - Background removal

    @MainActor
    func removeBackground() async {
        guard let layer = selectedLayer, layer.kind == .image, let media = layer.media else { return }
        busy = "Removing background…"
        defer { busy = nil }
        do {
            let source = layer.originalMedia ?? media
            let cut = try await BackgroundRemover.removeBackground(from: Store.media(source))
            pushUndo()
            updateSelected { edited in
                edited.originalMedia = source
                edited.media = cut
            }
            Haptics.medium()
        } catch {
            showToast(error.localizedDescription)
        }
    }

    func restoreBackground() {
        guard let layer = selectedLayer, let original = layer.originalMedia, layer.kind == .image else { return }
        pushUndo()
        updateSelected { edited in
            edited.media = original
            edited.originalMedia = nil
        }
    }

    // MARK: - Save the current frame

    @MainActor
    func saveCurrentFrame() async {
        pause()
        busy = "Saving frame…"
        defer { busy = nil }
        do {
            let base = try await BaseClip.ensure()
            let built = try await CompositionBuilder.build(project: project, base: base, renderScale: 1)
            let source = FrameSource(makeSnapshot(for: project, trackInfo: built.trackInfo))
            let generator = AVAssetImageGenerator(asset: built.composition)
            generator.videoComposition = built.makeVideoComposition(source: source)
            generator.requestedTimeToleranceBefore = .zero
            generator.requestedTimeToleranceAfter = .zero
            let time = min(currentTime, max(0, duration - project.frameStep))
            let result = try await generator.image(at: CMTime(seconds: time, preferredTimescale: 600))
            guard let png = UIImage(cgImage: result.image).pngData() else { throw ExportError.failed }
            let access = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard access == .authorized || access == .limited else {
                showToast("Allow Photos access in Settings to save frames")
                return
            }
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetCreationRequest.forAsset().addResource(with: .photo, data: png, options: nil)
            }
            showToast("Frame saved to Photos")
            Haptics.medium()
        } catch {
            showToast("Couldn't save the frame: \(error.localizedDescription)")
        }
    }

    // MARK: - Speed graphs

    /// The graph for the keyframe at the playhead (the selected property's, if one is selected).
    var curveAtPlayhead: [CurvePoint]? {
        guard let layer = selectedLayer else { return nil }
        let t = localTime(of: layer)
        let refs = selectedKey?.ref.map { [$0] } ?? layer.allRefs
        for ref in refs {
            guard let prop = layer.prop(ref), let i = prop.keyIndex(at: t, tolerance: keyTolerance) else { continue }
            let key = prop.keys[i]
            switch key.ease {
            case .custom: return key.curve ?? EaseCurve.linear
            case .smooth: return EaseCurve.presets[3].1
            case .linear: return EaseCurve.linear
            case .hold: return [CurvePoint(x: 0.98, y: 0)]
            }
        }
        return nil
    }

    func setCurveAtPlayhead(_ points: [CurvePoint]) {
        guard let layer = selectedLayer else { return }
        let t = localTime(of: layer)
        let tolerance = keyTolerance
        let refs = selectedKey?.ref.map { [$0] } ?? layer.allRefs
        let curve = EaseCurve.normalised(points).filter { $0.x > 0 && $0.x < 1 }
        pushUndo()
        updateSelected { edited in
            for ref in refs {
                edited.modifyProp(ref) { prop in
                    if let i = prop.keyIndex(at: t, tolerance: tolerance) {
                        prop.keys[i].ease = .custom
                        prop.keys[i].curve = curve
                    }
                }
            }
        }
        Haptics.light()
    }

    // MARK: - Move pad (Alight-style)

    func padChanged(_ mode: PadMode, translation: CGSize, speed: Double) {
        let k = project.width / 320 * 0.6 * speed
        switch mode {
        case .move:
            dragCanvas(dx: Double(translation.width) * k, dy: Double(translation.height) * k)
        case .scale:
            pinchCanvas(exp(Double(translation.width - translation.height) * 0.004 * speed))
        case .rotate:
            rotateCanvas(by: Double(translation.width) * 0.5 * speed)
        }
    }

    func padEnded() {
        endCanvasDrag()
        endCanvasPinch()
        endCanvasRotate()
    }

    /// While editing a vector: moves the selected point, or the whole shape if no point is selected.
    func vectorPadChanged(translation: CGSize, speed: Double) {
        guard let i = selectedNode, let layer = selectedLayer, layer.kind == .vector, i < layer.nodes.count else {
            padChanged(.move, translation: translation, speed: speed)
            return
        }
        if padNodeOrigin == nil {
            let nodes = vectorHandles.nodes
            guard i < nodes.count else { return }
            padNodeOrigin = nodes[i]
            pushUndo()
        }
        guard let origin = padNodeOrigin else { return }
        let k = project.width / 320 * 0.5 * speed
        let target = CGPoint(x: Double(origin.x) + Double(translation.width) * k, y: Double(origin.y) + Double(translation.height) * k)
        guard let local = drawingLocal(target) else { return }
        updateSelected { edited in
            guard i < edited.nodes.count else { return }
            edited.nodes[i].x = Double(local.x)
            edited.nodes[i].y = Double(local.y)
        }
    }

    func vectorPadEnded() {
        padNodeOrigin = nil
        padEnded()
    }
}
