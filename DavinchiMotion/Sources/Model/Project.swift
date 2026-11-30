import Foundation
import CoreGraphics

// MARK: - Tolerant decoding

extension KeyedDecodingContainer {
    /// Reads a value if it's there and valid, otherwise uses the fallback.
    /// This lets older projects open after new settings are added.
    func value<T: Decodable>(_ key: Key, _ fallback: T) -> T {
        (try? decodeIfPresent(T.self, forKey: key)) ?? fallback
    }
}

// MARK: - Keyframes

enum Ease: String, Codable, CaseIterable {
    case linear, smooth, hold, custom

    var title: String {
        switch self {
        case .linear: return "Linear"
        case .smooth: return "Smooth"
        case .hold: return "Hold"
        case .custom: return "Graph"
        }
    }
}

/// A point on a speed graph. x is time (0...1) between two keyframes, y is progress
/// (0 = first keyframe's value, 1 = second). y can go past 0...1 to overshoot.
struct CurvePoint: Codable, Equatable, Hashable {
    var x: Double
    var y: Double
}

enum EaseCurve {
    static let linear = [CurvePoint(x: 0, y: 0), CurvePoint(x: 1, y: 1)]

    static let presets: [(String, [CurvePoint])] = [
        ("Linear", linear),
        ("Ease in", [CurvePoint(x: 0, y: 0), CurvePoint(x: 0.5, y: 0.15), CurvePoint(x: 1, y: 1)]),
        ("Ease out", [CurvePoint(x: 0, y: 0), CurvePoint(x: 0.5, y: 0.85), CurvePoint(x: 1, y: 1)]),
        ("Ease in-out", [CurvePoint(x: 0, y: 0), CurvePoint(x: 0.3, y: 0.06), CurvePoint(x: 0.7, y: 0.94), CurvePoint(x: 1, y: 1)]),
        ("Snap", [CurvePoint(x: 0, y: 0), CurvePoint(x: 0.15, y: 0.75), CurvePoint(x: 0.4, y: 0.97), CurvePoint(x: 1, y: 1)]),
        ("Overshoot", [CurvePoint(x: 0, y: 0), CurvePoint(x: 0.55, y: 1.18), CurvePoint(x: 0.8, y: 0.97), CurvePoint(x: 1, y: 1)]),
        ("Anticipate", [CurvePoint(x: 0, y: 0), CurvePoint(x: 0.3, y: -0.15), CurvePoint(x: 1, y: 1)]),
        ("Bounce", [CurvePoint(x: 0, y: 0), CurvePoint(x: 0.4, y: 1), CurvePoint(x: 0.6, y: 0.75), CurvePoint(x: 0.8, y: 1), CurvePoint(x: 0.9, y: 0.93), CurvePoint(x: 1, y: 1)])
    ]

    /// Smooth curve through the points (monotone in x, endpoints at 0 and 1).
    static func evaluate(_ raw: [CurvePoint], _ x: Double) -> Double {
        let pts = normalised(raw)
        let x = min(max(x, 0), 1)
        guard pts.count >= 2 else { return x }
        var i = 0
        while i < pts.count - 2 && x > pts[i + 1].x { i += 1 }
        let a = pts[i], b = pts[i + 1]
        let span = max(b.x - a.x, 0.0001)
        let u = (x - a.x) / span
        func slope(_ k: Int) -> Double {
            if k == 0 { return (pts[1].y - pts[0].y) / max(pts[1].x - pts[0].x, 0.0001) }
            if k == pts.count - 1 { return (pts[k].y - pts[k - 1].y) / max(pts[k].x - pts[k - 1].x, 0.0001) }
            return (pts[k + 1].y - pts[k - 1].y) / max(pts[k + 1].x - pts[k - 1].x, 0.0001)
        }
        let m0 = slope(i) * span
        let m1 = slope(i + 1) * span
        let u2 = u * u, u3 = u2 * u
        return (2 * u3 - 3 * u2 + 1) * a.y + (u3 - 2 * u2 + u) * m0 + (-2 * u3 + 3 * u2) * b.y + (u3 - u2) * m1
    }

