import Foundation
import AVFoundation

enum AudioToolError: LocalizedError {
    case noAudio, readFailed, processFailed

    var errorDescription: String? {
        switch self {
        case .noAudio: return "There's no sound in that file."
        case .readFailed: return "The sound couldn't be read."
        case .processFailed: return "The audio effect couldn't be applied."
        }
    }
}

// MARK: - Sound effects (made in code, so no files to download)

enum SoundEffect: String, CaseIterable, Identifiable {
    case gunshot, shutter, slice, whoosh, punch, pop, boom, ding, glitch, riser

    var id: String { rawValue }

    var title: String {
        switch self {
        case .gunshot: return "Gun shot"
        case .shutter: return "Camera shutter"
        case .slice: return "Slice"
        case .whoosh: return "Whoosh"
        case .punch: return "Punch"
        case .pop: return "Pop"
        case .boom: return "Boom"
        case .ding: return "Ding"
        case .glitch: return "Glitch"
        case .riser: return "Riser"
        }
    }

    var icon: String {
        switch self {
        case .gunshot: return "burst.fill"
        case .shutter: return "camera.fill"
        case .slice: return "scissors"
        case .whoosh: return "wind"
        case .punch: return "hand.raised.fill"
        case .pop: return "circle.fill"
        case .boom: return "flame.fill"
        case .ding: return "bell.fill"
        case .glitch: return "waveform.path.ecg"
        case .riser: return "arrow.up.right"
        }
    }
}

enum AudioTools {
    static let sampleRate = 44_100.0

    // MARK: Reading

