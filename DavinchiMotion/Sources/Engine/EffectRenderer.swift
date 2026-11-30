import UIKit
import CoreImage

/// Applies one effect to a layer's picture. Motion effects change the layer's
/// placement through `motion` instead of the picture itself.
enum EffectRenderer {
    static func apply(_ effect: Effect, to image: CIImage, box: CGRect, time t: Double, motion: inout Motion) -> CIImage {
        func p(_ i: Int) -> Double { effect.value(i, at: t) }
        func cg(_ v: Double) -> CGFloat { CGFloat(v) }
        func crop(_ img: CIImage, pad: Double) -> CIImage {
            img.cropped(to: box.insetBy(dx: cg(-max(pad, 0)), dy: cg(-max(pad, 0))))
        }
        func centre(_ ox: Double = 0, _ oy: Double = 0) -> CIVector {
            CIVector(x: box.midX + cg(ox), y: box.midY - cg(oy))
        }

        switch effect.kind {

        // MARK: Motion
        case .oscillate:
            // Back and forth along a direction: 0° is left-right, 90° is up-down.
            let s = sin(2 * Double.pi * p(0) * t + p(3) * Double.pi / 180)
            let angle = p(2) * Double.pi / 180
            motion.dx += p(1) * s * cos(angle)
            motion.dy -= p(1) * s * sin(angle)
            return image

        case .autoMotionBlur:
            // Handled in Renderer, which knows how the layer moves.
            return image

        case .shake:
            // Camera-style shake: jerky two-layer noise, a little zoom so edges stay hidden,
            // and motion blur in the direction of movement.
            let speed = max(p(2), 0.1)
            let seed = p(3)
            func jitter(_ time: Double, _ s: Double) -> Double {
                let x = time * speed
                return MoreEffects.valueNoise(x, s) + 0.5 * MoreEffects.valueNoise(x * 2.7, s + 5.1)
            }
            let jx = jitter(t, seed)
            let jy = jitter(t, seed + 11.3)
            motion.dx += p(0) * jx
            motion.dy += p(0) * jy
            motion.rotation += p(1) * MoreEffects.valueNoise(t * speed, seed + 23.9)
            motion.scale *= 1 + max(p(4), 0)
            let blur = p(5)
            if blur > 0.01 {
                let dt = 1.0 / 30.0
                let vx = (jx - jitter(t - dt, seed)) * p(0)
                let vy = (jy - jitter(t - dt, seed + 11.3)) * p(0)
                let magnitude = hypot(vx, vy)
                if magnitude > 0.5 {
                    let blurred = image.applyingFilter("CIMotionBlur", parameters: [
                        kCIInputRadiusKey: min(magnitude * blur, 80),
                        kCIInputAngleKey: atan2(-vy, vx)
                    ])
                    return crop(blurred, pad: min(magnitude * blur, 80) * 2)
                }
            }
            return image

        case .wiggle, .bounce, .spin, .pulse, .swing, .beatZoom, .flicker:
            MoreEffects.motion(effect, time: t, motion: &motion)
            return image

        case .displacementMap, .ripple, .tile, .mirrorTile, .blockGlitch, .vhs, .lensBlur, .hexPixelate,
             .pointillize, .dither, .threshold, .neon, .scanlines, .oldFilm, .sepia, .duotone, .filmLook,
             .colourCycle, .gradientOverlay, .shine, .lightLeak, .chromaKey:
            return MoreEffects.apply(effect, to: image, box: box, time: t)

        case .skew:
            motion.skewX += p(0)
            motion.skewY += p(1)
            return image

        case .mirror:
            if p(0) >= 0.5 { motion.flipX.toggle() }
            if p(1) >= 0.5 { motion.flipY.toggle() }
            return image

        case .strobe:
            let on = sin(2 * Double.pi * p(0) * t) >= 0
            motion.opacity *= on ? 1 : p(1)
            return image

        // MARK: Distort
        case .waveWarp:
            let amp = p(0)
            guard amp > 0.01, let kernel = Kernels.wave else { return image }
            let angle = p(3) * Double.pi / 180
            let dir = CIVector(x: cg(cos(angle)), y: cg(sin(angle)))
            let phase = 2 * Double.pi * p(2) * t
            let extent = box.insetBy(dx: cg(-amp), dy: cg(-amp))
            let out = kernel.apply(
                extent: extent,
                roiCallback: { _, rect in rect.insetBy(dx: CGFloat(-amp), dy: CGFloat(-amp)) },
                image: image,
                arguments: [amp, max(p(1), 1), phase, dir])
            return out ?? image

        case .twirl:
            let out = image.applyingFilter("CITwirlDistortion", parameters: [
                kCIInputCenterKey: centre(p(2), p(3)),
                kCIInputRadiusKey: p(1),
                kCIInputAngleKey: p(0) * Double.pi / 180
            ])
            return crop(out, pad: 0)

        case .bulge:
            let out = image.applyingFilter("CIBumpDistortion", parameters: [
                kCIInputCenterKey: centre(p(2), p(3)),
                kCIInputRadiusKey: p(1),
                kCIInputScaleKey: p(0)
            ])
            return crop(out, pad: 0)

        case .pinch:
            let out = image.applyingFilter("CIPinchDistortion", parameters: [
                kCIInputCenterKey: centre(p(2), p(3)),
                kCIInputRadiusKey: p(1),
                kCIInputScaleKey: p(0)
            ])
            return crop(out, pad: 0)

        case .displacement:
            let amount = p(0)
            guard amount > 0.01, let noise = CIFilter(name: "CIRandomGenerator")?.outputImage else { return image }
            let size = max(p(1), 1)
            let map = noise
                .transformed(by: CGAffineTransform(translationX: cg(t * p(2) * 3), y: cg(t * p(2) * 2)))
                .transformed(by: CGAffineTransform(scaleX: cg(size), y: cg(size)))
                .cropped(to: box.insetBy(dx: cg(-amount), dy: cg(-amount)))
            let out = image.applyingFilter("CIDisplacementDistortion", parameters: [
                "inputDisplacementImage": map,
                kCIInputScaleKey: amount
            ])
            return crop(out, pad: amount)

        case .kaleidoscope:
            let out = image.applyingFilter("CIKaleidoscope", parameters: [
                "inputCount": max(Int(p(0).rounded()), 2),
                kCIInputCenterKey: centre(),
                kCIInputAngleKey: p(1) * Double.pi / 180
            ])
            return crop(out, pad: 0)

        case .glitch:
            var out = image
            let seed = floor(t * p(2))
            let amount = p(0)
            if amount > 0.01, let kernel = Kernels.slices {
                let band = max(Double(box.height) / max(p(1), 1), 1)
                let sliced = kernel.apply(
                    extent: box.insetBy(dx: cg(-amount), dy: 0),
                    roiCallback: { _, rect in rect.insetBy(dx: CGFloat(-amount), dy: 0) },
                    image: out,
                    arguments: [amount, band, seed])
                out = sliced ?? out
            }
            if p(3) > 0.01 {
                let jitter = abs(sin(seed * 12.9898))
                out = rgbSplit(out, amount: p(3) * (0.4 + jitter), angle: 0)
            }
            return out

        case .rgbSplit:
            return rgbSplit(image, amount: p(0), angle: p(1))

        // MARK: Blur & glow
        case .gaussianBlur:
            let radius = p(0)
            guard radius > 0.01 else { return image }
            return crop(image.applyingGaussianBlur(sigma: radius), pad: radius * 3)

        case .motionBlur:
            let radius = p(0)
            guard radius > 0.01 else { return image }
            let out = image.applyingFilter("CIMotionBlur", parameters: [
                kCIInputRadiusKey: radius,
                kCIInputAngleKey: p(1) * Double.pi / 180
            ])
            return crop(out, pad: radius * 2)

        case .zoomBlur:
            let amount = p(0)
            guard amount > 0.01 else { return image }
            let out = image.applyingFilter("CIZoomBlur", parameters: [
                kCIInputCenterKey: centre(),
                "inputAmount": amount
            ])
            return crop(out, pad: amount * 2)

        case .glow:
            let out = image.applyingFilter("CIBloom", parameters: [
                kCIInputRadiusKey: p(0),
                kCIInputIntensityKey: p(1)
            ])
            return crop(out, pad: p(0) * 2)

        case .sharpen:
            return image.applyingFilter("CISharpenLuminance", parameters: [kCIInputSharpnessKey: p(0)])

        // MARK: Stylize
        case .pixelate:
            let out = image.applyingFilter("CIPixellate", parameters: [
                kCIInputScaleKey: max(p(0), 1),
                kCIInputCenterKey: centre()
            ])
            return crop(out, pad: 0)

        case .halftone:
            let dots = image.applyingFilter("CIDotScreen", parameters: [
                kCIInputCenterKey: centre(),
                kCIInputWidthKey: max(p(0), 1),
                kCIInputAngleKey: p(1) * Double.pi / 180,
                kCIInputSharpnessKey: 0.7
            ])
            let masked = dots.applyingFilter("CISourceInCompositing", parameters: [kCIInputBackgroundImageKey: image])
            return crop(masked, pad: 0)

        case .posterize:
            return image.applyingFilter("CIColorPosterize", parameters: ["inputLevels": max(p(0), 2)])

        case .crystallize:
            let out = image.applyingFilter("CICrystallize", parameters: [
                kCIInputRadiusKey: max(p(0), 1),
                kCIInputCenterKey: centre()
            ])
            return crop(out, pad: 0)

        case .edges:
            let out = image.applyingFilter("CIEdges", parameters: [kCIInputIntensityKey: p(0)])
            return crop(out, pad: 0)

        case .comic:
            return crop(image.applyingFilter("CIComicEffect"), pad: 0)

        case .grain:
            let amount = p(0)
            guard amount > 0.001, let noise = CIFilter(name: "CIRandomGenerator")?.outputImage else { return image }
            let frame = floor(t * 24)
            let grain = noise
                .transformed(by: CGAffineTransform(translationX: cg(frame * 137.0), y: cg(frame * 71.0)))
                .transformed(by: CGAffineTransform(scaleX: cg(max(p(1), 1)), y: cg(max(p(1), 1))))
                .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0])
                .cropped(to: box)
            let blended = grain.applyingFilter("CISoftLightBlendMode", parameters: [kCIInputBackgroundImageKey: image])
            let mixed = image.applyingFilter("CIDissolveTransition", parameters: [
                kCIInputTargetImageKey: blended,
                kCIInputTimeKey: min(amount, 1)
            ])
            return mixed.applyingFilter("CISourceInCompositing", parameters: [kCIInputBackgroundImageKey: image])

