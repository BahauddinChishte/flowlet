import AVFoundation
import AppKit

enum AmbientSound: String, CaseIterable, Identifiable {
    case off = "Off"
    case tick = "Ticking Clock"
    case rain = "Soft Rain"
    case night = "Night"
    case brown = "Brown Noise"
    var id: String { rawValue }
}

/// Completion chimes: the built-in macOS system sounds.
enum CompletionSound: String, CaseIterable, Identifiable {
    case glass = "Glass", hero = "Hero", ping = "Ping", submarine = "Submarine"
    case tink = "Tink", purr = "Purr", bottle = "Bottle", funk = "Funk", pop = "Pop", blow = "Blow"
    var id: String { rawValue }
}

@MainActor
enum Chime {
    private static var current: NSSound?
    static func play(_ s: CompletionSound) {
        current?.stop()
        current = NSSound(named: NSSound.Name(s.rawValue))
        current?.play()
    }
}

/// Synthesises calm background sounds in real time, so the app ships no audio files.
@MainActor
final class AmbientEngine {
    private let engine = AVAudioEngine()
    private let generator = Generator()
    private var stopWork: DispatchWorkItem?

    init() {
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
        let gen = generator
        let node = AVAudioSourceNode(format: format) { _, _, frames, abl in
            let buffers = UnsafeMutableAudioBufferListPointer(abl)
            guard let first = buffers.first, let data = first.mData else { return noErr }
            let ptr = data.assumingMemoryBound(to: Float.self)
            gen.render(ptr, Int(frames))
            for b in buffers.dropFirst() {
                if let d = b.mData { memcpy(d, data, Int(frames) * MemoryLayout<Float>.size) }
            }
            return noErr
        }
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
    }

    /// Fades the sound in (or out when `sound` is `.off`).
    func play(_ sound: AmbientSound, volume: Double) {
        stopWork?.cancel()
        if sound == .off {
            generator.target = 0
            let work = DispatchWorkItem { [weak self] in self?.engine.pause() }
            stopWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
            return
        }
        generator.mode = sound
        generator.target = Float(volume)
        if !engine.isRunning { try? engine.start() }
    }
}

/// Audio-thread sample generator. Fields are written from the main thread and read from the
/// audio thread; they are plain scalars, so a torn read at worst gives one slightly odd buffer.
private final class Generator: @unchecked Sendable {
    var mode: AmbientSound = .off
    var target: Float = 0

    private let sr: Double = 44_100
    private var gain: Float = 0
    private var rng: UInt64 = 0x9E37_79B9_7F4A_7C15
    private var brown: Float = 0
    private var hiss: Float = 0
    private var n = 0
    private var dropEnv: Float = 0, dropFreq: Float = 3000, dropPhase: Float = 0

    @inline(__always) private func white() -> Float {
        rng ^= rng << 13; rng ^= rng >> 7; rng ^= rng << 17
        return Float(Int64(bitPattern: rng) >> 11) / Float(1 << 52)
    }

    private func cricket(_ freq: Double, cycle: Double, offset: Int) -> Float {
        let c = Int(cycle * sr)
        let t = Double((n + offset) % c) / sr
        var amp = 0.0
        for k in 0..<3 {
            let d = t - Double(k) * 0.06
            if d >= 0 && d < 0.03 { amp = sin(Double.pi * d / 0.03) }
        }
        guard amp > 0 else { return 0 }
        return Float(sin(2 * Double.pi * freq * Double(n) / sr) * amp * 0.035)
    }

    func render(_ out: UnsafeMutablePointer<Float>, _ frames: Int) {
        for i in 0..<frames {
            gain += (target - gain) * 0.00004
            var s: Float = 0
            switch mode {
            case .off:
                break
            case .tick:
                let period = Int(sr)
                let t = Float(n % period) / Float(sr)
                let tock = (n / period) % 2 == 1
                let f: Float = tock ? 900 : 1300
                let click = expf(-t * 90) * (sinf(2 * .pi * f * t) * 0.7 + white() * 0.3)
                let body = expf(-t * 40) * sinf(2 * .pi * 170 * t) * 0.3
                s = (click + body) * 0.5
            case .rain:
                hiss += 0.3 * (white() - hiss)
                brown = (brown + 0.02 * white()) / 1.02
                s = hiss * 0.28 + brown * 1.2
                if (white() + 1) * 0.5 < 0.00012 { dropEnv = 1; dropFreq = 2000 + (white() + 1) * 1500 }
                dropEnv *= 0.9985
                dropPhase += 2 * .pi * dropFreq / Float(sr)
                if dropPhase > 2 * .pi { dropPhase -= 2 * .pi }
                s += sinf(dropPhase) * dropEnv * 0.04
            case .brown:
                brown = (brown + 0.02 * white()) / 1.02
                s = brown * 3.0
            case .night:
                brown = (brown + 0.02 * white()) / 1.02
                s = brown * 1.4 + cricket(4800, cycle: 0.9, offset: 0) + cricket(4400, cycle: 1.13, offset: 20_000)
            }
            out[i] = max(-1, min(1, s * gain))
            n &+= 1
        }
    }
}
