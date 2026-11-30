import UIKit
import CoreImage

extension Kernels {
    static let ripple: CIWarpKernel? = CIWarpKernel(source: """
    kernel vec2 rippleWarp(vec2 c, float amp, float wavelength, float phase)
    {
        vec2 d = destCoord();
        vec2 v = d - c;
        float r = length(v);
        float k = amp * sin(6.2831853 * r / wavelength - phase);
        vec2 dirn = r > 0.001 ? v / r : vec2(0.0);
        return d + dirn * k;
    }
    """)

    static let blocks: CIWarpKernel? = CIWarpKernel(source: """
    kernel vec2 blockGlitch(float amount, float block, float density, float seed)
    {
        vec2 d = destCoord();
        vec2 cell = floor(d / vec2(block * 3.0, block));
        float r = fract(sin(dot(cell, vec2(12.9898, 78.233)) + seed * 43.17) * 43758.5453);
        float r2 = fract(r * 91.7);
        float on = r < density ? 1.0 : 0.0;
        vec2 shift = vec2((r2 - 0.5) * 2.0 * amount, (fract(r2 * 7.3) - 0.5) * amount * 0.3);
        return d + shift * on;
    }
    """)

    static let patternMap: CIColorKernel? = CIColorKernel(source: """
    kernel vec4 patternMap(float mode, vec2 c, vec2 dir, float freq, float phase)
    {
        vec2 d = destCoord();
        float v;
        if (mode < 0.5) {
            v = sin(dot(d, dir) * freq + phase);
        } else {
            v = sin(distance(d, c) * freq - phase);
        }
        v = 0.5 + 0.5 * v;
        return vec4(v, v, v, 1.0);
    }
    """)

    static let chromaKey: CIColorKernel? = CIColorKernel(source: """
    kernel vec4 chromaKey(__sample s, float keyHue, float range, float soft, float minSat, float keepMode, float spill)
    {
        vec4 p = unpremultiply(s);
        vec3 c = p.rgb;
        float mx = max(max(c.r, c.g), c.b);
        float mn = min(min(c.r, c.g), c.b);
        float delta = mx - mn;
        float sat = mx > 0.0001 ? delta / mx : 0.0;
        float h = 0.0;
        if (delta > 0.0001) {
            if (mx == c.r) { h = mod((c.g - c.b) / delta, 6.0); }
            else if (mx == c.g) { h = (c.b - c.r) / delta + 2.0; }
            else { h = (c.r - c.g) / delta + 4.0; }
            h = h * 60.0;
        }
        float dist = abs(h - keyHue);
        dist = min(dist, 360.0 - dist);
        float hueMatch = 1.0 - smoothstep(range, range + soft + 0.001, dist);
        float satMatch = smoothstep(minSat * 0.6, minSat + 0.001, sat);
        float match = hueMatch * satMatch;
        float alpha = keepMode > 0.5 ? match : 1.0 - match;
        vec3 outc = c;
        if (keepMode < 0.5 && spill > 0.0) {
            float grey = dot(c, vec3(0.299, 0.587, 0.114));
            outc = mix(c, vec3(grey), spill * hueMatch * 0.8);
        }
        return premultiply(vec4(outc, p.a * alpha));
    }
    """)

    static let scanlines: CIColorKernel? = CIColorKernel(source: """
    kernel vec4 scanlines(__sample s, float period, float intensity, float offset)
    {
        float y = destCoord().y + offset;
        float line = 0.5 + 0.5 * sin(6.2831853 * y / period);
        return vec4(s.rgb * (1.0 - intensity * line), s.a);
    }
    """)

    static let threshold: CIColorKernel? = CIColorKernel(source: """
    kernel vec4 thresholdKernel(__sample s, float level, float soft)
    {
        vec4 p = unpremultiply(s);
        float l = dot(p.rgb, vec3(0.2126, 0.7152, 0.0722));
        float v = smoothstep(level - soft - 0.0001, level + soft + 0.0001, l);
        return premultiply(vec4(vec3(v), p.a));
    }
    """)

    static let shine: CIColorKernel? = CIColorKernel(source: """
    kernel vec4 shineKernel(__sample s, vec2 dir, float pos, float width, float intensity)
    {
        float d = dot(destCoord(), dir) - pos;
        float k = intensity * exp(-(d * d) / (width * width));
        return vec4(min(s.rgb + vec3(k) * s.a, vec3(s.a)), s.a);
    }
    """)

