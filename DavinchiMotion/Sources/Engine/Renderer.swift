import UIKit
import CoreImage
import ImageIO
import AVFoundation

// MARK: - Colour helpers

extension RGBA {
    var uiColor: UIColor { UIColor(red: r, green: g, blue: b, alpha: a) }
    var ciColor: CIColor { CIColor(red: r, green: g, blue: b, alpha: a) }

    init(uiColor: UIColor) {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 1
        uiColor.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        self.init(
            r: Double(min(max(red, 0), 1)),
            g: Double(min(max(green, 0), 1)),
            b: Double(min(max(blue, 0), 1)),
            a: Double(min(max(alpha, 0), 1)))
    }

    static func hsb(_ hueDegrees: Double, _ saturation: Double, _ brightness: Double) -> RGBA {
        let h = (hueDegrees.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) / 360
        return RGBA(uiColor: UIColor(hue: h, saturation: saturation, brightness: brightness, alpha: 1))
    }
}

extension TextAlign {
    var nsAlignment: NSTextAlignment {
        switch self {
        case .left: return .left
        case .center: return .center
        case .right: return .right
        }
    }
}

extension FontWeightOption {
    var uiWeight: UIFont.Weight {
        switch self {
        case .regular: return .regular
        case .medium: return .medium
        case .bold: return .bold
        case .heavy: return .heavy
        case .black: return .black
        }
    }
}

extension FontStyle {
    var design: UIFontDescriptor.SystemDesign {
        switch self {
        case .standard: return .default
        case .rounded: return .rounded
        case .serif: return .serif
        case .mono: return .monospaced
        }
    }
}

// MARK: - Shared render state

/// Which composition track holds each video layer, and how it's rotated.
struct TrackInfo {
    var ids: [UUID: CMPersistentTrackID] = [:]
    var orientations: [UUID: CGImagePropertyOrientation] = [:]
}

/// Everything the compositor needs to draw a frame.
struct RenderSnapshot {
    var canvas: CGSize
    var background: CIColor
    var backgroundImage: CIImage?
    /// Top layer first, the same order as the timeline.
    var layers: [Layer]
    /// Pre-rendered pictures for image, text, shape and drawing layers.
    var images: [UUID: CIImage]
    var luts: [String: LUTData]
    var trackInfo: TrackInfo
    var fps: Int = 30
}

/// Thread-safe box the editor updates while the video engine reads from it.
final class FrameSource: @unchecked Sendable {
    private let lock = NSLock()
    private var current: RenderSnapshot

    init(_ snapshot: RenderSnapshot) {
        current = snapshot
    }

    var snapshot: RenderSnapshot {
        get {
            lock.lock()
            defer { lock.unlock() }
            return current
        }
        set {
            lock.lock()
            current = newValue
            lock.unlock()
        }
    }
}

// MARK: - Layer geometry

/// Extra movement added by motion effects (oscillate, shake, skew, mirror, strobe).
struct Motion {
    var dx = 0.0
    var dy = 0.0
    var rotation = 0.0
    var scale = 1.0
    var stretchX = 1.0
    var stretchY = 1.0
    var skewX = 0.0
    var skewY = 0.0
    var flipX = false
    var flipY = false
    var opacity = 1.0
}

struct Pose {
    var x: Double
    var y: Double
    var scaleX: Double
    var scaleY: Double
    var rotation: Double
    var anchorX: Double
    var anchorY: Double
    var skewX: Double = 0
    var skewY: Double = 0
    var flipX = false
    var flipY = false
}

enum LayerGeometry {
    static func pose(_ layer: Layer, at t: Double, motion: Motion = Motion()) -> Pose {
        let uniform = layer.scale.at(t) * motion.scale
        return Pose(
            x: layer.x.at(t) + motion.dx,
            y: layer.y.at(t) + motion.dy,
            scaleX: uniform * layer.scaleX.at(t) * motion.stretchX,
            scaleY: uniform * layer.scaleY.at(t) * motion.stretchY,
            rotation: layer.rotation.at(t) + motion.rotation,
            anchorX: layer.anchorX.at(t),
            anchorY: layer.anchorY.at(t),
            skewX: motion.skewX,
            skewY: motion.skewY,
            flipX: motion.flipX,
            flipY: motion.flipY)
    }