    static func normalised(_ raw: [CurvePoint]) -> [CurvePoint] {
        var inner = raw.filter { $0.x > 0.001 && $0.x < 0.999 }.sorted { $0.x < $1.x }
        inner = inner.map { CurvePoint(x: $0.x, y: min(max($0.y, -1), 2)) }
        return [CurvePoint(x: 0, y: 0)] + inner + [CurvePoint(x: 1, y: 1)]
    }
}

struct Keyframe: Codable, Equatable {
    /// Seconds from the start of the layer, so animation moves with the clip.
    var time: Double
    var value: Double
    /// Easing used from this keyframe to the next one.
    var ease: Ease = .smooth
    /// The speed graph, used when ease is .custom.
    var curve: [CurvePoint]? = nil
}

/// A number that can either be a fixed value or animated with keyframes.
struct AnimProp: Codable, Equatable {
    var value: Double
    var keys: [Keyframe] = []

    enum CodingKeys: String, CodingKey { case value, keys }

    init(_ value: Double) {
        self.value = value
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        value = c.value(.value, 0.0)
        keys = c.value(.keys, [Keyframe]())
    }

    var isAnimated: Bool { !keys.isEmpty }

    /// The value at a time in seconds from the start of the layer.
    func at(_ t: Double) -> Double {
        guard let first = keys.first, let last = keys.last else { return value }
        if t <= first.time { return first.value }
        if t >= last.time { return last.value }
        for i in 0..<(keys.count - 1) {
            let a = keys[i]
            let b = keys[i + 1]
            guard t >= a.time, t <= b.time else { continue }
            let span = b.time - a.time
            var p = span > 0 ? (t - a.time) / span : 1
            switch a.ease {
            case .linear: break
            case .smooth: p = p * p * (3 - 2 * p)
            case .hold: p = 0
            case .custom: p = EaseCurve.evaluate(a.curve ?? EaseCurve.linear, p)
            }
            return a.value + (b.value - a.value) * p
        }
        return last.value
    }

    func keyIndex(at t: Double, tolerance: Double) -> Int? {
        keys.firstIndex { abs($0.time - t) <= tolerance }
    }

    /// Sets the value. Once a property has keyframes, editing it adds or updates a keyframe.
    mutating func set(_ newValue: Double, at t: Double, tolerance: Double) {
        if keys.isEmpty {
            value = newValue
            return
        }
        if let i = keyIndex(at: t, tolerance: tolerance) {
            keys[i].value = newValue
        } else {
            keys.append(Keyframe(time: t, value: newValue))
            keys.sort { $0.time < $1.time }
        }
    }

    mutating func toggleKey(at t: Double, tolerance: Double) {
        let current = at(t)
        if let i = keyIndex(at: t, tolerance: tolerance) {
            keys.remove(at: i)
            if keys.isEmpty { value = current }
        } else {
            keys.append(Keyframe(time: t, value: current))
            keys.sort { $0.time < $1.time }
        }
    }

    func shifted(by delta: Double) -> AnimProp {
        var copy = self
        for i in copy.keys.indices { copy.keys[i].time += delta }
        return copy
    }

    func offsetValues(by delta: Double) -> AnimProp {
        var copy = self
        copy.value += delta
        for i in copy.keys.indices { copy.keys[i].value += delta }
        return copy
    }
}

// MARK: - Small value types

struct RGBA: Codable, Equatable, Hashable {
    var r: Double
    var g: Double
    var b: Double
    var a: Double = 1

    static let white = RGBA(r: 1, g: 1, b: 1)
    static let black = RGBA(r: 0, g: 0, b: 0)
    static let ember = RGBA(r: 1, g: 0.42, b: 0.21)
}