    /// Reads the sound as mono floats at a low sample rate (enough for waveforms and beats).
    static func loadMono(url: URL, rate: Double = 8_000) async throws -> [Float] {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { throw AudioToolError.noAudio }
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
            AVNumberOfChannelsKey: 1,
            AVSampleRateKey: rate
        ])
        guard reader.canAdd(output) else { throw AudioToolError.readFailed }
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? AudioToolError.readFailed }
        var samples: [Float] = []
        while let buffer = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
            let length = CMBlockBufferGetDataLength(block)
            var chunk = [Float](repeating: 0, count: length / MemoryLayout<Float>.size)
            chunk.withUnsafeMutableBytes { raw in
                if let base = raw.baseAddress {
                    _ = CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: base)
                }
            }
            samples.append(contentsOf: chunk)
        }
        if reader.status == .failed { throw reader.error ?? AudioToolError.readFailed }
        return samples
    }

    static func waveform(_ samples: [Float], buckets: Int = 600) -> [Float] {
        guard !samples.isEmpty else { return [] }
        let size = max(samples.count / buckets, 1)
        var peaks: [Float] = []
        var i = 0
        while i < samples.count {
            let end = min(i + size, samples.count)
            var peak: Float = 0
            for j in i..<end { peak = max(peak, abs(samples[j])) }
            peaks.append(peak)
            i = end
        }
        let top = max(peaks.max() ?? 1, 0.0001)
        return peaks.map { min($0 / top, 1) }
    }

    /// Finds beats from sudden jumps in loudness. Returns times in seconds from the start of the file.
    static func detectBeats(_ samples: [Float], rate: Double = 8_000) -> [Double] {
        let hop = 256
        guard samples.count > hop * 8 else { return [] }
        var energy: [Double] = []
        var i = 0
        while i + hop <= samples.count {
            var sum = 0.0
            for j in i..<(i + hop) { sum += Double(samples[j] * samples[j]) }
            energy.append(sqrt(sum / Double(hop)))
            i += hop
        }
        var flux = [Double](repeating: 0, count: energy.count)
        for k in 1..<energy.count { flux[k] = max(0, energy[k] - energy[k - 1]) }
        let frameTime = Double(hop) / rate
        let window = max(Int(0.6 / frameTime), 2)
        let minGap = 0.22
        var beats: [Double] = []
        for k in 1..<(flux.count - 1) {
            let lo = max(0, k - window), hi = min(flux.count - 1, k + window)
            var mean = 0.0
            for m in lo...hi { mean += flux[m] }
            mean /= Double(hi - lo + 1)
            let isPeak = flux[k] >= flux[k - 1] && flux[k] >= flux[k + 1]
            if isPeak && flux[k] > mean * 1.6 + 0.004 {
                let t = Double(k) * frameTime
                if let last = beats.last, t - last < minGap { continue }
                beats.append(t)
            }
        }
        return beats
    }

    // MARK: Writing

    static func writeWAV(_ samples: [Float], rate: Double = sampleRate, to url: URL) throws {
        var data = Data()
        func append<T>(_ value: T) {
            var v = value
            withUnsafeBytes(of: &v) { data.append(contentsOf: $0) }
        }
        let byteCount = UInt32(samples.count * 2)
        data.append(contentsOf: Array("RIFF".utf8))
        append(UInt32(36 + byteCount).littleEndian)
        data.append(contentsOf: Array("WAVEfmt ".utf8))
        append(UInt32(16).littleEndian)
        append(UInt16(1).littleEndian)
        append(UInt16(1).littleEndian)
        append(UInt32(rate).littleEndian)
        append(UInt32(rate * 2).littleEndian)
        append(UInt16(2).littleEndian)
        append(UInt16(16).littleEndian)
        data.append(contentsOf: Array("data".utf8))
        append(byteCount.littleEndian)
        for s in samples {
            append(Int16(max(-1, min(1, s)) * 32_000).littleEndian)
        }
        try data.write(to: url, options: .atomic)
    }

    // MARK: Sound effect synthesis

    static func synthesize(_ effect: SoundEffect) -> [Float] {
        let sr = sampleRate
        var rng = SystemRandomNumberGenerator()
        func noise() -> Double { Double.random(in: -1...1, using: &rng) }
        func make(_ seconds: Double, _ f: (Double, Int) -> Double) -> [Float] {
            let n = Int(seconds * sr)
            return (0..<n).map { Float(f(Double($0) / sr, $0)) }
        }
        var lowState = 0.0
        func lowPass(_ x: Double, _ amount: Double) -> Double {
            lowState += (x - lowState) * amount
            return lowState
        }

        switch effect {
        case .gunshot:
            return make(0.9) { t, _ in
                let crack = noise() * exp(-t * 38)
                let body = lowPass(noise(), 0.08) * exp(-t * 7) * 2.2
                let thump = sin(2 * .pi * 70 * t * exp(-t * 3)) * exp(-t * 14) * 0.9
                return (crack + body + thump) * 0.75
            }
        case .shutter:
            return make(0.3) { t, _ in
                func click(_ at: Double) -> Double {
                    let d = t - at
                    guard d >= 0 else { return 0 }
                    return (noise() * 0.7 + sin(2 * .pi * 2_400 * d) * 0.5) * exp(-d * 160)
                }
                return (click(0) + click(0.11) * 0.8) * 0.8
            }
        case .slice:
            return make(0.7) { t, _ in
                let swish = noise() * sin(.pi * min(t / 0.18, 1)) * exp(-t * 9) * 0.5
                let ring = (sin(2 * .pi * 3_100 * t) + 0.6 * sin(2 * .pi * 4_650 * t)) * exp(-t * 6) * (t > 0.05 ? 0.35 : 0)
                return swish + ring
            }
        case .whoosh:
            return make(0.8) { t, _ in
                let shape = sin(.pi * t / 0.8)
                let bright = 0.02 + 0.25 * shape
                return lowPass(noise(), bright) * shape * 2.4
            }
        case .punch:
            return make(0.45) { t, _ in
                let thump = sin(2 * .pi * 95 * t * exp(-t * 6)) * exp(-t * 16)
                let slap = lowPass(noise(), 0.3) * exp(-t * 45) * 1.5
                return (thump + slap) * 0.9
            }
        case .pop:
            return make(0.18) { t, _ in
                sin(2 * .pi * (900 - 2_600 * t) * t) * exp(-t * 32) * 0.8
            }
        case .boom:
            return make(2.0) { t, _ in
                let sub = sin(2 * .pi * 48 * t * exp(-t * 0.8)) * exp(-t * 2.2)
                let rumble = lowPass(noise(), 0.02) * exp(-t * 1.6) * 3
                return (sub + rumble) * 0.8
            }
        case .ding:
            return make(1.6) { t, _ in
                (sin(2 * .pi * 1_318 * t) + 0.4 * sin(2 * .pi * 2_636 * t) + 0.2 * sin(2 * .pi * 3_954 * t)) * exp(-t * 3.2) * 0.45
            }
        case .glitch:
            return make(0.5) { t, i in
                let step = Int(t * 40)
                let freq = [220.0, 1_760, 440, 3_520, 110, 880][step % 6]
                let square: Double = sin(2 * .pi * freq * t) > 0 ? 1 : -1
                let crush = Double((i / 30) % 2 == 0 ? 1 : -1) * 0.2
                return (square * 0.35 + crush * noise()) * (step % 3 == 2 ? 0.2 : 1)
            }
        case .riser:
            return make(2.2) { t, _ in
                let f = 200 + 1_800 * t * t / 4.84
                let tone = sin(2 * .pi * f * t) * 0.3
                let air = lowPass(noise(), 0.03 + 0.4 * t / 2.2) * 1.2
                return (tone + air) * (t / 2.2) * 0.8
            }
        }
    }

    /// Makes (or reuses) the sound effect file in the Media folder.
    static func soundEffectFile(_ effect: SoundEffect) throws -> String {
        let name = "sfx-\(effect.rawValue)-v1.wav"
        let url = Store.media(name)
        if !FileManager.default.fileExists(atPath: url.path) {
            try writeWAV(synthesize(effect), to: url)
        }
        return name
    }

    // MARK: Audio effects (baked into a new file)

    static func process(source: URL, fx: AudioFX) async throws -> URL {
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".m4a")
        let asset = AVURLAsset(url: source)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        guard !audioTracks.isEmpty,
              let exporter = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
            throw AudioToolError.noAudio
        }
        exporter.outputURL = temp
        exporter.outputFileType = .m4a
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            exporter.exportAsynchronously { c.resume() }
        }
        guard exporter.status == .completed else { throw exporter.error ?? AudioToolError.processFailed }
        defer { try? FileManager.default.removeItem(at: temp) }

        let output = Store.media(UUID().uuidString + ".caf")
        try await Task.detached(priority: .userInitiated) {
            try render(input: temp, output: output, fx: fx)
        }.value
        return output
    }

    private static func render(input: URL, output: URL, fx: AudioFX) throws {
        let file = try AVAudioFile(forReading: input)
        let format = file.processingFormat
        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        let pitch = AVAudioUnitTimePitch()
        let eq = AVAudioUnitEQ(numberOfBands: 2)
        let distortion = AVAudioUnitDistortion()
        let reverb = AVAudioUnitReverb()
        for band in eq.bands { band.bypass = true }
        distortion.wetDryMix = 0
        reverb.wetDryMix = 0
        var tail = 0.0

        switch fx {
        case .none:
            break
        case .deeper:
            pitch.pitch = -500
        case .higher:
            pitch.pitch = 500
        case .underwater:
            pitch.pitch = -120
            eq.bands[0].filterType = .lowPass
            eq.bands[0].frequency = 550
            eq.bands[0].bypass = false
            reverb.loadFactoryPreset(.mediumRoom)
            reverb.wetDryMix = 35
            tail = 1.2
        case .reverb:
            reverb.loadFactoryPreset(.largeHall)
            reverb.wetDryMix = 45
            tail = 2.5
        case .bassBoost:
            eq.bands[0].filterType = .lowShelf
            eq.bands[0].frequency = 120
            eq.bands[0].gain = 10
            eq.bands[0].bypass = false
            eq.globalGain = -4
        case .telephone:
            eq.bands[0].filterType = .highPass
            eq.bands[0].frequency = 450
            eq.bands[0].bypass = false
            eq.bands[1].filterType = .lowPass
            eq.bands[1].frequency = 3_200
            eq.bands[1].bypass = false
        case .robot:
            distortion.loadFactoryPreset(.speechCosmicInterference)
            distortion.wetDryMix = 60
        }

        for node in [player, pitch, eq, distortion, reverb] as [AVAudioNode] { engine.attach(node) }
        engine.connect(player, to: pitch, format: format)
        engine.connect(pitch, to: eq, format: format)
        engine.connect(eq, to: distortion, format: format)
        engine.connect(distortion, to: reverb, format: format)
        engine.connect(reverb, to: engine.mainMixerNode, format: format)

        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 4_096)
        try engine.start()
        player.scheduleFile(file, at: nil)
        player.play()

        let out = try AVAudioFile(forWriting: output, settings: format.settings)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: engine.manualRenderingMaximumFrameCount) else {
            throw AudioToolError.processFailed
        }
        let total = file.length + AVAudioFramePosition(tail * format.sampleRate)
        while engine.manualRenderingSampleTime < total {
            let remaining = AVAudioFrameCount(total - engine.manualRenderingSampleTime)
            let frames = min(buffer.frameCapacity, remaining)
            let status = try engine.renderOffline(frames, to: buffer)
            switch status {
            case .success:
                try out.write(from: buffer)
            case .insufficientDataFromInputNode, .cannotDoInCurrentContext:
                continue
            case .error:
                throw AudioToolError.processFailed
            @unknown default:
                throw AudioToolError.processFailed
            }
        }
        player.stop()
        engine.stop()
    }
}