    /// Maps the layer's own picture (Core Image coordinates, origin bottom-left)
    /// onto the canvas (also Core Image coordinates).
    static func ciTransform(_ p: Pose, size: CGSize, canvasHeight: Double) -> CGAffineTransform {
        let ax = Double(size.width) / 2 + p.anchorX
        let ay = Double(size.height) / 2 - p.anchorY
        var t = CGAffineTransform(translationX: CGFloat(-ax), y: CGFloat(-ay))
        if p.flipX || p.flipY {
            t = t.concatenating(CGAffineTransform(scaleX: p.flipX ? -1 : 1, y: p.flipY ? -1 : 1))
        }
        if p.skewX != 0 || p.skewY != 0 {
            let shear = CGAffineTransform(
                a: 1,
                b: CGFloat(tan(-p.skewY * Double.pi / 180)),
                c: CGFloat(tan(-p.skewX * Double.pi / 180)),
                d: 1, tx: 0, ty: 0)
            t = t.concatenating(shear)
        }
        t = t.concatenating(CGAffineTransform(scaleX: CGFloat(p.scaleX), y: CGFloat(p.scaleY)))
        t = t.concatenating(CGAffineTransform(rotationAngle: CGFloat(-p.rotation * Double.pi / 180)))
        t = t.concatenating(CGAffineTransform(translationX: CGFloat(p.x), y: CGFloat(canvasHeight - p.y)))
        return t
    }

    /// A point in the layer's picture (top-left origin) to a canvas point (top-left origin).
    static func canvasPoint(_ local: CGPoint, pose: Pose, size: CGSize, canvasHeight: Double) -> CGPoint {
        let ci = CGPoint(x: local.x, y: size.height - local.y)
            .applying(ciTransform(pose, size: size, canvasHeight: canvasHeight))
        return CGPoint(x: ci.x, y: CGFloat(canvasHeight) - ci.y)
    }

    /// A canvas point (top-left origin) to a point in the layer's picture (top-left origin).
    static func localPoint(_ canvas: CGPoint, pose: Pose, size: CGSize, canvasHeight: Double) -> CGPoint {
        let ci = CGPoint(x: canvas.x, y: CGFloat(canvasHeight) - canvas.y)
            .applying(ciTransform(pose, size: size, canvasHeight: canvasHeight).inverted())
        return CGPoint(x: ci.x, y: size.height - ci.y)
    }
}

// MARK: - Vector paths

enum VectorPath {
    static func path(_ stroke: VectorStroke) -> UIBezierPath {
        let pts = stroke.points.map { CGPoint(x: $0.x, y: $0.y) }
        let path = UIBezierPath()
        guard let first = pts.first else { return path }
        path.move(to: first)
        if pts.count == 1 {
            path.addLine(to: first)
            return path
        }
        if !stroke.smooth || pts.count < 3 {
            for p in pts.dropFirst() { path.addLine(to: p) }
        } else {
            // Catmull-Rom spline through every point.
            let n = pts.count
            let segments = stroke.closed ? n : n - 1
            for i in 0..<segments {
                let p0 = pts[stroke.closed ? (i - 1 + n) % n : max(i - 1, 0)]
                let p1 = pts[i]
                let p2 = pts[(i + 1) % n]
                let p3 = pts[stroke.closed ? (i + 2) % n : min(i + 2, n - 1)]
                let c1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6)
                let c2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6)
                path.addCurve(to: p2, controlPoint1: c1, controlPoint2: c2)
            }
        }
        if stroke.closed { path.close() }
        return path
    }

    /// A vector shape: cubic bezier curves through each node using its handles.
    static func nodePath(_ nodes: [VNode], closed: Bool) -> UIBezierPath {
        let path = UIBezierPath()
        guard let first = nodes.first else { return path }
        path.move(to: CGPoint(x: first.x, y: first.y))
        let segments = closed ? nodes.count : nodes.count - 1
        if segments > 0 {
            for i in 0..<segments {
                let a = nodes[i]
                let b = nodes[(i + 1) % nodes.count]
                path.addCurve(
                    to: CGPoint(x: b.x, y: b.y),
                    controlPoint1: CGPoint(x: a.x + a.outX, y: a.y + a.outY),
                    controlPoint2: CGPoint(x: b.x + b.inX, y: b.y + b.inY))
            }
        }
        if closed { path.close() }
        return path
    }
}

