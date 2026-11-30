import SwiftUI

/// Point editing on the preview: tap to add a point, drag while placing to curve it,
/// drag a point to move it, drag its blue handles to bend the curve.
struct VectorEditOverlay: View {
    @ObservedObject var model: EditorModel
    let fit: Double
    @State private var started = false

    var body: some View {
        let handles = model.vectorHandles
        let points = handles.nodes.map { scaled($0) }
        ZStack {
            Color.white.opacity(0.001)

            if points.count >= 2 {
                Path { path in
                    path.addLines(points)
                    if handles.closed { path.closeSubpath() }
                }
                .stroke(Color.white.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                .allowsHitTesting(false)
            }

            if let i = handles.selected, i < points.count {
                if let handle = handles.inHandle {
                    handleView(from: points[i], to: scaled(handle))
                }
                if let handle = handles.outHandle {
                    handleView(from: points[i], to: scaled(handle))
                }
            }

            ForEach(0..<points.count, id: \.self) { i in
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(i == handles.selected ? Theme.keySelected : Color.white)
                    .frame(width: 15, height: 15)
                    .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.black.opacity(0.6), lineWidth: 1.5))
                    .scaleEffect(i == 0 && !handles.closed && points.count >= 3 ? 1.3 : 1)
                    .position(points[i])
                    .allowsHitTesting(false)
            }
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { gesture in
                    if !started {
                        started = true
                        let start = CGPoint(x: Double(gesture.startLocation.x) / fit, y: Double(gesture.startLocation.y) / fit)
                        model.vectorBegin(at: start, radius: 26 / fit)
                    }
                    let moved = hypot(gesture.translation.width, gesture.translation.height)
                    if moved > 3 {
                        let point = CGPoint(x: Double(gesture.location.x) / fit, y: Double(gesture.location.y) / fit)
                        model.vectorMove(to: point)
                    }
                }
                .onEnded { _ in
                    started = false
                    model.vectorEnd()
                }
        )
    }

    private func scaled(_ p: CGPoint) -> CGPoint {
        CGPoint(x: Double(p.x) * fit, y: Double(p.y) * fit)
    }

    @ViewBuilder
    private func handleView(from a: CGPoint, to b: CGPoint) -> some View {
        Path { path in
            path.move(to: a)
            path.addLine(to: b)
        }
        .stroke(Theme.keySelected, lineWidth: 1.5)
        .allowsHitTesting(false)
        Circle()
            .fill(Theme.keySelected)
            .frame(width: 14, height: 14)
            .overlay(Circle().stroke(Color.white, lineWidth: 2))
            .position(b)
            .allowsHitTesting(false)
    }
}

struct VectorToolBar: View {
    @ObservedObject var model: EditorModel

    var body: some View {
        let closed = model.selectedLayer?.pathClosed ?? false
        let hasPoint = model.selectedNode != nil
        HStack(spacing: 4) {
            barButton(
                model.selectedNodeHasCurve ? "Corner" : "Curve",
                icon: model.selectedNodeHasCurve ? "triangle" : "point.topleft.down.curvedto.point.bottomright.up"
            ) { model.toggleSelectedNodeSmooth() }
            .disabled(!hasPoint)
            .opacity(hasPoint ? 1 : 0.4)

            barButton("Delete", icon: "trash") { model.deleteSelectedNode() }
                .disabled(!hasPoint)
                .opacity(hasPoint ? 1 : 0.4)

            barButton(closed ? "Open" : "Close", icon: closed ? "scissors" : "circle.dashed") { model.toggleVectorClosed() }

            barButton("Undo", icon: "arrow.uturn.backward") { model.undo() }

            Button { model.stopVectorEditing() } label: {
                Text("Done")
                    .font(.subheadline.bold())
                    .padding(.horizontal, 14)
                    .frame(height: 40)
                    .background(Capsule().fill(Color.white))
                    .foregroundColor(.black)
            }
            .buttonStyle(PressableStyle())
        }
        .padding(6)
        .background(Capsule().fill(Color.black.opacity(0.8)))
    }

    private func barButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: icon).font(.system(size: 15, weight: .semibold))
                Text(title).font(.system(size: 9, weight: .semibold))
            }
            .foregroundColor(.white)
            .frame(width: 50, height: 40)
        }
        .buttonStyle(PressableStyle())
    }
}
