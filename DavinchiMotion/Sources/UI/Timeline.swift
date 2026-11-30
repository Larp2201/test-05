import SwiftUI

/// Alight-style timeline: the playhead stays in the centre and everything slides under it.
/// Drag anywhere to scrub (with momentum), up and down to scroll layers, pinch to zoom.
/// Hold a clip, then drag, to move it. Tap a layer's icon on the left to show its keyframe rows.
struct TimelinePanel: View {
    @ObservedObject var model: EditorModel
    @State private var verticalOffset: Double = 0
    @State private var dragAxis: Axis?
    @State private var scrubStart: Double = 0
    @State private var verticalStart: Double = 0
    @State private var zoomStart: Double?

    static let gutter: Double = 56
    static let rowHeight: Double = 40
    static let keyRowHeight: Double = 30
    static let rowGap: Double = 6
    static let rulerHeight: Double = 22

    private struct Row: Identifiable {
        let id: String
        let layer: Layer
        let key: KeyRow?
        let y: Double
        let height: Double
    }

    private func layoutRows() -> (rows: [Row], height: Double) {
        var y = Self.rowGap
        var list: [Row] = []
        for layer in model.project.layers {
            list.append(Row(id: layer.id.uuidString, layer: layer, key: nil, y: y, height: Self.rowHeight))
            y += Self.rowHeight + Self.rowGap
            if model.expandedLayers.contains(layer.id) {
                for key in model.keyRows(for: layer) {
                    list.append(Row(id: key.id, layer: layer, key: key, y: y, height: Self.keyRowHeight))
                    y += Self.keyRowHeight + 2
                }
                y += 4
            }
        }
        return (list, y)
    }

    var body: some View {
        GeometryReader { geo in
            let width = Double(geo.size.width)
            let height = Double(geo.size.height)
            let trackWidth = max(0, width - Self.gutter)
            let pps = model.pps
            let originX = trackWidth / 2 - model.currentTime * pps
            let layout = layoutRows()
            let rowsHeight = max(0, height - Self.rulerHeight)
            let maxOffset = max(0, layout.height - rowsHeight)
            let offset = min(verticalOffset, maxOffset)

            HStack(spacing: 0) {
                // Left column: one button per layer.
                ZStack(alignment: .topLeading) {
                    Color.black.opacity(0.3)
                    ForEach(layout.rows) { row in
                        if row.key == nil {
                            GutterButton(model: model, layer: row.layer)
                                .frame(width: Self.gutter, height: row.height)
                                .offset(y: Self.rulerHeight + row.y - offset)
                        }
                    }
                }
                .frame(width: Self.gutter, height: height)
                .clipped()

                // Tracks.
                ZStack(alignment: .topLeading) {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { model.select(nil) }

                    RulerView(originX: originX, pps: pps, duration: model.duration)
                        .frame(width: trackWidth, height: Self.rulerHeight)
                        .allowsHitTesting(false)

                    ZStack(alignment: .topLeading) {
                        ForEach(layout.rows) { row in
                            if let key = row.key {
                                KeyframeRowView(model: model, layer: row.layer, row: key, originX: originX, pps: pps, width: trackWidth)
                                    .offset(y: row.y - offset)
                            } else {
                                LayerBar(model: model, layer: row.layer, pps: pps, selected: row.layer.id == model.selectedID)
                                    .offset(x: originX + row.layer.start * pps, y: row.y - offset)
                            }
                        }
                    }
                    .frame(width: trackWidth, height: rowsHeight, alignment: .topLeading)
                    .clipped()
                    .offset(y: Self.rulerHeight)

                    if model.project.layers.isEmpty {
                        Text("Your layers will show up here")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .frame(width: trackWidth, height: height)
                            .allowsHitTesting(false)
                    }

                    // Playhead.
                    ZStack(alignment: .top) {
                        Rectangle()
                            .fill(Theme.accent)
                            .frame(width: 2, height: height)
                        Triangle()
                            .fill(Theme.accent)
                            .frame(width: 12, height: 8)
                    }
                    .offset(x: trackWidth / 2 - 6)
                    .frame(width: 12, alignment: .center)
                    .allowsHitTesting(false)
                }
                .frame(width: trackWidth, height: height)
                .contentShape(Rectangle())
                .simultaneousGesture(scrubGesture(maxOffset: maxOffset))
                .simultaneousGesture(zoomGesture)
            }
        }
        .background(Theme.panel)
        .clipped()
    }