enum ShapePath {
    static func path(_ layer: Layer, in rect: CGRect) -> UIBezierPath {
        switch layer.shape {
        case .rectangle:
            return UIBezierPath(rect: rect)
        case .rounded:
            let maxRadius = Double(min(rect.width, rect.height)) / 2
            return UIBezierPath(roundedRect: rect, cornerRadius: CGFloat(min(max(layer.cornerRadius, 0), maxRadius)))
        case .circle:
            return UIBezierPath(ovalIn: rect)
        case .triangle:
            return regular(rect, count: 3, inner: nil)
        case .polygon:
            return regular(rect, count: Int(layer.sides.rounded()), inner: nil)
        case .star:
            return regular(rect, count: Int(layer.sides.rounded()), inner: layer.innerRatio)
        case .line:
            let path = UIBezierPath()
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            return path
        }
    }

    private static func regular(_ rect: CGRect, count: Int, inner: Double?) -> UIBezierPath {
        let n = max(count, 3)
        let total = inner == nil ? n : n * 2
        let path = UIBezierPath()
        for i in 0..<total {
            let angle = -Double.pi / 2 + Double(i) * 2 * Double.pi / Double(total)
            var k = 1.0
            if let inner, i % 2 == 1 { k = min(max(inner, 0.05), 1) }
            let point = CGPoint(
                x: rect.midX + CGFloat(cos(angle) * k) * rect.width / 2,
                y: rect.midY + CGFloat(sin(angle) * k) * rect.height / 2)
            if i == 0 {
                path.move(to: point)
            } else {
                path.addLine(to: point)
            }
        }
        path.close()
        return path
    }
}

// MARK: - Layer pictures

enum ContentRenderer {
    static func image(for layer: Layer) -> CIImage? {
        switch layer.kind {
        case .image:
            guard let name = layer.media else { return nil }
            return CIImage(contentsOf: Store.media(name), options: [.applyOrientationProperty: true])
        case .text:
            return text(layer)
        case .shape:
            return shape(layer)
        case .drawing:
            return drawing(layer)
        case .vector:
            return vector(layer)
        case .video, .group, .audio:
            return nil
        }
    }

    static func vector(_ layer: Layer) -> CIImage? {
        let size = CGSize(width: max(layer.drawingWidth, 1), height: max(layer.drawingHeight, 1))
        let path = VectorPath.nodePath(layer.nodes, closed: layer.pathClosed)
        let fill = layer.color.uiColor
        let line = layer.strokeColor.uiColor
        let shouldFill = layer.fillEnabled && layer.nodes.count >= 3
        let strokeWidth = layer.strokeEnabled ? layer.strokeWidth : 0
        let picture = UIGraphicsImageRenderer(size: size, format: rendererFormat()).image { _ in
            if shouldFill {
                fill.setFill()
                path.fill()
            }
            if strokeWidth > 0 {
                line.setStroke()
                path.lineWidth = CGFloat(strokeWidth)
                path.lineJoinStyle = .round
                path.lineCapStyle = .round
                path.stroke()
            }
        }
        return picture.cgImage.map { CIImage(cgImage: $0) }
    }