    static let scratches: CIColorKernel? = CIColorKernel(source: """
    kernel vec4 scratches(__sample s, float seed, float count)
    {
        float x = destCoord().x;
        float r = fract(sin(floor(x / 2.0) * 12.9898 + seed * 78.233) * 43758.5453);
        float line = r > (1.0 - count * 0.002) ? 0.35 : 0.0;
        return vec4(min(s.rgb + vec3(line) * s.a, vec3(s.a)), s.a);
    }
    """)
}

/// The effects added in version 0.5.
enum MoreEffects {
    static func hash(_ n: Double) -> Double {
        let x = sin(n * 127.1 + 311.7) * 43758.5453
        return x - floor(x)
    }

    /// Smooth random value in -1...1 that changes over x.
    static func valueNoise(_ x: Double, _ seed: Double) -> Double {
        let i = floor(x)
        let f = x - i
        let a = hash(i + seed * 57.0)
        let b = hash(i + 1 + seed * 57.0)
        let u = f * f * (3 - 2 * f)
        return (a + (b - a) * u) * 2 - 1
    }

    // MARK: Motion

    static func motion(_ effect: Effect, time t: Double, motion: inout Motion) {
        func p(_ i: Int) -> Double { effect.value(i, at: t) }
        switch effect.kind {
        case .wiggle:
            let x = t * p(2)
            let seed = p(3)
            motion.dx += p(0) * valueNoise(x, seed)
            motion.dy += p(0) * valueNoise(x, seed + 9.1)
            motion.rotation += p(1) * valueNoise(x, seed + 21.7)
        case .bounce:
            let s = abs(sin(Double.pi * p(1) * t))
            motion.dy -= p(0) * s
            let squash = p(2) * (1 - s) * (1 - s)
            motion.stretchX *= 1 + squash
            motion.stretchY *= max(0.05, 1 - squash)
        case .spin:
            motion.rotation += p(0) * t
        case .pulse:
            motion.scale *= max(0.01, 1 + p(0) * (0.5 + 0.5 * sin(2 * Double.pi * p(1) * t)))
        case .swing:
            motion.rotation += p(0) * sin(2 * Double.pi * p(1) * t)
        case .beatZoom:
            let beatsPerSecond = max(p(0), 1) / 60
            let phase = (t * beatsPerSecond).truncatingRemainder(dividingBy: 1)
            motion.scale *= 1 + p(1) * exp(-phase * p(2))
        case .flicker:
            let step = floor(t * max(p(1), 0.1))
            motion.opacity *= 1 - min(max(p(0), 0), 1) * hash(step * 3.7)
        default:
            break
        }
    }

    // MARK: Picture effects