    private func scrubGesture(maxOffset: Double) -> some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { gesture in
                // Moving or trimming a clip takes over the drag.
                if model.isTimelineEditing || model.movingClipID != nil { return }
                if dragAxis == nil {
                    dragAxis = abs(gesture.translation.width) >= abs(gesture.translation.height) ? .horizontal : .vertical
                    scrubStart = model.currentTime
                    verticalStart = min(verticalOffset, maxOffset)
                    if dragAxis == .horizontal { model.beginScrub() }
                }
                if dragAxis == .horizontal {
                    model.scrub(to: scrubStart - Double(gesture.translation.width) / model.pps)
                } else {
                    verticalOffset = min(max(0, verticalStart - Double(gesture.translation.height)), maxOffset)
                }
            }
            .onEnded { gesture in
                if dragAxis == .horizontal, !model.isTimelineEditing {
                    let remaining = Double(gesture.predictedEndTranslation.width - gesture.translation.width)
                    model.fling(velocity: -remaining / model.pps * 4.5)
                }
                dragAxis = nil
            }
    }

    private var zoomGesture: some Gesture {
        MagnificationGesture()
            .onChanged { amount in
                if zoomStart == nil {
                    zoomStart = model.pps
                    model.stopFling()
                }
                model.pps = min(max((zoomStart ?? 90) * Double(amount), 8), 900)
            }
            .onEnded { _ in zoomStart = nil }
    }
}

struct Triangle: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

// MARK: - Left column button

struct GutterButton: View {
    @ObservedObject var model: EditorModel
    let layer: Layer

    var body: some View {
        let selected = model.selectedID == layer.id
        let expanded = model.expandedLayers.contains(layer.id)
        let hasKeys = !layer.keyframeTimes.isEmpty
        Button {
            if hasKeys {
                withAnimation(Theme.panelSpring) { model.toggleExpanded(layer.id) }
            }
            model.select(layer.id)
        } label: {
            HStack(spacing: 2) {
                Group {
                    if hasKeys {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .bold))
                            .rotationEffect(.degrees(expanded ? 90 : 0))
                            .foregroundColor(Theme.text)
                    } else {
                        Color.clear
                    }
                }
                .frame(width: 12)
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(layer.kind.tint.opacity(selected ? 1 : 0.55))
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .stroke(Color.white, lineWidth: selected ? 2 : 0)
                    Image(systemName: layer.hidden ? "eye.slash" : layer.kind.icon)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Theme.text)
                }
                .frame(width: 34, height: 34)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
    }
}

// MARK: - Keyframe diamond

struct KeyDiamond: View {
    let size: Double
    let selected: Bool

    var body: some View {
        Rectangle()
            .fill(selected ? Theme.keySelected : Theme.keyframe)
            .frame(width: size, height: size)
            .overlay(Rectangle().stroke(Color.black.opacity(0.55), lineWidth: 1))
            .rotationEffect(.degrees(45))
            .scaleEffect(selected ? 1.25 : 1)
            .shadow(color: selected ? Theme.keySelected.opacity(0.7) : .clear, radius: 4)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: selected)
    }
}

// MARK: - Keyframe row

struct KeyframeRowView: View {
    @ObservedObject var model: EditorModel
    let layer: Layer
    let row: KeyRow
    let originX: Double
    let pps: Double
    let width: Double

    var body: some View {
        let h = TimelinePanel.keyRowHeight
        ZStack(alignment: .topLeading) {
            Rectangle()
                .fill(Color.white.opacity(0.045))
                .frame(width: width, height: h)

            if let first = row.times.first, let last = row.times.last, last > first {
                Rectangle()
                    .fill(Color.white.opacity(0.25))
                    .frame(width: (last - first) * pps, height: 2)
                    .offset(x: originX + (layer.start + first) * pps, y: h / 2 - 1)
            }

            ForEach(Array(row.times.enumerated()), id: \.offset) { item in
                let t = item.element
                Button {
                    model.selectKey(layer: layer, ref: row.ref, time: t)
                } label: {
                    KeyDiamond(size: 12, selected: model.isKeySelected(layerID: layer.id, ref: row.ref, time: t))
                        .frame(width: 30, height: h)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .offset(x: originX + (layer.start + t) * pps - 15)
            }

            Text(row.title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(.white.opacity(0.85))
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color.black.opacity(0.6)))
                .offset(x: 6, y: 6)
                .allowsHitTesting(false)
        }
        .frame(width: width, height: h, alignment: .topLeading)
    }
}

// MARK: - Ruler

struct RulerView: View {
    let originX: Double
    let pps: Double
    let duration: Double