/// One colour wheel: puck position in a unit circle, plus a brightness slider.
struct WheelSetting: Codable, Equatable {
    var x: Double = 0
    var y: Double = 0
    var master: Double = 0

    var isNeutral: Bool { abs(x) < 0.001 && abs(y) < 0.001 && abs(master) < 0.001 }
}

/// One point of a vector shape, with bezier handles stored relative to the point.
struct VNode: Codable, Equatable, Hashable {
    var x: Double
    var y: Double
    var inX: Double = 0
    var inY: Double = 0
    var outX: Double = 0
    var outY: Double = 0
    var smooth = false

    var hasCurve: Bool { inX != 0 || inY != 0 || outX != 0 || outY != 0 }
}

struct VPoint: Codable, Equatable, Hashable {
    var x: Double
    var y: Double
}

/// A brush stroke or pen path inside a drawing layer, in the layer's own pixels.
struct VectorStroke: Identifiable, Codable, Equatable, Hashable {
    var id = UUID()
    var points: [VPoint] = []
    var color = RGBA.white
    var fillColor = RGBA.ember
    var width: Double = 12
    var closed = false
    var filled = false
    var smooth = true
    var isPen = false

    enum CodingKeys: String, CodingKey {
        case id, points, color, fillColor, width, closed, filled, smooth, isPen
    }
}

extension VectorStroke {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(.id, UUID())
        points = c.value(.points, [VPoint]())
        color = c.value(.color, RGBA.white)
        fillColor = c.value(.fillColor, RGBA.ember)
        width = c.value(.width, 12.0)
        closed = c.value(.closed, false)
        filled = c.value(.filled, false)
        smooth = c.value(.smooth, true)
        isPen = c.value(.isPen, false)
    }
}

// MARK: - Options

enum LayerKind: String, Codable {
    case video, image, text, shape, drawing, vector, group, audio
}

enum AudioFX: String, Codable, CaseIterable {
    case none, deeper, higher, underwater, reverb, bassBoost, telephone, robot

    var title: String {
        switch self {
        case .none: return "Original"
        case .deeper: return "Deeper"
        case .higher: return "Higher"
        case .underwater: return "Underwater"
        case .reverb: return "Reverb"
        case .bassBoost: return "Bass boost"
        case .telephone: return "Phone"
        case .robot: return "Robot"
        }
    }

    var icon: String {
        switch self {
        case .none: return "waveform"
        case .deeper: return "arrow.down.circle"
        case .higher: return "arrow.up.circle"
        case .underwater: return "drop.fill"
        case .reverb: return "building.columns"
        case .bassBoost: return "speaker.wave.3.fill"
        case .telephone: return "phone.fill"
        case .robot: return "cpu"
        }
    }
}

enum ShapeKind: String, Codable, CaseIterable {
    case rectangle
    case rounded
    case circle = "ellipse"
    case triangle, star, polygon, line

    var title: String {
        switch self {
        case .rectangle: return "Square"
        case .rounded: return "Rounded"
        case .circle: return "Circle"
        case .triangle: return "Triangle"
        case .star: return "Star"
        case .polygon: return "Polygon"
        case .line: return "Line"
        }
    }

    var icon: String {
        switch self {
        case .rectangle: return "square.fill"
        case .rounded: return "app.fill"
        case .circle: return "circle.fill"
        case .triangle: return "triangle.fill"
        case .star: return "star.fill"
        case .polygon: return "hexagon.fill"
        case .line: return "line.diagonal"
        }
    }
}

enum FontStyle: String, Codable, CaseIterable {
    case standard, rounded, serif, mono

    var title: String {
        switch self {
        case .standard: return "Sans"
        case .rounded: return "Rounded"
        case .serif: return "Serif"
        case .mono: return "Mono"
        }
    }
}

enum FontWeightOption: String, Codable, CaseIterable {
    case regular, medium, bold, heavy, black

