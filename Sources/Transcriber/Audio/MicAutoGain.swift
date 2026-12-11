import Foundation

/// Slow automatic gain for the microphone channel (16 kHz mono).
///
/// A MacBook's built-in microphone without voice processing delivers speech around
/// −40…−50 dBFS (the system input volume is often lowered by call apps as well), while
/// AirPods / headsets arrive around −20 dBFS. The quiet case barely moves the meter and
/// sits below the echo gate's near-end thresholds. This brings the loud end of recent speech to a
/// steady target:
///
/// - Speech level = 90th percentile of 20 ms frame levels over the last ~8 s, counting only
///   frames clearly above the tracked noise floor (muted, all-zero frames never count). Runs before the
///   echo gate, whose near-end thresholds are absolute levels.
/// - Gain = target − speech level, clamped to 0…+20 dB; it rises slowly (≈3 dB/s) and falls
///   fast, so a loud voice never pumps.
/// - A per-frame limiter keeps peaks below full scale.
///
/// Never attenuates: an already loud microphone passes through unchanged.
final class MicAutoGain {
    static let frameSize = 320                      // 20 ms at 16 kHz
    private let targetDB: Float = -20
    private let maxGainDB: Float = 20
    private let riseDBPerFrame: Float = 0.06        // ≈3 dB/s
    private let fallDBPerFrame: Float = 0.6

    private var carry: [Float] = []
    private var noiseDB: Float = -70
    private var history: [Float] = []               // dB of active frames, ring buffer
    private var historyIndex = 0
    private let historySize = 400                   // 8 s of active frames
    private var framesSinceEstimate = 0
    private var wantedGainDB: Float = 0
    private(set) var gainDB: Float = 0

    /// Returns `samples` with the gain applied. Output length equals input length (the last
    /// partial frame is processed with the current gain and not delayed).
    func process(_ samples: [Float]) -> [Float] {
        guard !samples.isEmpty else { return samples }
        var out = samples
        var i = 0
        while i < out.count {
            let end = min(out.count, i + MicAutoGain.frameSize)
            analyse(out[i..<end])
            apply(&out, i..<end)
            i = end
        }
        return out
    }

    private func analyse(_ frame: ArraySlice<Float>) {
        var sum: Float = 0
        for s in frame { sum += s * s }
        let rms = (sum / Float(max(1, frame.count))).squareRoot()
        guard rms > 0 else { return }                // muted / echo-gated frame
        let db = 20 * log10(rms)

        // Noise floor: drops fast, rises slowly (≈1 dB/s).
        noiseDB = db < noiseDB ? db : min(noiseDB + 0.02, db)

        guard db > max(noiseDB + 12, -65) else { return }
        if history.count < historySize { history.append(db) } else { history[historyIndex] = db }
        historyIndex = (historyIndex + 1) % historySize
        framesSinceEstimate += 1
        guard framesSinceEstimate >= 25, history.count >= 50 else { return }   // ≥1 s of speech
        framesSinceEstimate = 0
        let sorted = history.sorted()
        let speechDB = sorted[Int(Float(sorted.count - 1) * 0.9)]
        wantedGainDB = min(maxGainDB, max(0, targetDB - speechDB))
    }

    private func apply(_ buffer: inout [Float], _ range: Range<Int>) {
        if gainDB < wantedGainDB { gainDB = min(wantedGainDB, gainDB + riseDBPerFrame) }
        else if gainDB > wantedGainDB { gainDB = max(wantedGainDB, gainDB - fallDBPerFrame) }
        guard gainDB > 0.05 else { return }
        var gain = pow(10, gainDB / 20)
        var peak: Float = 0
        for k in range { peak = max(peak, abs(buffer[k])) }
        if peak * gain > 0.9 { gain = max(1, 0.9 / max(peak, 1e-9)) }   // limiter
        for k in range { buffer[k] *= gain }
    }

    var stats: String { String(format: "gain=%.1f dB noise=%.0f dBFS", gainDB, noiseDB) }
}
