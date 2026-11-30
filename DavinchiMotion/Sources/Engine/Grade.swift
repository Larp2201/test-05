import Foundation
import CoreImage

// MARK: - LUTs

struct LUTData {
    let size: Int
    let data: Data
}

enum LUTLoader {
    /// Reads a .cube 3D LUT (the format DaVinci Resolve and most grading tools export).
    static func load(url: URL) -> LUTData? {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        var size = 0
        var values: [Float] = []
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            if line.hasPrefix("LUT_3D_SIZE") {
                size = Int(line.split(separator: " ").last.map(String.init) ?? "") ?? 0
                continue
            }
            if let first = line.first, first.isLetter { continue }
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).compactMap { Float(String($0)) }
            if parts.count >= 3 {
                values.append(parts[0])
                values.append(parts[1])
                values.append(parts[2])
                values.append(1)
            }
        }
        guard size > 1, values.count == size * size * size * 4 else { return nil }
        let data = values.withUnsafeBufferPointer { Data(buffer: $0) }
        return LUTData(size: size, data: data)
    }
}

// MARK: - Custom kernels

enum Kernels {
    static let liftGammaGain: CIColorKernel? = CIColorKernel(source: """
    kernel vec4 liftGammaGain(__sample s, vec3 lift, vec3 gamma, vec3 gain)
    {
        vec4 p = unpremultiply(s);
        vec3 c = p.rgb * gain + lift * (vec3(1.0) - p.rgb);
        c = pow(max(c, vec3(0.0)), vec3(1.0) / max(gamma, vec3(0.05)));
        return premultiply(vec4(clamp(c, vec3(0.0), vec3(1.0)), p.a));
    }
    """)

    static let wave: CIWarpKernel? = CIWarpKernel(source: """
    kernel vec2 waveWarp(float amp, float wavelength, float phase, vec2 dir)
    {
        vec2 d = destCoord();
        vec2 perp = vec2(-dir.y, dir.x);
        float s = dot(d, dir);
        return d + perp * amp * sin(6.2831853 * s / wavelength + phase);
    }
    """)

    static let slices: CIWarpKernel? = CIWarpKernel(source: """
    kernel vec2 glitchSlices(float amount, float bandHeight, float seed)
    {
        vec2 d = destCoord();
        float band = floor(d.y / bandHeight);
        float r = fract(sin(band * 12.9898 + seed * 78.233) * 43758.5453);
        float dirn = fract(r * 7.13) > 0.5 ? 1.0 : -1.0;
        float shift = r > 0.55 ? (r - 0.55) / 0.45 * amount * dirn : 0.0;
        return vec2(d.x + shift, d.y);
    }
    """)
}

// MARK: - Colour grading

enum Grade {
    static let neutralCurve: [Double] = [0, 0.25, 0.5, 0.75, 1]

    static func apply(_ image: CIImage, layer l: Layer, time t: Double, luts: [String: LUTData]) -> CIImage {
        var out = image

        let exposure = l.exposure.at(t)
        if abs(exposure) > 0.001 {
            out = out.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: exposure])
        }

        let contrast = l.contrast.at(t)
        let saturation = l.saturation.at(t)
        if abs(contrast - 1) > 0.001 || abs(saturation - 1) > 0.001 {
            out = out.applyingFilter("CIColorControls", parameters: [
                kCIInputContrastKey: contrast,
                kCIInputSaturationKey: saturation,
                kCIInputBrightnessKey: 0
            ])
        }

        let temperature = l.temperature.at(t)
        let tint = l.tint.at(t)
        if abs(temperature) > 0.01 || abs(tint) > 0.01 {
            out = out.applyingFilter("CITemperatureAndTint", parameters: [
                "inputNeutral": CIVector(x: CGFloat(6500 + temperature * 35), y: CGFloat(tint)),
                "inputTargetNeutral": CIVector(x: 6500, y: 0)
            ])
        }

        let vibrance = l.vibrance.at(t)
        if abs(vibrance) > 0.001 {
            out = out.applyingFilter("CIVibrance", parameters: ["inputAmount": vibrance])
        }

        let hue = l.hue.at(t)
        if abs(hue) > 0.01 {
            out = out.applyingFilter("CIHueAdjust", parameters: [kCIInputAngleKey: hue * Double.pi / 180])
        }

        // Colour wheels.
        if !(l.lift.isNeutral && l.gamma.isNeutral && l.gain.isNeutral), let kernel = Kernels.liftGammaGain {
            let lw = wheel(l.lift), gw = wheel(l.gamma), nw = wheel(l.gain)
            let lift = CIVector(
                x: CGFloat((lw.0 + l.lift.master) * 0.25),
                y: CGFloat((lw.1 + l.lift.master) * 0.25),
                z: CGFloat((lw.2 + l.lift.master) * 0.25))
            let gamma = CIVector(
                x: CGFloat(max(0.1, 1 + (gw.0 + l.gamma.master) * 0.5)),
                y: CGFloat(max(0.1, 1 + (gw.1 + l.gamma.master) * 0.5)),
                z: CGFloat(max(0.1, 1 + (gw.2 + l.gamma.master) * 0.5)))
            let gain = CIVector(
                x: CGFloat(max(0, 1 + (nw.0 + l.gain.master) * 0.5)),
                y: CGFloat(max(0, 1 + (nw.1 + l.gain.master) * 0.5)),
                z: CGFloat(max(0, 1 + (nw.2 + l.gain.master) * 0.5)))
            if let graded = kernel.apply(extent: out.extent, arguments: [out, lift, gamma, gain]) {
                out = graded
            }
        }

        // Curve, with the Highlights and Shadows sliders folded in.
        var ys = l.curve.count == 5 ? l.curve : neutralCurve
        let highlights = l.highlights.at(t)
        let shadows = l.shadows.at(t)
        ys[0] += shadows * 0.10
        ys[1] += shadows * 0.15
        ys[3] += highlights * 0.15
        ys[4] += highlights * 0.08
        if zip(ys, neutralCurve).contains(where: { abs($0 - $1) > 0.001 }) {
            var params: [String: Any] = [:]
            for i in 0..<5 {
                params["inputPoint\(i)"] = CIVector(x: CGFloat(neutralCurve[i]), y: CGFloat(min(max(ys[i], 0), 1)))
            }
            out = out.applyingFilter("CIToneCurve", parameters: params)
        }

        // LUT.
        if let name = l.lut, let lut = luts[name], l.lutAmount > 0.001 {
            let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
            let graded = out.applyingFilter("CIColorCubeWithColorSpace", parameters: [
                "inputCubeDimension": lut.size,
                "inputCubeData": lut.data,
                "inputColorSpace": space
            ])
            if l.lutAmount >= 0.999 {
                out = graded
            } else {
                out = out.applyingFilter("CIDissolveTransition", parameters: [
                    kCIInputTargetImageKey: graded,
                    kCIInputTimeKey: l.lutAmount
                ])
            }
        }

        return out
    }

    /// Turns a wheel puck position into a balanced RGB push (red at 3 o'clock, anticlockwise through yellow and green).
    static func wheel(_ w: WheelSetting) -> (Double, Double, Double) {
        let amount = min(hypot(w.x, w.y), 1)
        guard amount > 0.0001 else { return (0, 0, 0) }
        let h = atan2(w.y, w.x)
        return (
            amount * cos(h),
            amount * cos(h - 2 * Double.pi / 3),
            amount * cos(h + 2 * Double.pi / 3))
    }
}