    var title: String { rawValue.capitalized }
}

enum TextAlign: String, Codable, CaseIterable {
    case left, center, right

    var icon: String {
        switch self {
        case .left: return "text.alignleft"
        case .center: return "text.aligncenter"
        case .right: return "text.alignright"
        }
    }
}

enum BlendMode: String, Codable, CaseIterable {
    case normal, multiply, screen, overlay, add, darken, lighten, difference
    case exclusion, softLight, hardLight, colorDodge, colorBurn, hue, color, luminosity

    var title: String {
        switch self {
        case .normal: return "Normal"
        case .multiply: return "Multiply"
        case .screen: return "Screen"
        case .overlay: return "Overlay"
        case .add: return "Add"
        case .darken: return "Darken"
        case .lighten: return "Lighten"
        case .difference: return "Difference"
        case .exclusion: return "Exclusion"
        case .softLight: return "Soft light"
        case .hardLight: return "Hard light"
        case .colorDodge: return "Dodge"
        case .colorBurn: return "Burn"
        case .hue: return "Hue"
        case .color: return "Colour"
        case .luminosity: return "Luminosity"
        }
    }
}

// MARK: - Animatable layer properties

enum LayerProp: String, CaseIterable {
    case x, y, scale, scaleX, scaleY, rotation, opacity, anchorX, anchorY
    case exposure, contrast, saturation, temperature, tint, vibrance, hue, highlights, shadows

    var keyPath: WritableKeyPath<Layer, AnimProp> {
        switch self {
        case .x: return \.x
        case .y: return \.y
        case .scale: return \.scale
        case .scaleX: return \.scaleX
        case .scaleY: return \.scaleY
        case .rotation: return \.rotation
        case .opacity: return \.opacity
        case .anchorX: return \.anchorX
        case .anchorY: return \.anchorY
        case .exposure: return \.exposure
        case .contrast: return \.contrast
        case .saturation: return \.saturation
        case .temperature: return \.temperature
        case .tint: return \.tint
        case .vibrance: return \.vibrance
        case .hue: return \.hue
        case .highlights: return \.highlights
        case .shadows: return \.shadows
        }
    }

    var title: String {
        switch self {
        case .x: return "Position X"
        case .y: return "Position Y"
        case .scale: return "Scale"
        case .scaleX: return "Stretch X"
        case .scaleY: return "Stretch Y"
        case .rotation: return "Rotation"
        case .opacity: return "Opacity"
        case .anchorX: return "Anchor X"
        case .anchorY: return "Anchor Y"
        case .exposure: return "Exposure"
        case .contrast: return "Contrast"
        case .saturation: return "Saturation"
        case .temperature: return "Temperature"
        case .tint: return "Tint"
        case .vibrance: return "Vibrance"
        case .hue: return "Hue"
        case .highlights: return "Highlights"
        case .shadows: return "Shadows"
        }
    }

    var format: String {
        switch self {
        case .x, .y, .anchorX, .anchorY, .temperature, .tint: return "%.0f"
        case .rotation, .hue: return "%.0f°"
        default: return "%.2f"
        }
    }

    func range(canvas: CGSize) -> ClosedRange<Double> {
        let w = Double(canvas.width)
        let h = Double(canvas.height)
        switch self {
        case .x: return -w...(w * 2)
        case .y: return -h...(h * 2)
        case .scale: return 0.05...5
        case .scaleX, .scaleY: return 0...4
        case .rotation: return -720...720
        case .opacity: return 0...1
        case .anchorX: return -w...w
        case .anchorY: return -h...h
        case .exposure: return -3...3
        case .contrast: return 0.5...2
        case .saturation: return 0...2
        case .temperature, .tint: return -100...100
        case .vibrance: return -1...1
        case .hue: return -180...180
        case .highlights, .shadows: return -1...1
        }
    }

