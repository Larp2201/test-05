import SwiftUI

// MARK: - Value pill

struct ValuePill: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.subheadline.weight(.semibold).monospacedDigit())
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Capsule().fill(Theme.raisedHigh))
    }
}

struct SectionHeader: View {
    let title: String

    var body: some View {
        Text(title.uppercased())
            .font(.caption.weight(.bold))
            .foregroundColor(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 6)
    }
}

// MARK: - Keyframeable slider

/// A big slider for any keyframeable number, with a keyframe diamond.
/// Tap the value to reset it.
struct PropRow: View {
    @ObservedObject var model: EditorModel
    let ref: PropRef
    let label: String
    let range: ClosedRange<Double>
    let format: String

    init(model: EditorModel, ref: PropRef, label: String, range: ClosedRange<Double>, format: String) {
        self.model = model
        self.ref = ref
        self.label = label
        self.range = range
        self.format = format
    }

    init(model: EditorModel, prop: LayerProp) {
        self.model = model
        self.ref = .layer(prop)
        self.label = prop.title
        self.range = prop.range(canvas: model.project.canvasSize)
        self.format = prop.format
    }

    var body: some View {
        let current = model.value(ref)
        let hasKey = model.hasKeyAtPlayhead(ref)
        let animated = model.isAnimated(ref)
        let keySelected = hasKey && model.isSelectedKeyAtPlayhead(ref)
        VStack(spacing: 2) {
            HStack(spacing: 10) {
                Text(label)
                    .font(.subheadline.weight(.medium))
                Spacer()
                Button { model.resetProp(ref) } label: {
                    ValuePill(text: String(format: format, current))
                }
                .buttonStyle(.plain)
                Button { model.toggleKey(ref) } label: {
                    Image(systemName: hasKey ? "diamond.fill" : "diamond")
                        .font(.system(size: 21, weight: .semibold))
                        .foregroundColor(keySelected ? Theme.keySelected : (hasKey || animated ? Theme.keyframe : .secondary))
                        .scaleEffect(hasKey ? 1.08 : 1)
                        .frame(width: 44, height: 38)
                        .contentShape(Rectangle())
                        .animation(.spring(response: 0.25, dampingFraction: 0.65), value: hasKey)
                }
                .buttonStyle(PressableStyle())
            }
            Slider(
                value: Binding(
                    get: { min(max(model.value(ref), range.lowerBound), range.upperBound) },
                    set: { model.setValue($0, for: ref) }),
                in: range,
                onEditingChanged: { editing in
                    if editing { model.pushUndo() }
                })
                .tint(Theme.accent)
        }
        .padding(.vertical, 2)
    }
}

/// A big slider for a plain (not keyframeable) number.
struct SliderRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let format: String

    var body: some View {
        VStack(spacing: 2) {
            HStack {
                Text(title).font(.subheadline.weight(.medium))
                Spacer()
                ValuePill(text: String(format: format, value))
            }
            Slider(value: $value, in: range)
                .tint(Theme.accent)
        }
        .padding(.vertical, 2)
    }
}

struct ColourRow: View {
    let title: String
    let colour: Binding<Color>

    var body: some View {
        HStack {
            Text(title).font(.subheadline.weight(.medium))
            Spacer()
            ColorPicker("", selection: colour, supportsOpacity: false)
                .labelsHidden()
        }
        .frame(minHeight: 40)
    }
}

// MARK: - Tool buttons

struct ToolButtonLabel: View {
    let title: String
    let icon: String
    var tint: Color = .white
    var highlighted = false

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 21, weight: .semibold))
                .frame(height: 24)
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundColor(highlighted ? .black : tint)
        .frame(width: 74, height: 72)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(highlighted ? Theme.accent : Theme.raised))
    }
}

struct ToolButton: View {
    let title: String
    let icon: String
    var tint: Color = .white
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ToolButtonLabel(title: title, icon: icon, tint: tint)
        }
        .buttonStyle(PressableStyle())
    }
}

// MARK: - Colour wheel

/// A DaVinci-style colour wheel: drag the puck to push a colour, slider underneath for brightness.
/// Double-tap the wheel to reset it.
struct ColorWheelPad: View {
    let title: String
    @Binding var setting: WheelSetting

    var body: some View {
        VStack(spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.semibold))
            GeometryReader { geo in
                let size = min(geo.size.width, geo.size.height)
                let radius = size / 2
                ZStack {
                    Circle()
                        .fill(AngularGradient(
                            gradient: Gradient(colors: [.red, Color(red: 1, green: 0, blue: 1), .blue, .cyan, .green, .yellow, .red]),
                            center: .center))
                        .opacity(0.8)
                    Circle()
                        .fill(RadialGradient(
                            gradient: Gradient(colors: [Color(white: 0.22), Color(white: 0.22).opacity(0)]),
                            center: .center,
                            startRadius: 0,
                            endRadius: radius))
                    Circle()
                        .stroke(Color.white.opacity(0.25), lineWidth: 1)
                    Path { path in
                        path.move(to: CGPoint(x: radius, y: radius - 6))
                        path.addLine(to: CGPoint(x: radius, y: radius + 6))
                        path.move(to: CGPoint(x: radius - 6, y: radius))
                        path.addLine(to: CGPoint(x: radius + 6, y: radius))
                    }
                    .stroke(Color.white.opacity(0.4), lineWidth: 1)
                    Circle()
                        .fill(Color.white)
                        .frame(width: 18, height: 18)
                        .overlay(Circle().stroke(Color.black.opacity(0.6), lineWidth: 1.5))
                        .position(
                            x: radius + CGFloat(setting.x) * radius,
                            y: radius - CGFloat(setting.y) * radius)
                }
                .frame(width: size, height: size)
                .contentShape(Circle())
                .gesture(
                    DragGesture(minimumDistance: 1)
                        .onChanged { gesture in
                            var dx = Double((gesture.location.x - radius) / max(radius, 1))
                            var dy = Double((radius - gesture.location.y) / max(radius, 1))
                            let length = hypot(dx, dy)
                            if length > 1 {
                                dx /= length
                                dy /= length
                            }
                            var updated = setting
                            updated.x = dx
                            updated.y = dy
                            setting = updated
                        }
                )
                .onTapGesture(count: 2) {
                    var updated = setting
                    updated.x = 0
                    updated.y = 0
                    setting = updated
                }
            }
            .aspectRatio(1, contentMode: .fit)

            Slider(value: Binding(
                get: { setting.master },
                set: { newValue in
                    var updated = setting
                    updated.master = newValue
                    setting = updated
                }), in: -1...1)
                .tint(.white)
        }
    }
}