        case .vignette:
            let out = image.applyingFilter("CIVignette", parameters: [
                kCIInputIntensityKey: p(0),
                kCIInputRadiusKey: p(1)
            ])
            return crop(out, pad: 0)

        // MARK: Colour
        case .blackWhite:
            let mono = image.applyingFilter("CIColorControls", parameters: [
                kCIInputSaturationKey: 1 - min(max(p(0), 0), 1),
                kCIInputContrastKey: p(1),
                kCIInputBrightnessKey: 0
            ])
            return mono

        case .invert:
            let inverted = image.applyingFilter("CIColorInvert")
            return image.applyingFilter("CIDissolveTransition", parameters: [
                kCIInputTargetImageKey: inverted,
                kCIInputTimeKey: min(max(p(0), 0), 1)
            ])

        case .hueShift:
            return image.applyingFilter("CIHueAdjust", parameters: [kCIInputAngleKey: p(0) * Double.pi / 180])

        case .colourize:
            let colour = RGBA.hsb(p(0), 1, 1).ciColor
            return image.applyingFilter("CIColorMonochrome", parameters: [
                kCIInputColorKey: colour,
                kCIInputIntensityKey: min(max(p(1), 0), 1)
            ])

        case .fill:
            let colour = RGBA.hsb(p(0), p(1), p(2))
            let filled = image.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
                "inputBiasVector": CIVector(x: cg(colour.r), y: cg(colour.g), z: cg(colour.b), w: 0)
            ])
            return image.applyingFilter("CIDissolveTransition", parameters: [
                kCIInputTargetImageKey: filled,
                kCIInputTimeKey: min(max(p(3), 0), 1)
            ])

        // MARK: Light & shadow
        case .dropShadow:
            let distance = p(0)
            let angle = p(1) * Double.pi / 180
            let blur = p(2)
            let shadow = image
                .applyingFilter("CIColorMatrix", parameters: [
                    "inputRVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                    "inputGVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                    "inputBVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                    "inputAVector": CIVector(x: 0, y: 0, z: 0, w: cg(min(max(p(3), 0), 1)))
                ])
                .applyingGaussianBlur(sigma: max(blur, 0))
                .transformed(by: CGAffineTransform(translationX: cg(cos(angle) * distance), y: cg(-sin(angle) * distance)))
            return crop(image.composited(over: shadow), pad: distance + blur * 3)

        case .outline:
            let width = p(0)
            guard width > 0.01 else { return image }
            let colour = RGBA.hsb(p(1), p(2), p(3))
            let grown = image
                .applyingFilter("CIMorphologyMaximum", parameters: [kCIInputRadiusKey: width])
                .applyingFilter("CIColorMatrix", parameters: [
                    "inputRVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                    "inputGVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                    "inputBVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                    "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
                    "inputBiasVector": CIVector(x: cg(colour.r), y: cg(colour.g), z: cg(colour.b), w: 0)
                ])
            return crop(image.composited(over: grown), pad: width + 2)
        }
    }

    /// Smooth pseudo-random wobble in roughly -1...1.
    static func noise(_ x: Double, _ seed: Double) -> Double {
        sin(x * 1.0 + seed) * 0.5 + sin(x * 2.3 + seed * 1.7) * 0.3 + sin(x * 5.1 + seed * 2.9) * 0.2
    }

    static func rgbSplit(_ image: CIImage, amount: Double, angle: Double) -> CIImage {
        guard amount > 0.01 else { return image }
        let a = angle * Double.pi / 180
        let dx = CGFloat(cos(a) * amount)
        let dy = CGFloat(sin(a) * amount)
        func channel(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CIImage {
            image.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: r, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: g, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: b, w: 0),
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1)
            ])
        }
        let red = channel(1, 0, 0).transformed(by: CGAffineTransform(translationX: dx, y: dy))
        let green = channel(0, 1, 0)
        let blue = channel(0, 0, 1).transformed(by: CGAffineTransform(translationX: -dx, y: -dy))
        return red
            .applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: green])
            .applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: blue])
            .applyingFilter("CIColorClamp")
    }
}