    func defaultValue(canvas: CGSize) -> Double {
        switch self {
        case .x: return Double(canvas.width) / 2
        case .y: return Double(canvas.height) / 2
        case .scale, .scaleX, .scaleY, .opacity, .contrast, .saturation: return 1
        default: return 0
        }
    }

    static let transformProps: [LayerProp] = [.x, .y, .scale, .scaleX, .scaleY, .rotation, .opacity, .anchorX, .anchorY]
    static let colourProps: [LayerProp] = [.exposure, .contrast, .saturation, .temperature, .tint, .vibrance, .hue, .highlights, .shadows]
}

/// Points at any keyframeable number: a layer property or an effect setting.
enum PropRef: Hashable {
    case layer(LayerProp)
    case effect(UUID, Int)
}

// MARK: - Layer

struct Layer: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var kind: LayerKind

    /// File name inside the app's Media folder (video and image layers).
    var media: String? = nil

    // Timing, in seconds.
    var start: Double = 0
    var duration: Double = 5
    var sourceIn: Double = 0
    var sourceDuration: Double = 0
    /// Picture size of a video, after rotation.
    var contentWidth: Double = 0
    var contentHeight: Double = 0

    var hidden = false
    var muted = false
    var blend = BlendMode.normal

    // Text.
    var text = "Text"
    var fontSize: Double = 140
    var fontStyle = FontStyle.standard
    var fontWeight = FontWeightOption.heavy
    var textAlign = TextAlign.center
    var letterSpacing: Double = 0
    var lineSpacing: Double = 0
    var color = RGBA.white
    var textStrokeWidth: Double = 0
    var textStrokeColor = RGBA.black

    // Shape.
    var shape = ShapeKind.rectangle
    var shapeWidth: Double = 500
    var shapeHeight: Double = 500
    var cornerRadius: Double = 60
    var sides: Double = 5
    var innerRatio: Double = 0.45
    var fillEnabled = true
    var strokeEnabled = false
    var strokeColor = RGBA.white
    var strokeWidth: Double = 12

    // Drawing.
    var drawingWidth: Double = 1080
    var drawingHeight: Double = 1920
    var strokes: [VectorStroke] = []

    // Vector shape (uses the drawing size as its box, and the shape fill/stroke settings).
    var nodes: [VNode] = []
    var pathClosed = false

    // Transform. Position is where the anchor lands on the canvas, from the top left.
    var x = AnimProp(540)
    var y = AnimProp(960)
    var scale = AnimProp(1)
    var scaleX = AnimProp(1)
    var scaleY = AnimProp(1)
    var rotation = AnimProp(0)
    var opacity = AnimProp(1)
    var anchorX = AnimProp(0)
    var anchorY = AnimProp(0)

    // Colour.
    var exposure = AnimProp(0)
    var contrast = AnimProp(1)
    var saturation = AnimProp(1)
    var temperature = AnimProp(0)
    var tint = AnimProp(0)
    var vibrance = AnimProp(0)
    var hue = AnimProp(0)
    var highlights = AnimProp(0)
    var shadows = AnimProp(0)
    var lift = WheelSetting()
    var gamma = WheelSetting()
    var gain = WheelSetting()
    var curve: [Double] = [0, 0.25, 0.5, 0.75, 1]
    var lut: String? = nil
    var lutTitle = ""
    var lutAmount: Double = 1

    var effects: [Effect] = []

    // Groups: children keep their own timeline times.
    var children: [Layer] = []

    // Audio (audio layers, and the sound of video layers).
    var volume: Double = 1
    var beats: [Double] = []
    var waveform: [Float] = []
    var audioFX = AudioFX.none
    /// The untouched file, when media holds a processed copy (audio effects, background removal).
    var originalMedia: String? = nil

    enum CodingKeys: String, CodingKey {
        case id, name, kind, media, start, duration, sourceIn, sourceDuration, contentWidth, contentHeight
        case hidden, muted, blend
        case text, fontSize, fontStyle, fontWeight, textAlign, letterSpacing, lineSpacing, color, textStrokeWidth, textStrokeColor
        case shape, shapeWidth, shapeHeight, cornerRadius, sides, innerRatio, fillEnabled, strokeEnabled, strokeColor, strokeWidth
        case drawingWidth, drawingHeight, strokes, nodes, pathClosed
        case x, y, scale, scaleX, scaleY, rotation, opacity, anchorX, anchorY
        case exposure, contrast, saturation, temperature, tint, vibrance, hue, highlights, shadows
        case lift, gamma, gain, curve, lut, lutTitle, lutAmount
        case effects, children, volume, beats, waveform, audioFX, originalMedia
    }

    var end: Double { start + duration }
}