    private static func rendererFormat() -> UIGraphicsImageRendererFormat {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return format
    }

    private static func text(_ layer: Layer) -> CIImage? {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = layer.textAlign.nsAlignment
        paragraph.lineSpacing = CGFloat(layer.lineSpacing)
        let size = CGFloat(max(layer.fontSize, 4))
        var font = UIFont.systemFont(ofSize: size, weight: layer.fontWeight.uiWeight)
        if let descriptor = font.fontDescriptor.withDesign(layer.fontStyle.design) {
            font = UIFont(descriptor: descriptor, size: size)
        }
        var attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: layer.color.uiColor,
            .paragraphStyle: paragraph,
            .kern: CGFloat(layer.letterSpacing)
        ]
        if layer.textStrokeWidth > 0 {
            attributes[.strokeWidth] = -layer.textStrokeWidth / max(layer.fontSize, 1) * 100
            attributes[.strokeColor] = layer.textStrokeColor.uiColor
        }
        let string = NSAttributedString(string: layer.text.isEmpty ? " " : layer.text, attributes: attributes)
        let bounds = string.boundingRect(
            with: CGSize(width: 8000, height: 8000),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            context: nil)
        let pad = CGFloat(8 + layer.textStrokeWidth)
        let textWidth = ceil(bounds.width)
        let textHeight = ceil(bounds.height)
        let canvas = CGSize(width: max(textWidth, 1) + pad * 2, height: max(textHeight, 1) + pad * 2)
        let picture = UIGraphicsImageRenderer(size: canvas, format: rendererFormat()).image { _ in
            string.draw(
                with: CGRect(x: pad, y: pad, width: textWidth, height: textHeight),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                context: nil)
        }
        return picture.cgImage.map { CIImage(cgImage: $0) }
    }

    private static func shape(_ layer: Layer) -> CIImage? {
        let isLine = layer.shape == .line
        let strokeWidth = (layer.strokeEnabled || isLine) ? max(layer.strokeWidth, isLine ? 1 : 0) : 0
        let width = max(layer.shapeWidth, 1)
        let height = isLine ? max(strokeWidth, 1) : max(layer.shapeHeight, 1)
        let size = CGSize(width: width + strokeWidth, height: height + strokeWidth)
        let rect = CGRect(x: strokeWidth / 2, y: strokeWidth / 2, width: width, height: height)
        let fill = layer.color.uiColor
        let line = layer.strokeColor.uiColor
        let shouldFill = layer.fillEnabled && !isLine
        let path = ShapePath.path(layer, in: rect)
        let picture = UIGraphicsImageRenderer(size: size, format: rendererFormat()).image { _ in
            if shouldFill {
                fill.setFill()
                path.fill()
            }
            if strokeWidth > 0 {
                (isLine && !layer.strokeEnabled ? fill : line).setStroke()
                path.lineWidth = CGFloat(strokeWidth)
                path.lineJoinStyle = .round
                path.lineCapStyle = .round
                path.stroke()
            }
        }
        return picture.cgImage.map { CIImage(cgImage: $0) }
    }

    static func drawing(_ layer: Layer) -> CIImage? {
        let size = CGSize(width: max(layer.drawingWidth, 1), height: max(layer.drawingHeight, 1))
        let strokes = layer.strokes
        let picture = UIGraphicsImageRenderer(size: size, format: rendererFormat()).image { _ in
            for stroke in strokes {
                let path = VectorPath.path(stroke)
                if stroke.closed && stroke.filled {
                    stroke.fillColor.uiColor.setFill()
                    path.fill()
                }
                if stroke.width > 0 {
                    stroke.color.uiColor.setStroke()
                    path.lineWidth = CGFloat(stroke.width)
                    path.lineCapStyle = .round
                    path.lineJoinStyle = .round
                    path.stroke()
                }
            }
        }
        return picture.cgImage.map { CIImage(cgImage: $0) }
    }
}