    var body: some View {
        Canvas { context, size in
            let width = Double(size.width)
            let height = Double(size.height)
            let major = RulerView.majorStep(pps)
            let minor = major / 5
            var index = max(0, Int(floor(-originX / pps / minor)))
            while true {
                let t = Double(index) * minor
                let x = originX + t * pps
                if x > width || t > duration + major { break }
                let isMajor = index % 5 == 0
                let tick: Double = isMajor ? 9 : 4
                context.fill(
                    Path(CGRect(x: x, y: height - tick, width: 1, height: tick)),
                    with: .color(.white.opacity(isMajor ? 0.55 : 0.25)))
                if isMajor {
                    let label = RulerView.label(Double(index / 5) * major)
                    context.draw(
                        Text(label).font(.system(size: 9, weight: .medium)).foregroundColor(.white.opacity(0.6)),
                        at: CGPoint(x: x + 3, y: 2),
                        anchor: .topLeading)
                }
                index += 1
            }
            let endX = originX + duration * pps
            context.fill(
                Path(CGRect(x: endX, y: 0, width: 1, height: height)),
                with: .color(Theme.accent.opacity(0.5)))
        }
    }

    static func majorStep(_ pps: Double) -> Double {
        for step in [0.1, 0.2, 0.5, 1, 2, 5, 10, 15, 30, 60] where step * pps >= 48 {
            return step
        }
        return 120
    }

    static func label(_ t: Double) -> String {
        if t >= 60 { return String(format: "%d:%02d", Int(t) / 60, Int(t) % 60) }
        if abs(t - t.rounded()) < 0.001 { return "\(Int(t.rounded()))s" }
        return String(format: "%.1f", t)
    }
}

// MARK: - Layer bar

struct LayerBar: View {
    @ObservedObject var model: EditorModel
    let layer: Layer
    let pps: Double
    let selected: Bool

    var body: some View {
        let width = max(layer.duration * pps, 6)
        let moving = model.movingClipID == layer.id
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(layer.kind.tint.opacity(layer.hidden || layer.muted && layer.kind == .audio ? 0.35 : 0.9))

            if layer.kind == .audio {
                AudioWaveView(layer: layer, pps: pps)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            }

            HStack(spacing: 5) {
                Image(systemName: layer.kind.icon)
                Text(layer.name).lineLimit(1)
                if !layer.effects.isEmpty {
                    Image(systemName: "sparkles")
                }
                if layer.kind == .video && layer.muted { Image(systemName: "speaker.slash") }
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundColor(Theme.text)
            .padding(.leading, selected ? 24 : 10)
            .frame(width: width, alignment: .leading)
            .clipped()

            ForEach(layer.keyframeTimes, id: \.self) { t in
                KeyDiamond(size: 9, selected: model.isKeySelected(layerID: layer.id, ref: nil, time: t))
                    .offset(x: t * pps - 4.5, y: TimelinePanel.rowHeight / 2 - 8)
                    .allowsHitTesting(false)
            }

            if selected {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(Color.white, lineWidth: 2)
                HStack(spacing: 0) {
                    handle(left: true)
                    Spacer(minLength: 0)
                    handle(left: false)
                }
            }
        }
        .frame(width: width, height: TimelinePanel.rowHeight)
        .scaleEffect(moving ? 1.04 : 1)
        .shadow(color: .black.opacity(moving ? 0.5 : 0), radius: 8, y: 4)
        .animation(.spring(response: 0.25, dampingFraction: 0.75), value: moving)
        .contentShape(Rectangle())
        .onTapGesture { model.select(layer.id) }
        .gesture(moveGesture)
    }

    /// Hold, then drag, to move the clip in time.
    private var moveGesture: some Gesture {
        LongPressGesture(minimumDuration: 0.3)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .global))
            .onChanged { value in
                switch value {
                case .second(true, let drag):
                    if model.movingClipID != layer.id {
                        model.beginClipMove(layer.id)
                    }
                    if let drag {
                        model.moveSelected(by: Double(drag.translation.width) / pps)
                    }
                default:
                    break
                }
            }
            .onEnded { _ in
                model.endTimelineEdit()
            }
    }

    private func handle(left: Bool) -> some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(Color.white)
            .frame(width: 18)
            .overlay(
                Image(systemName: left ? "chevron.compact.left" : "chevron.compact.right")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.black)
            )
            .contentShape(Rectangle().inset(by: -6))
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { gesture in
                        let delta = Double(gesture.translation.width) / pps
                        if left {
                            model.trimStart(by: delta)
                        } else {
                            model.trimEnd(by: delta)
                        }
                    }
                    .onEnded { _ in model.endTimelineEdit() }
            )
    }
}