extension Layer {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(.id, UUID())
        name = c.value(.name, "Layer")
        kind = c.value(.kind, LayerKind.shape)
        media = c.value(.media, nil as String?)
        start = c.value(.start, 0.0)
        duration = c.value(.duration, 5.0)
        sourceIn = c.value(.sourceIn, 0.0)
        sourceDuration = c.value(.sourceDuration, 0.0)
        contentWidth = c.value(.contentWidth, 0.0)
        contentHeight = c.value(.contentHeight, 0.0)
        hidden = c.value(.hidden, false)
        muted = c.value(.muted, false)
        blend = c.value(.blend, BlendMode.normal)

        text = c.value(.text, "Text")
        fontSize = c.value(.fontSize, 140.0)
        fontStyle = c.value(.fontStyle, FontStyle.standard)
        fontWeight = c.value(.fontWeight, FontWeightOption.heavy)
        textAlign = c.value(.textAlign, TextAlign.center)
        letterSpacing = c.value(.letterSpacing, 0.0)
        lineSpacing = c.value(.lineSpacing, 0.0)
        color = c.value(.color, RGBA.white)
        textStrokeWidth = c.value(.textStrokeWidth, 0.0)
        textStrokeColor = c.value(.textStrokeColor, RGBA.black)

        shape = c.value(.shape, ShapeKind.rectangle)
        shapeWidth = c.value(.shapeWidth, 500.0)
        shapeHeight = c.value(.shapeHeight, 500.0)
        cornerRadius = c.value(.cornerRadius, 60.0)
        sides = c.value(.sides, 5.0)
        innerRatio = c.value(.innerRatio, 0.45)
        fillEnabled = c.value(.fillEnabled, true)
        strokeEnabled = c.value(.strokeEnabled, false)
        strokeColor = c.value(.strokeColor, RGBA.white)
        strokeWidth = c.value(.strokeWidth, 12.0)

        drawingWidth = c.value(.drawingWidth, 1080.0)
        drawingHeight = c.value(.drawingHeight, 1920.0)
        strokes = c.value(.strokes, [VectorStroke]())
        nodes = c.value(.nodes, [VNode]())
        pathClosed = c.value(.pathClosed, false)

        x = c.value(.x, AnimProp(540))
        y = c.value(.y, AnimProp(960))
        scale = c.value(.scale, AnimProp(1))
        scaleX = c.value(.scaleX, AnimProp(1))
        scaleY = c.value(.scaleY, AnimProp(1))
        rotation = c.value(.rotation, AnimProp(0))
        opacity = c.value(.opacity, AnimProp(1))
        anchorX = c.value(.anchorX, AnimProp(0))
        anchorY = c.value(.anchorY, AnimProp(0))