// MARK: - Blend modes

enum Blend {
    static func composite(_ top: CIImage, over bottom: CIImage, mode: BlendMode) -> CIImage {
        guard let name = filterName(mode) else { return top.composited(over: bottom) }
        return top.applyingFilter(name, parameters: [kCIInputBackgroundImageKey: bottom])
    }

    private static func filterName(_ mode: BlendMode) -> String? {
        switch mode {
        case .normal: return nil
        case .multiply: return "CIMultiplyBlendMode"
        case .screen: return "CIScreenBlendMode"
        case .overlay: return "CIOverlayBlendMode"
        case .add: return "CIAdditionCompositing"
        case .darken: return "CIDarkenBlendMode"
        case .lighten: return "CILightenBlendMode"
        case .difference: return "CIDifferenceBlendMode"
        case .exclusion: return "CIExclusionBlendMode"
        case .softLight: return "CISoftLightBlendMode"
        case .hardLight: return "CIHardLightBlendMode"
        case .colorDodge: return "CIColorDodgeBlendMode"
        case .colorBurn: return "CIColorBurnBlendMode"
        case .hue: return "CIHueBlendMode"
        case .color: return "CIColorBlendMode"
        case .luminosity: return "CILuminosityBlendMode"
        }
    }
}

// MARK: - Frame compositing

enum Renderer {
    /// Draws one frame at canvas resolution. Core Image uses a bottom-left origin,
    /// so layer Y positions (top-left origin) are flipped in LayerGeometry.
    static func compose(_ s: RenderSnapshot, time: Double, videoFrame: (UUID) -> CIImage?) -> CIImage {
        let canvasRect = CGRect(origin: .zero, size: s.canvas)
        let canvasHeight = Double(s.canvas.height)
        var output = CIImage(color: s.background).cropped(to: canvasRect)

        if let bg = s.backgroundImage, !bg.extent.isEmpty, !bg.extent.isInfinite {
            let e = bg.extent
            let k = max(s.canvas.width / e.width, s.canvas.height / e.height)
            let dx = (s.canvas.width - e.width * k) / 2
            let dy = (s.canvas.height - e.height * k) / 2
            let filled = bg
                .transformed(by: CGAffineTransform(translationX: -e.minX, y: -e.minY))
                .transformed(by: CGAffineTransform(scaleX: k, y: k))
                .transformed(by: CGAffineTransform(translationX: dx, y: dy))
                .cropped(to: canvasRect)
            output = filled.composited(over: output)
        }

        output = drawLayers(s.layers, over: output, s: s, time: time, videoFrame: videoFrame)
        return output.cropped(to: canvasRect)
    }

    /// Draws a list of layers (top first) over an image. Groups draw their children first,
    /// then are moved, graded and given effects as one picture.
    static func drawLayers(_ layers: [Layer], over base: CIImage, s: RenderSnapshot, time: Double, videoFrame: (UUID) -> CIImage?) -> CIImage {
        let canvasRect = CGRect(origin: .zero, size: s.canvas)
        let canvasHeight = Double(s.canvas.height)
        var output = base

        for layer in layers.reversed() where !layer.hidden && layer.hasPicture {
            guard time >= layer.start, time < layer.end else { continue }
            let local = time - layer.start

            let source: CIImage?
            switch layer.kind {
            case .video:
                let orientation = s.trackInfo.orientations[layer.id] ?? .up
                source = videoFrame(layer.id).map { $0.oriented(orientation) }
            case .group:
                let clear = CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: 0)).cropped(to: canvasRect)
                source = drawLayers(layer.children, over: clear, s: s, time: time, videoFrame: videoFrame).cropped(to: canvasRect)
            default:
                source = s.images[layer.id]
            }
            guard var image = source, !image.extent.isEmpty, !image.extent.isInfinite else { continue }

