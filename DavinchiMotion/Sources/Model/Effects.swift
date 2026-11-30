import Foundation

struct EffectParam {
    let name: String
    let range: ClosedRange<Double>
    let defaultValue: Double
    let format: String

    init(_ name: String, _ range: ClosedRange<Double>, _ defaultValue: Double, _ format: String) {
        self.name = name
        self.range = range
        self.defaultValue = defaultValue
        self.format = format
    }
}

enum EffectCategory: String, CaseIterable {
    case motion = "Motion"
    case distort = "Distort"
    case blur = "Blur & Glow"
    case stylize = "Stylize"
    case colour = "Colour"
    case light = "Light & Shadow"

    var icon: String {
        switch self {
        case .motion: return "arrow.left.and.right"
        case .distort: return "water.waves"
        case .blur: return "drop"
        case .stylize: return "paintbrush"
        case .colour: return "paintpalette"
        case .light: return "sun.max"
        }
    }
}

enum EffectKind: String, Codable, CaseIterable {
    // Motion
    case oscillate, shake, wiggle, bounce, spin, pulse, swing, beatZoom, flicker, skew, mirror, strobe
    // Distort
    case waveWarp, ripple, twirl, bulge, pinch, displacement, displacementMap, kaleidoscope, tile, mirrorTile
    case glitch, blockGlitch, vhs, rgbSplit
    // Blur & glow
    case gaussianBlur, autoMotionBlur, motionBlur, zoomBlur, lensBlur, glow, sharpen
    // Stylize
    case pixelate, hexPixelate, pointillize, halftone, dither, posterize, threshold, crystallize
    case edges, neon, comic, scanlines, grain, oldFilm, vignette
    // Colour
    case blackWhite, sepia, duotone, filmLook, invert, hueShift, colourCycle, colourize, gradientOverlay, fill, chromaKey
    // Light & shadow
    case dropShadow, outline, shine, lightLeak

    var title: String {
        switch self {
        case .oscillate: return "Oscillate"
        case .shake: return "Shake"
        case .wiggle: return "Wiggle"
        case .bounce: return "Bounce"
        case .spin: return "Spin"
        case .pulse: return "Pulse"
        case .swing: return "Swing"
        case .beatZoom: return "Beat zoom"
        case .flicker: return "Flicker"
        case .skew: return "Skew"
        case .mirror: return "Mirror"
        case .strobe: return "Strobe"
        case .waveWarp: return "Wave warp"
        case .ripple: return "Ripple"
        case .twirl: return "Twirl"
        case .bulge: return "Bulge"
        case .pinch: return "Pinch"
        case .displacement: return "Turbulent displace"
        case .displacementMap: return "Displacement map"
        case .kaleidoscope: return "Kaleidoscope"
        case .tile: return "Tile"
        case .mirrorTile: return "Mirror tile"
        case .glitch: return "Glitch"
        case .blockGlitch: return "Block glitch"
        case .vhs: return "VHS"
        case .rgbSplit: return "RGB split"
        case .gaussianBlur: return "Blur"
        case .autoMotionBlur: return "Motion blur"
        case .chromaKey: return "Chroma key"
        case .motionBlur: return "Directional blur"
        case .zoomBlur: return "Zoom blur"
        case .lensBlur: return "Lens blur"
        case .glow: return "Glow"
        case .sharpen: return "Sharpen"
        case .pixelate: return "Pixelate"
        case .hexPixelate: return "Hex mosaic"
        case .pointillize: return "Pointillize"
        case .halftone: return "Halftone"
        case .dither: return "Dither"
        case .posterize: return "Posterize"
        case .threshold: return "Threshold"
        case .crystallize: return "Crystallize"
        case .edges: return "Edges"
        case .neon: return "Neon"
        case .comic: return "Comic"
        case .scanlines: return "Scan lines"
        case .grain: return "Film grain"
        case .oldFilm: return "Old film"
        case .vignette: return "Vignette"
        case .blackWhite: return "Black & white"
        case .sepia: return "Sepia"
        case .duotone: return "Duotone"
        case .filmLook: return "Film look"
        case .invert: return "Invert"
        case .hueShift: return "Hue shift"
        case .colourCycle: return "Colour cycle"
        case .colourize: return "Colourize"
        case .gradientOverlay: return "Gradient overlay"
        case .fill: return "Fill colour"
        case .dropShadow: return "Drop shadow"
        case .outline: return "Outline"
        case .shine: return "Shine"
        case .lightLeak: return "Light leak"
        }
    }