        exposure = c.value(.exposure, AnimProp(0))
        contrast = c.value(.contrast, AnimProp(1))
        saturation = c.value(.saturation, AnimProp(1))
        temperature = c.value(.temperature, AnimProp(0))
        tint = c.value(.tint, AnimProp(0))
        vibrance = c.value(.vibrance, AnimProp(0))
        hue = c.value(.hue, AnimProp(0))
        highlights = c.value(.highlights, AnimProp(0))
        shadows = c.value(.shadows, AnimProp(0))
        lift = c.value(.lift, WheelSetting())
        gamma = c.value(.gamma, WheelSetting())
        gain = c.value(.gain, WheelSetting())
        curve = c.value(.curve, [0, 0.25, 0.5, 0.75, 1])
        lut = c.value(.lut, nil as String?)
        lutTitle = c.value(.lutTitle, "")
        lutAmount = c.value(.lutAmount, 1.0)

        effects = c.value(.effects, [Effect]())
        children = c.value(.children, [Layer]())
        volume = c.value(.volume, 1.0)
        beats = c.value(.beats, [Double]())
        waveform = c.value(.waveform, [Float]())
        audioFX = c.value(.audioFX, AudioFX.none)
        originalMedia = c.value(.originalMedia, nil as String?)
    }

    /// This layer plus everything inside it.
    var flattened: [Layer] {
        [self] + children.flatMap { $0.flattened }
    }

    var hasPicture: Bool { kind != .audio }

    // MARK: Keyframeable properties

    func prop(_ ref: PropRef) -> AnimProp? {
        switch ref {
        case .layer(let p):
            return self[keyPath: p.keyPath]
        case .effect(let id, let index):
            guard let effect = effects.first(where: { $0.id == id }), index < effect.params.count else { return nil }
            return effect.params[index]
        }
    }

    mutating func modifyProp(_ ref: PropRef, _ change: (inout AnimProp) -> Void) {
        switch ref {
        case .layer(let p):
            change(&self[keyPath: p.keyPath])
        case .effect(let id, let index):
            guard let e = effects.firstIndex(where: { $0.id == id }), index < effects[e].params.count else { return }
            change(&effects[e].params[index])
        }
    }

    var allRefs: [PropRef] {
        var refs = LayerProp.allCases.map { PropRef.layer($0) }
        for effect in effects {
            for i in effect.params.indices { refs.append(.effect(effect.id, i)) }
        }
        return refs
    }

    func title(of ref: PropRef) -> String {
        switch ref {
        case .layer(let p):
            return p.title
        case .effect(let id, let index):
            guard let effect = effects.first(where: { $0.id == id }) else { return "Effect" }
            let schema = effect.kind.params
            let paramName = index < schema.count ? schema[index].name : "Setting"
            return "\(effect.kind.title) · \(paramName)"
        }
    }

    func shiftKeyframes(by delta: Double) -> Layer {
        var copy = self
        for ref in allRefs {
            copy.modifyProp(ref) { $0 = $0.shifted(by: delta) }
        }
        return copy
    }

    var keyframeTimes: [Double] {
        var times = Set<Double>()
        for ref in allRefs {
            guard let p = prop(ref) else { continue }
            for k in p.keys { times.insert(k.time) }
        }
        return times.sorted()
    }

    /// Changes whenever the layer's rendered picture (not its transform) changes.
    var contentKey: String {
        switch kind {
        case .image:
            return "img|\(media ?? "")"
        case .text:
            return "txt|\(text)|\(fontSize)|\(fontStyle)|\(fontWeight)|\(textAlign)|\(letterSpacing)|\(lineSpacing)|\(color)|\(textStrokeWidth)|\(textStrokeColor)"
        case .shape:
            return "shp|\(shape.rawValue)|\(shapeWidth)|\(shapeHeight)|\(cornerRadius)|\(sides)|\(innerRatio)|\(fillEnabled)|\(strokeEnabled)|\(strokeColor)|\(strokeWidth)|\(color)"
        case .drawing:
            return "drw|\(drawingWidth)|\(drawingHeight)|\(strokes.hashValue)"
        case .vector:
            return "vec|\(drawingWidth)|\(drawingHeight)|\(nodes.hashValue)|\(pathClosed)|\(fillEnabled)|\(color)|\(strokeEnabled)|\(strokeColor)|\(strokeWidth)"
        case .video:
            return "vid"
        case .group:
            return "grp"
        case .audio:
            return "aud"
        }
    }
}