            if layer.kind == .group {
                image = image.cropped(to: canvasRect)
            } else {
                image = image.transformed(by: CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY))
            }
            let box = layer.kind == .group ? canvasRect : CGRect(origin: .zero, size: image.extent.size)

            image = Grade.apply(image, layer: layer, time: local, luts: s.luts)

            var motion = Motion()
            for effect in layer.effects where effect.enabled {
                if effect.kind == .autoMotionBlur {
                    image = autoMotionBlur(image, layer: layer, effect: effect, box: box, time: local, fps: s.fps)
                } else {
                    image = EffectRenderer.apply(effect, to: image, box: box, time: local, motion: &motion)
                }
                if image.extent.isInfinite {
                    image = image.cropped(to: box.insetBy(dx: -400, dy: -400))
                }
            }

            let opacity = min(max(layer.opacity.at(local) * motion.opacity, 0), 1)
            if opacity <= 0.001 { continue }
            if opacity < 0.999 {
                image = image.applyingFilter("CIColorMatrix", parameters: [
                    "inputAVector": CIVector(x: 0, y: 0, z: 0, w: CGFloat(opacity))
                ])
            }

            let pose = LayerGeometry.pose(layer, at: local, motion: motion)
            let placed = image.transformed(by: LayerGeometry.ciTransform(pose, size: box.size, canvasHeight: canvasHeight))
            output = Blend.composite(placed, over: output, mode: layer.blend)
        }
        return output
    }

    /// Blurs the layer in the direction it is moving between this frame and the last one.
    static func autoMotionBlur(_ image: CIImage, layer: Layer, effect: Effect, box: CGRect, time t: Double, fps: Int) -> CIImage {
        let dt = 1.0 / Double(max(fps, 1))
        let now = LayerGeometry.pose(layer, at: t)
        let before = LayerGeometry.pose(layer, at: t - dt)
        // Movement on the canvas, turned into the layer's own direction and size.
        let dx = now.x - before.x
        let dy = -(now.y - before.y)
        let angle = now.rotation * Double.pi / 180
        let lx = (dx * cos(angle) - dy * sin(angle)) / max(abs(now.scaleX), 0.01)
        let ly = (dx * sin(angle) + dy * cos(angle)) / max(abs(now.scaleY), 0.01)
        let spin = abs(now.rotation - before.rotation)
        let zoom = abs(now.scaleX - before.scaleX) / max(abs(now.scaleX), 0.01)
        let amount = effect.value(0, at: t)
        let maxBlur = effect.value(1, at: t)
        var out = image
        let distance = hypot(lx, ly) * amount * 0.5
        if distance > 0.5 {
            let radius = min(distance, maxBlur)
            out = out.applyingFilter("CIMotionBlur", parameters: [
                kCIInputRadiusKey: radius,
                kCIInputAngleKey: atan2(ly, lx)
            ]).cropped(to: box.insetBy(dx: CGFloat(-radius * 2), dy: CGFloat(-radius * 2)))
        }
        if zoom > 0.002 || spin > 0.2 {
            let z = min((zoom * 400 + spin * 2) * amount, maxBlur)
            out = out.applyingFilter("CIZoomBlur", parameters: [
                kCIInputCenterKey: CIVector(x: box.midX, y: box.midY),
                "inputAmount": z
            ]).cropped(to: box.insetBy(dx: CGFloat(-z * 2), dy: CGFloat(-z * 2)))
        }
        return out
    }

    /// Phone videos are stored sideways with a rotation flag; this turns that flag into an orientation.
    static func orientation(for t: CGAffineTransform) -> CGImagePropertyOrientation {
        let a = t.a.rounded(), b = t.b.rounded(), c = t.c.rounded(), d = t.d.rounded()
        if a == 0 && b == 1 && c == -1 && d == 0 { return .right }
        if a == 0 && b == -1 && c == 1 && d == 0 { return .left }
        if a == -1 && b == 0 && c == 0 && d == -1 { return .down }
        return .up
    }
}