    var category: EffectCategory {
        switch self {
        case .oscillate, .shake, .wiggle, .bounce, .spin, .pulse, .swing, .beatZoom, .flicker, .skew, .mirror, .strobe:
            return .motion
        case .waveWarp, .ripple, .twirl, .bulge, .pinch, .displacement, .displacementMap, .kaleidoscope, .tile, .mirrorTile,
             .glitch, .blockGlitch, .vhs, .rgbSplit:
            return .distort
        case .gaussianBlur, .autoMotionBlur, .motionBlur, .zoomBlur, .lensBlur, .glow, .sharpen:
            return .blur
        case .pixelate, .hexPixelate, .pointillize, .halftone, .dither, .posterize, .threshold, .crystallize,
             .edges, .neon, .comic, .scanlines, .grain, .oldFilm, .vignette:
            return .stylize
        case .blackWhite, .sepia, .duotone, .filmLook, .invert, .hueShift, .colourCycle, .colourize, .gradientOverlay, .fill, .chromaKey:
            return .colour
        case .dropShadow, .outline, .shine, .lightLeak:
            return .light
        }
    }

    var params: [EffectParam] {
        switch self {
        // Motion
        case .oscillate:
            return [
                EffectParam("Frequency", 0...20, 1, "%.2f Hz"),
                EffectParam("Magnitude", 0...1500, 60, "%.0f"),
                EffectParam("Angle", 0...360, 0, "%.0f°"),
                EffectParam("Phase", 0...360, 0, "%.0f°")
            ]
        case .shake:
            return [
                EffectParam("Intensity", 0...300, 40, "%.0f"),
                EffectParam("Rotation", 0...30, 4, "%.1f°"),
                EffectParam("Speed", 0...40, 12, "%.1f"),
                EffectParam("Seed", 0...100, 1, "%.0f"),
                EffectParam("Zoom", 0...0.5, 0.08, "%.2f"),
                EffectParam("Motion blur", 0...1, 0.6, "%.2f")
            ]
        case .wiggle:
            return [
                EffectParam("Amount", 0...400, 30, "%.0f"),
                EffectParam("Rotation", 0...45, 0, "%.0f°"),
                EffectParam("Speed", 0...10, 1, "%.2f"),
                EffectParam("Seed", 0...100, 1, "%.0f")
            ]
        case .bounce:
            return [
                EffectParam("Height", 0...1000, 140, "%.0f"),
                EffectParam("Speed", 0.1...6, 1.5, "%.2f Hz"),
                EffectParam("Squash", 0...0.6, 0.15, "%.2f")
            ]
        case .spin:
            return [EffectParam("Speed", -1080...1080, 90, "%.0f°/s")]
        case .pulse:
            return [
                EffectParam("Amount", 0...1, 0.15, "%.2f"),
                EffectParam("Speed", 0...10, 1.5, "%.2f Hz")
            ]
        case .swing:
            return [
                EffectParam("Angle", 0...90, 20, "%.0f°"),
                EffectParam("Speed", 0...6, 1, "%.2f Hz")
            ]
        case .beatZoom:
            return [
                EffectParam("BPM", 30...240, 120, "%.0f"),
                EffectParam("Amount", 0...1, 0.12, "%.2f"),
                EffectParam("Decay", 1...20, 8, "%.1f")
            ]
        case .flicker:
            return [
                EffectParam("Amount", 0...1, 0.6, "%.2f"),
                EffectParam("Speed", 1...30, 12, "%.1f")
            ]
        case .skew:
            return [
                EffectParam("Skew X", -70...70, 15, "%.0f°"),
                EffectParam("Skew Y", -70...70, 0, "%.0f°")
            ]
        case .mirror:
            return [
                EffectParam("Flip horizontal", 0...1, 1, "%.0f"),
                EffectParam("Flip vertical", 0...1, 0, "%.0f")
            ]
        case .strobe:
            return [
                EffectParam("Speed", 0.5...30, 6, "%.1f Hz"),
                EffectParam("Off opacity", 0...1, 0, "%.2f")
            ]

        // Distort
        case .waveWarp:
            return [
                EffectParam("Height", 0...300, 30, "%.0f"),
                EffectParam("Width", 10...1500, 220, "%.0f"),
                EffectParam("Speed", -10...10, 1, "%.2f"),
                EffectParam("Direction", 0...360, 0, "%.0f°")
            ]
        case .ripple:
            return [
                EffectParam("Height", 0...150, 15, "%.0f"),
                EffectParam("Width", 5...600, 60, "%.0f"),
                EffectParam("Speed", -10...10, 2, "%.2f"),
                EffectParam("Centre X", -1500...1500, 0, "%.0f"),
                EffectParam("Centre Y", -1500...1500, 0, "%.0f")
            ]
        case .twirl:
            return [
                EffectParam("Angle", -1080...1080, 180, "%.0f°"),
                EffectParam("Radius", 10...3000, 400, "%.0f"),
                EffectParam("Centre X", -1500...1500, 0, "%.0f"),
                EffectParam("Centre Y", -1500...1500, 0, "%.0f")
            ]
        case .bulge:
            return [
                EffectParam("Amount", -1...1, 0.5, "%.2f"),
                EffectParam("Radius", 10...3000, 400, "%.0f"),
                EffectParam("Centre X", -1500...1500, 0, "%.0f"),
                EffectParam("Centre Y", -1500...1500, 0, "%.0f")
            ]
        case .pinch:
            return [
                EffectParam("Amount", 0...2, 0.5, "%.2f"),
                EffectParam("Radius", 10...3000, 400, "%.0f"),
                EffectParam("Centre X", -1500...1500, 0, "%.0f"),
                EffectParam("Centre Y", -1500...1500, 0, "%.0f")
            ]
        case .displacement:
            return [
                EffectParam("Amount", 0...400, 40, "%.0f"),
                EffectParam("Size", 4...800, 120, "%.0f"),
                EffectParam("Speed", 0...10, 1, "%.2f")
            ]
        case .displacementMap:
            return [
                EffectParam("Map (0 waves, 1 ripples, 2 noise, 3 stripes, 4 checker)", 0...4, 0, "%.0f"),
                EffectParam("Amount", 0...400, 40, "%.0f"),
                EffectParam("Map size", 4...800, 80, "%.0f"),
                EffectParam("Speed", -10...10, 1, "%.2f"),
                EffectParam("Angle", 0...360, 0, "%.0f°")
            ]
        case .kaleidoscope:
            return [
                EffectParam("Segments", 2...24, 6, "%.0f"),
                EffectParam("Angle", -180...180, 0, "%.0f°")
            ]
        case .tile:
            return [EffectParam("Count", 1...12, 3, "%.1f")]
        case .mirrorTile:
            return [
                EffectParam("Size", 10...2000, 300, "%.0f"),
                EffectParam("Angle", -180...180, 0, "%.0f°")
            ]
        case .glitch:
            return [
                EffectParam("Amount", 0...300, 40, "%.0f"),
                EffectParam("Slices", 2...80, 16, "%.0f"),
                EffectParam("Speed", 0...30, 10, "%.1f"),
                EffectParam("Colour split", 0...80, 8, "%.0f")
            ]
        case .blockGlitch:
            return [
                EffectParam("Amount", 0...500, 60, "%.0f"),
                EffectParam("Block size", 4...300, 40, "%.0f"),
                EffectParam("Density", 0...1, 0.3, "%.2f"),
                EffectParam("Speed", 0...30, 8, "%.1f"),
                EffectParam("Colour split", 0...80, 12, "%.0f")
            ]
        case .vhs:
            return [
                EffectParam("Amount", 0...1, 0.6, "%.2f"),
                EffectParam("Speed", 0...10, 2, "%.1f")
            ]
        case .rgbSplit:
            return [
                EffectParam("Amount", 0...150, 12, "%.0f"),
                EffectParam("Angle", 0...360, 0, "%.0f°")
            ]

        // Blur & glow
        case .gaussianBlur:
            return [EffectParam("Radius", 0...150, 12, "%.0f")]
        case .autoMotionBlur:
            return [
                EffectParam("Amount", 0...3, 1, "%.2f"),
                EffectParam("Max blur", 5...300, 120, "%.0f")
            ]
        case .chromaKey:
            return [
                EffectParam("Key hue", 0...360, 120, "%.0f°"),
                EffectParam("Hue range", 2...180, 35, "%.0f°"),
                EffectParam("Softness", 0...90, 15, "%.0f°"),
                EffectParam("Min saturation", 0...1, 0.25, "%.2f"),
                EffectParam("Mode (0 remove colour, 1 keep only colour)", 0...1, 0, "%.0f"),
                EffectParam("Spill removal", 0...1, 0.5, "%.2f")
            ]
        case .motionBlur:
            return [
                EffectParam("Radius", 0...150, 25, "%.0f"),
                EffectParam("Angle", 0...360, 0, "%.0f°")
            ]
        case .zoomBlur:
            return [EffectParam("Amount", 0...150, 20, "%.0f")]
        case .lensBlur:
            return [
                EffectParam("Radius", 0...60, 12, "%.0f"),
                EffectParam("Ring", 0...1, 0.3, "%.2f")
            ]
        case .glow:
            return [
                EffectParam("Radius", 0...150, 25, "%.0f"),
                EffectParam("Intensity", 0...4, 1, "%.2f")
            ]
        case .sharpen:
            return [EffectParam("Sharpness", 0...3, 0.6, "%.2f")]

        // Stylize
        case .pixelate:
            return [EffectParam("Size", 2...300, 24, "%.0f")]
        case .hexPixelate:
            return [EffectParam("Size", 2...300, 24, "%.0f")]
        case .pointillize:
            return [EffectParam("Dot size", 2...100, 12, "%.0f")]
        case .halftone:
            return [
                EffectParam("Dot size", 2...120, 12, "%.0f"),
                EffectParam("Angle", 0...180, 0, "%.0f°")
            ]
        case .dither:
            return [EffectParam("Intensity", 0...5, 0.6, "%.2f")]
        case .posterize:
            return [EffectParam("Levels", 2...30, 6, "%.0f")]
        case .threshold:
            return [
                EffectParam("Level", 0...1, 0.5, "%.2f"),
                EffectParam("Softness", 0...0.5, 0.02, "%.2f")
            ]
        case .crystallize:
            return [EffectParam("Size", 2...300, 30, "%.0f")]
        case .edges:
            return [EffectParam("Intensity", 0...20, 3, "%.1f")]
        case .neon:
            return [
                EffectParam("Hue", 0...360, 190, "%.0f°"),
                EffectParam("Edges", 0...20, 6, "%.1f"),
                EffectParam("Glow", 0...60, 12, "%.0f"),
                EffectParam("Keep image", 0...1, 0.25, "%.2f")
            ]
        case .comic:
            return []
        case .scanlines:
            return [
                EffectParam("Spacing", 1...40, 4, "%.1f"),
                EffectParam("Intensity", 0...1, 0.4, "%.2f"),
                EffectParam("Scroll", -100...100, 0, "%.0f")
            ]
        case .grain:
            return [
                EffectParam("Amount", 0...1, 0.3, "%.2f"),
                EffectParam("Size", 1...10, 2, "%.1f")
            ]
        case .oldFilm:
            return [
                EffectParam("Amount", 0...1, 0.8, "%.2f"),
                EffectParam("Speed", 1...30, 12, "%.1f")
            ]
        case .vignette:
            return [
                EffectParam("Intensity", 0...3, 1, "%.2f"),
                EffectParam("Radius", 0...3, 1, "%.2f")
            ]

        // Colour
        case .blackWhite:
            return [
                EffectParam("Amount", 0...1, 1, "%.2f"),
                EffectParam("Contrast", 0.5...2, 1.1, "%.2f")
            ]
        case .sepia:
            return [EffectParam("Amount", 0...1, 0.8, "%.2f")]
        case .duotone:
            return [
                EffectParam("Shadow hue", 0...360, 250, "%.0f°"),
                EffectParam("Highlight hue", 0...360, 40, "%.0f°"),
                EffectParam("Amount", 0...1, 1, "%.2f")
            ]
        case .filmLook:
            return [
                EffectParam("Style (0 chrome … 6 transfer)", 0...6, 0, "%.0f"),
                EffectParam("Amount", 0...1, 1, "%.2f")
            ]
        case .invert:
            return [EffectParam("Amount", 0...1, 1, "%.2f")]
        case .hueShift:
            return [EffectParam("Hue", -180...180, 90, "%.0f°")]
        case .colourCycle:
            return [EffectParam("Speed", -720...720, 120, "%.0f°/s")]
        case .colourize:
            return [
                EffectParam("Hue", 0...360, 30, "%.0f°"),
                EffectParam("Intensity", 0...1, 1, "%.2f")
            ]
        case .gradientOverlay:
            return [
                EffectParam("Hue A", 0...360, 280, "%.0f°"),
                EffectParam("Hue B", 0...360, 30, "%.0f°"),
                EffectParam("Angle", 0...360, 90, "%.0f°"),
                EffectParam("Amount", 0...1, 0.7, "%.2f")
            ]
        case .fill:
            return [
                EffectParam("Hue", 0...360, 20, "%.0f°"),
                EffectParam("Saturation", 0...1, 0.8, "%.2f"),
                EffectParam("Brightness", 0...1, 1, "%.2f"),
                EffectParam("Amount", 0...1, 1, "%.2f")
            ]

        // Light & shadow
        case .dropShadow:
            return [
                EffectParam("Distance", 0...300, 20, "%.0f"),
                EffectParam("Angle", 0...360, 45, "%.0f°"),
                EffectParam("Blur", 0...100, 15, "%.0f"),
                EffectParam("Opacity", 0...1, 0.6, "%.2f")
            ]
        case .outline:
            return [
                EffectParam("Width", 0...60, 8, "%.0f"),
                EffectParam("Hue", 0...360, 0, "%.0f°"),
                EffectParam("Saturation", 0...1, 0, "%.2f"),
                EffectParam("Brightness", 0...1, 1, "%.2f")
            ]
        case .shine:
            return [
                EffectParam("Width", 10...400, 60, "%.0f"),
                EffectParam("Speed", 0.05...5, 0.8, "%.2f"),
                EffectParam("Angle", 0...180, 30, "%.0f°"),
                EffectParam("Intensity", 0...1, 0.8, "%.2f")
            ]
        case .lightLeak:
            return [
                EffectParam("Amount", 0...1, 0.7, "%.2f"),
                EffectParam("Speed", 0...3, 0.4, "%.2f"),
                EffectParam("Hue", 0...360, 25, "%.0f°")
            ]
        }
    }
}

struct Effect: Identifiable, Codable, Equatable {
    var id = UUID()
    var kind: EffectKind
    var enabled = true
    var params: [AnimProp]

    enum CodingKeys: String, CodingKey { case id, kind, enabled, params }
}

extension Effect {
    init(kind: EffectKind) {
        self.kind = kind
        self.params = kind.params.map { AnimProp($0.defaultValue) }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(.id, UUID())
        kind = try c.decode(EffectKind.self, forKey: .kind)
        enabled = c.value(.enabled, true)
        var loaded = c.value(.params, [AnimProp]())
        let schema = kind.params
        // Oscillate changed to frequency / magnitude / angle in 0.6.
        if kind == .oscillate && loaded.count == 6 {
            loaded = []
        }
        if loaded.count < schema.count {
            loaded += schema[loaded.count...].map { AnimProp($0.defaultValue) }
        }
        params = loaded
    }

    func value(_ index: Int, at t: Double) -> Double {
        if index < params.count { return params[index].at(t) }
        let schema = kind.params
        return index < schema.count ? schema[index].defaultValue : 0
    }
}