    static func apply(_ effect: Effect, to image: CIImage, box: CGRect, time t: Double) -> CIImage {
        func p(_ i: Int) -> Double { effect.value(i, at: t) }
        func cg(_ v: Double) -> CGFloat { CGFloat(v) }
        func crop(_ img: CIImage, pad: Double = 0) -> CIImage {
            img.cropped(to: box.insetBy(dx: cg(-max(pad, 0)), dy: cg(-max(pad, 0))))
        }
        func keepShape(_ img: CIImage) -> CIImage {
            img.applyingFilter("CISourceInCompositing", parameters: [kCIInputBackgroundImageKey: image])
        }
        func mix(_ target: CIImage, _ amount: Double) -> CIImage {
            if amount >= 0.999 { return target }
            return image.applyingFilter("CIDissolveTransition", parameters: [
                kCIInputTargetImageKey: target,
                kCIInputTimeKey: min(max(amount, 0), 1)
            ])
        }
        let centre = CIVector(x: box.midX, y: box.midY)

        switch effect.kind {
        case .displacementMap:
            let pattern = Int(p(0).rounded())
            let amount = p(1)
            guard amount > 0.01 else { return image }
            let size = max(p(2), 1)
            let angle = p(4) * Double.pi / 180
            let phase = 2 * Double.pi * p(3) * t
            let area = box.insetBy(dx: cg(-amount), dy: cg(-amount))
            var map: CIImage?
            switch pattern {
            case 0, 1:
                map = Kernels.patternMap?.apply(extent: area, arguments: [
                    Double(pattern), centre, CIVector(x: cg(cos(angle)), y: cg(sin(angle))), 2 * Double.pi / size, phase
                ])
            case 2:
                map = CIFilter(name: "CIRandomGenerator")?.outputImage?
                    .transformed(by: CGAffineTransform(translationX: cg(t * p(3) * 3), y: cg(t * p(3) * 2)))
                    .transformed(by: CGAffineTransform(scaleX: cg(size), y: cg(size)))
            case 3:
                map = CIFilter(name: "CIStripesGenerator", parameters: [
                    kCIInputCenterKey: centre,
                    "inputColor0": CIColor(red: 1, green: 1, blue: 1),
                    "inputColor1": CIColor(red: 0, green: 0, blue: 0),
                    kCIInputWidthKey: size / 2,
                    kCIInputSharpnessKey: 0.3
                ])?.outputImage?
                    .transformed(by: CGAffineTransform(translationX: cg(t * p(3) * size), y: 0))
                    .transformed(by: CGAffineTransform(rotationAngle: cg(angle)))
            default:
                map = CIFilter(name: "CICheckerboardGenerator", parameters: [
                    kCIInputCenterKey: centre,
                    "inputColor0": CIColor(red: 1, green: 1, blue: 1),
                    "inputColor1": CIColor(red: 0, green: 0, blue: 0),
                    kCIInputWidthKey: size / 2,
                    kCIInputSharpnessKey: 0.6
                ])?.outputImage?
                    .transformed(by: CGAffineTransform(translationX: cg(t * p(3) * size), y: cg(t * p(3) * size * 0.5)))
            }
            guard let displacement = map?.cropped(to: area) else { return image }
            let out = image.applyingFilter("CIDisplacementDistortion", parameters: [
                "inputDisplacementImage": displacement,
                kCIInputScaleKey: amount
            ])
            return crop(out, pad: amount)

        case .chromaKey:
            guard let kernel = Kernels.chromaKey,
                  let out = kernel.apply(extent: image.extent, arguments: [
                    image, p(0), p(1), p(2), p(3), p(4), p(5)
                  ]) else { return image }
            return out

        case .ripple:
            let amp = p(0)
            guard amp > 0.01, let kernel = Kernels.ripple else { return image }
            let c = CIVector(x: box.midX + cg(p(3)), y: box.midY - cg(p(4)))
            let out = kernel.apply(
                extent: box.insetBy(dx: cg(-amp), dy: cg(-amp)),
                roiCallback: { _, rect in rect.insetBy(dx: CGFloat(-amp), dy: CGFloat(-amp)) },
                image: image,
                arguments: [c, amp, max(p(1), 1), 2 * Double.pi * p(2) * t])
            return out ?? image

        case .tile:
            let n = max(p(0), 1)
            let out = image.applyingFilter("CIAffineTile", parameters: [
                kCIInputTransformKey: NSValue(cgAffineTransform: CGAffineTransform(scaleX: cg(1 / n), y: cg(1 / n)))
            ])
            return crop(out)

        case .mirrorTile:
            let out = image.applyingFilter("CIFourfoldReflectedTile", parameters: [
                kCIInputCenterKey: centre,
                kCIInputAngleKey: p(1) * Double.pi / 180,
                kCIInputWidthKey: max(p(0), 2)
            ])
            return crop(out)

        case .blockGlitch:
            var out = image
            let seed = floor(t * p(3))
            let amount = p(0)
            if amount > 0.01, let kernel = Kernels.blocks {
                let sliced = kernel.apply(
                    extent: box.insetBy(dx: cg(-amount), dy: cg(-amount * 0.3)),
                    roiCallback: { _, rect in rect.insetBy(dx: CGFloat(-amount), dy: CGFloat(-amount * 0.3)) },
                    image: out,
                    arguments: [amount, max(p(1), 2), min(max(p(2), 0), 1), seed])
                out = sliced ?? out
            }
            if p(4) > 0.01 {
                out = EffectRenderer.rgbSplit(out, amount: p(4) * (0.4 + hash(seed)), angle: hash(seed + 3) * 360)
            }
            return crop(out, pad: amount)

        case .vhs:
            let a = min(max(p(0), 0), 1)
            guard a > 0.001 else { return image }
            var out = image
            if let kernel = Kernels.slices {
                let wobble = 4 + 10 * a
                let sliced = kernel.apply(
                    extent: box.insetBy(dx: cg(-wobble), dy: 0),
                    roiCallback: { _, rect in rect.insetBy(dx: CGFloat(-wobble), dy: 0) },
                    image: out,
                    arguments: [wobble, 3.0, floor(t * p(1) * 12)])
                out = sliced ?? out
            }
            out = EffectRenderer.rgbSplit(out, amount: 2 + 7 * a, angle: 0)
            out = out.applyingGaussianBlur(sigma: 0.8)
            if let kernel = Kernels.scanlines,
               let lined = kernel.apply(extent: out.extent, arguments: [out, 4.0, 0.3 * a, t * 40]) {
                out = lined
            }
            out = grain(out, box: box, amount: 0.25 * a, time: t, size: 1.5)
            return crop(keepShape(out))

        case .lensBlur:
            let radius = p(0)
            guard radius > 0.01 else { return image }
            let out = image.applyingFilter("CIBokehBlur", parameters: [
                kCIInputRadiusKey: radius,
                "inputRingAmount": p(1),
                "inputRingSize": 0.1,
                "inputSoftness": 1.0
            ])
            return crop(out, pad: radius * 2)

        case .hexPixelate:
            let out = image.applyingFilter("CIHexagonalPixellate", parameters: [
                kCIInputCenterKey: centre,
                kCIInputScaleKey: max(p(0), 1)
            ])
            return crop(keepShape(out))

        case .pointillize:
            let out = image.applyingFilter("CIPointillize", parameters: [
                kCIInputRadiusKey: max(p(0), 1),
                kCIInputCenterKey: centre
            ])
            return crop(keepShape(out))

        case .dither:
            return image.applyingFilter("CIDither", parameters: [kCIInputIntensityKey: p(0)])

        case .threshold:
            guard let kernel = Kernels.threshold,
                  let out = kernel.apply(extent: image.extent, arguments: [image, p(0), p(1)]) else { return image }
            return out

        case .neon:
            let colour = RGBA.hsb(p(0), 1, 1).ciColor
            let glowing = image
                .applyingFilter("CIEdges", parameters: [kCIInputIntensityKey: p(1)])
                .applyingFilter("CIColorMonochrome", parameters: [kCIInputColorKey: colour, kCIInputIntensityKey: 1.0])
                .applyingFilter("CIBloom", parameters: [kCIInputRadiusKey: p(2), kCIInputIntensityKey: 1.5])
            let keep = cg(min(max(p(3), 0), 1))
            let dim = image.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: keep, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: keep, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: keep, w: 0)
            ])
            let out = glowing
                .applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: dim])
                .applyingFilter("CIColorClamp")
            return crop(keepShape(out))

        case .scanlines:
            guard let kernel = Kernels.scanlines,
                  let out = kernel.apply(extent: image.extent, arguments: [image, max(p(0), 1), p(1), t * p(2)]) else { return image }
            return out

        case .oldFilm:
            let a = min(max(p(0), 0), 1)
            guard a > 0.001 else { return image }
            let step = floor(t * max(p(1), 1))
            var out = image.applyingFilter("CISepiaTone", parameters: [kCIInputIntensityKey: a])
            out = out.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: (hash(step) - 0.5) * 0.5 * a])
            out = out.applyingFilter("CIVignette", parameters: [kCIInputIntensityKey: 1.2 * a, kCIInputRadiusKey: 1.2])
            if let kernel = Kernels.scratches,
               let scratched = kernel.apply(extent: out.extent, arguments: [out, step, 2 + a * 6]) {
                out = scratched
            }
            out = grain(out, box: box, amount: 0.35 * a, time: t, size: 2)
            return crop(keepShape(out))

        case .sepia:
            return image.applyingFilter("CISepiaTone", parameters: [kCIInputIntensityKey: min(max(p(0), 0), 1)])

        case .duotone:
            let out = image.applyingFilter("CIFalseColor", parameters: [
                "inputColor0": RGBA.hsb(p(0), 0.8, 0.22).ciColor,
                "inputColor1": RGBA.hsb(p(1), 0.55, 1).ciColor
            ])
            return mix(keepShape(out), p(2))

        case .filmLook:
            let names = [
                "CIPhotoEffectChrome", "CIPhotoEffectFade", "CIPhotoEffectInstant", "CIPhotoEffectNoir",
                "CIPhotoEffectProcess", "CIPhotoEffectTonal", "CIPhotoEffectTransfer"
            ]
            let index = min(max(Int(p(0).rounded()), 0), names.count - 1)
            return mix(image.applyingFilter(names[index]), p(1))

        case .colourCycle:
            return image.applyingFilter("CIHueAdjust", parameters: [kCIInputAngleKey: t * p(0) * Double.pi / 180])

        case .gradientOverlay:
            let angle = p(2) * Double.pi / 180
            let half = Double(max(box.width, box.height)) / 2
            let dx = cg(cos(angle) * half)
            let dy = cg(sin(angle) * half)
            guard let gradient = CIFilter(name: "CILinearGradient", parameters: [
                "inputPoint0": CIVector(x: box.midX - dx, y: box.midY - dy),
                "inputPoint1": CIVector(x: box.midX + dx, y: box.midY + dy),
                "inputColor0": RGBA.hsb(p(0), 0.85, 1).ciColor,
                "inputColor1": RGBA.hsb(p(1), 0.85, 1).ciColor
            ])?.outputImage?.cropped(to: box) else { return image }
            let blended = gradient.applyingFilter("CIOverlayBlendMode", parameters: [kCIInputBackgroundImageKey: image])
            return mix(keepShape(blended), p(3))

        case .shine:
            guard let kernel = Kernels.shine else { return image }
            let angle = p(2) * Double.pi / 180
            let dir = (cos(angle), sin(angle))
            let corners = [
                Double(box.minX) * dir.0 + Double(box.minY) * dir.1,
                Double(box.maxX) * dir.0 + Double(box.minY) * dir.1,
                Double(box.minX) * dir.0 + Double(box.maxY) * dir.1,
                Double(box.maxX) * dir.0 + Double(box.maxY) * dir.1
            ]
            let low = corners.min() ?? 0
            let high = corners.max() ?? 1
            let width = max(p(0), 1)
            let sweep = (t * p(1)).truncatingRemainder(dividingBy: 1)
            let pos = low - width + sweep * (high - low + 2 * width)
            let out = kernel.apply(extent: image.extent, arguments: [
                image, CIVector(x: cg(dir.0), y: cg(dir.1)), pos, width, p(3)
            ])
            return out ?? image

        case .lightLeak:
            let amount = min(max(p(0), 0), 1)
            guard amount > 0.001 else { return image }
            let s = p(1)
            let w = Double(box.width)
            let h = Double(box.height)
            let clear = CIColor(red: 0, green: 0, blue: 0, alpha: 0)
            let c1 = CIVector(
                x: box.minX + cg(w * (0.25 + 0.3 * sin(t * s * 1.3))),
                y: box.minY + cg(h * (0.7 + 0.2 * cos(t * s))))
            let c2 = CIVector(
                x: box.minX + cg(w * (0.75 + 0.2 * cos(t * s * 0.9 + 1))),
                y: box.minY + cg(h * (0.3 + 0.25 * sin(t * s * 1.1 + 2))))
            guard let g1 = CIFilter(name: "CIRadialGradient", parameters: [
                kCIInputCenterKey: c1,
                "inputRadius0": 0,
                "inputRadius1": w * 0.7,
                "inputColor0": RGBA.hsb(p(2), 0.85, 1).ciColor,
                "inputColor1": clear
            ])?.outputImage,
            let g2 = CIFilter(name: "CIRadialGradient", parameters: [
                kCIInputCenterKey: c2,
                "inputRadius0": 0,
                "inputRadius1": w * 0.55,
                "inputColor0": RGBA.hsb(p(2) + 35, 0.7, 1).ciColor,
                "inputColor1": clear
            ])?.outputImage else { return image }
            let leak = g1.composited(over: g2).cropped(to: box)
            let lit = leak.applyingFilter("CIScreenBlendMode", parameters: [kCIInputBackgroundImageKey: image])
            return mix(keepShape(lit), amount)

        default:
            return image
        }
    }

    static func grain(_ image: CIImage, box: CGRect, amount: Double, time t: Double, size: Double) -> CIImage {
        guard amount > 0.001, let noise = CIFilter(name: "CIRandomGenerator")?.outputImage else { return image }
        let frame = floor(t * 24)
        let grainImage = noise
            .transformed(by: CGAffineTransform(translationX: CGFloat(frame * 137.0), y: CGFloat(frame * 71.0)))
            .transformed(by: CGAffineTransform(scaleX: CGFloat(max(size, 1)), y: CGFloat(max(size, 1))))
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0])
            .cropped(to: box)
        let blended = grainImage.applyingFilter("CISoftLightBlendMode", parameters: [kCIInputBackgroundImageKey: image])
        return image.applyingFilter("CIDissolveTransition", parameters: [
            kCIInputTargetImageKey: blended,
            kCIInputTimeKey: min(amount, 1)
        ])
    }
}