// MARK: - Project

struct Project: Codable, Equatable {
    var id = UUID()
    var name = "Untitled"
    var version = 2
    var width: Double = 1080
    var height: Double = 1920
    var fps = 30
    var background = RGBA.black
    var backgroundImage: String? = nil
    var layers: [Layer] = []

    enum CodingKeys: String, CodingKey {
        case id, name, version, width, height, fps, background, backgroundImage, layers
    }

    var canvasSize: CGSize { CGSize(width: width, height: height) }
    var duration: Double { max(3, layers.map(\.end).max() ?? 0) }
    var frameStep: Double { 1 / Double(fps) }
}

extension Project {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(.id, UUID())
        name = c.value(.name, "Untitled")
        version = c.value(.version, 2)
        width = c.value(.width, 1080.0)
        height = c.value(.height, 1920.0)
        fps = c.value(.fps, 30)
        background = c.value(.background, RGBA.black)
        backgroundImage = c.value(.backgroundImage, nil as String?)
        layers = c.value(.layers, [Layer]())
    }
}

enum AspectPreset: String, CaseIterable, Identifiable {
    case portrait, landscape, square, feed, cinema

    var id: String { rawValue }

    var label: String {
        switch self {
        case .portrait: return "9:16"
        case .landscape: return "16:9"
        case .square: return "1:1"
        case .feed: return "4:5"
        case .cinema: return "21:9"
        }
    }

    var detail: String {
        switch self {
        case .portrait: return "TikTok, Reels"
        case .landscape: return "YouTube"
        case .square: return "Square"
        case .feed: return "Instagram feed"
        case .cinema: return "Cinematic"
        }
    }

    var size: (Double, Double) {
        switch self {
        case .portrait: return (1080, 1920)
        case .landscape: return (1920, 1080)
        case .square: return (1080, 1080)
        case .feed: return (1080, 1350)
        case .cinema: return (2520, 1080)
        }
    }

    /// The same shape at a different quality, e.g. 720 or 2160 on the short side.
    func size(shortSide: Double) -> (Double, Double) {
        let base = size
        let factor = shortSide / min(base.0, base.1)
        return (CanvasSettings.even(base.0 * factor), CanvasSettings.even(base.1 * factor))
    }
}

/// Canvas size, frame rate and background, edited together.
struct CanvasSettings: Equatable {
    var width: Double = 1080
    var height: Double = 1920
    var fps = 30
    var background = RGBA.black
    var backgroundImage: String? = nil

    static func even(_ value: Double) -> Double {
        max(16, (value / 2).rounded() * 2)
    }
}

// MARK: - What forces the video timeline to be rebuilt

struct VideoKey: Equatable {
    var id: UUID
    var media: String?
    var start: Double
    var duration: Double
    var sourceIn: Double
    var muted: Bool
    var volume: Double
}

struct StructureKey: Equatable {
    var width: Double
    var height: Double
    var fps: Int
    var duration: Double
    var videos: [VideoKey]
}

extension Project {
    var structureKey: StructureKey {
        // Built step by step so the compiler doesn't time out working out the types.
        var keys: [VideoKey] = []
        for layer in layers {
            for item in layer.flattened where item.kind == .video || item.kind == .audio {
                let key = VideoKey(
                    id: item.id,
                    media: item.media,
                    start: item.start,
                    duration: item.duration,
                    sourceIn: item.sourceIn,
                    muted: item.muted,
                    volume: item.volume)
                keys.append(key)
            }
        }
        keys.sort { (a: VideoKey, b: VideoKey) -> Bool in a.id.uuidString < b.id.uuidString }
        return StructureKey(width: width, height: height, fps: fps, duration: duration, videos: keys)
    }
}
