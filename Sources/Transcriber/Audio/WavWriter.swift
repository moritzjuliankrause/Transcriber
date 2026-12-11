import Foundation

/// Crash-safe incremental WAV writer (16 kHz, mono, 16-bit PCM).
/// The RIFF header is re-written and the file is fsync'ed on every flush so an
/// unclean shutdown still leaves a readable file up to the last flush.
///
/// Recordings often live in a cloud-synced folder (OneDrive, iCloud Drive). Their File
/// Provider uploads a file as soon as writing pauses for a few seconds and then swaps in its
/// own copy, after which an open handle writes into nothing: a 4 s microphone stall left
/// mic.wav at 1 s for a whole call. So while open the file is excluded from sync, and every
/// append checks that the path still is our file; if not, the writer takes over the file at
/// the path again and pads what went missing with silence, keeping the timeline intact.
final class WavWriter {
    let url: URL
    private var handle: FileHandle
    private var inode: UInt64 = 0
    private var lastCheck = Date()
    private let sampleRate: UInt32
    private var dataBytes: UInt32 = 0
    private var pendingSinceFlush = 0
    private let flushEverySamples: Int
    private let lock = NSLock()

    init(url: URL, sampleRate: Int = 16_000, flushIntervalSeconds: Double = 2) throws {
        self.url = url
        self.sampleRate = UInt32(sampleRate)
        self.flushEverySamples = Int(Double(sampleRate) * flushIntervalSeconds)
        FileManager.default.createFile(atPath: url.path, contents: nil)
        CloudSync.exclude(url, true)
        handle = try FileHandle(forWritingTo: url)
        inode = WavWriter.inode(ofHandle: handle)
        try handle.write(contentsOf: WavWriter.header(dataBytes: 0, sampleRate: self.sampleRate))
    }

    func append(_ samples: [Float]) {
        guard !samples.isEmpty else { return }
        var pcm = [Int16](repeating: 0, count: samples.count)
        for (i, s) in samples.enumerated() {
            pcm[i] = Int16(max(-1, min(1, s)) * 32767)
        }
        let data = pcm.withUnsafeBufferPointer { Data(buffer: $0) }
        lock.lock(); defer { lock.unlock() }
        if Date().timeIntervalSince(lastCheck) >= 0.25 {
            lastCheck = Date()
            if WavWriter.inode(atPath: url.path) != inode { reattachLocked(reason: "replaced by another process") }
        }
        do {
            try writeLocked(data)
        } catch {
            // One retry on the file at the path (a sync client may have pulled it from under us).
            reattachLocked(reason: "write failed: \(error.localizedDescription)")
            do { try writeLocked(data) } catch { AppLog.write("WavWriter \(url.lastPathComponent): append failed: \(error)") }
        }
    }

    private func writeLocked(_ data: Data) throws {
        try handle.seekToEnd()
        try handle.write(contentsOf: data)
        dataBytes += UInt32(data.count)
        pendingSinceFlush += data.count / 2
        if pendingSinceFlush >= flushEverySamples {
            try flushLocked()
        }
    }

    /// Opens the file now at `url` (recreating it if gone) and makes it as long as what was
    /// written so far, padding with silence; the samples since the swap are lost, but the
    /// channel's timeline stays aligned with the other one.
    private func reattachLocked(reason: String) {
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil)
        }
        CloudSync.exclude(url, true)
        guard let fresh = try? FileHandle(forWritingTo: url) else {
            AppLog.write("WavWriter \(url.lastPathComponent): \(reason); reopening failed")
            return
        }
        try? handle.close()
        handle = fresh
        inode = WavWriter.inode(ofHandle: fresh)
        let wanted = UInt64(44) + UInt64(dataBytes)
        let have = (try? fresh.seekToEnd()) ?? 0
        if have < wanted {
            if have < 44 {
                try? fresh.truncate(atOffset: 0)
                try? fresh.write(contentsOf: WavWriter.header(dataBytes: 0, sampleRate: sampleRate))
            }
            let start = max(have, 44)
            try? fresh.write(contentsOf: Data(count: Int(wanted - start)))
        } else if have > wanted {
            try? fresh.truncate(atOffset: wanted)
        }
        try? flushLocked()
        AppLog.write(String(format: "WavWriter %@: %@ – reattached, %.1f s padded with silence",
                            url.lastPathComponent, reason, Double(wanted - min(have, wanted)) / 2 / Double(sampleRate)))
    }

    private static func inode(atPath path: String) -> UInt64 {
        var st = stat()
        return stat(path, &st) == 0 ? UInt64(st.st_ino) : 0
    }

    private static func inode(ofHandle handle: FileHandle) -> UInt64 {
        var st = stat()
        return fstat(handle.fileDescriptor, &st) == 0 ? UInt64(st.st_ino) : 0
    }

    var durationSeconds: Double {
        lock.lock(); defer { lock.unlock() }
        return Double(dataBytes / 2) / Double(sampleRate)
    }

    func flush() {
        lock.lock(); defer { lock.unlock() }
        try? flushLocked()
    }

    private func flushLocked() throws {
        try handle.seek(toOffset: 0)
        try handle.write(contentsOf: WavWriter.header(dataBytes: dataBytes, sampleRate: sampleRate))
        try handle.synchronize()
        pendingSinceFlush = 0
    }

    func close() {
        lock.lock()
        if WavWriter.inode(atPath: url.path) != inode { reattachLocked(reason: "replaced by another process") }
        lock.unlock()
        flush()
        lock.lock(); try? handle.close(); lock.unlock()
        CloudSync.exclude(url, false)   // finished: let it sync
    }

    static func header(dataBytes: UInt32, sampleRate: UInt32) -> Data {
        var d = Data()
        func u32(_ v: UInt32) { var x = v.littleEndian; d.append(Data(bytes: &x, count: 4)) }
        func u16(_ v: UInt16) { var x = v.littleEndian; d.append(Data(bytes: &x, count: 2)) }
        d.append("RIFF".data(using: .ascii)!)
        u32(36 + dataBytes)
        d.append("WAVE".data(using: .ascii)!)
        d.append("fmt ".data(using: .ascii)!)
        u32(16)
        u16(1)                 // PCM
        u16(1)                 // mono
        u32(sampleRate)
        u32(sampleRate * 2)    // byte rate
        u16(2)                 // block align
        u16(16)                // bits per sample
        d.append("data".data(using: .ascii)!)
        u32(dataBytes)
        return d
    }

    /// Reads a 16 kHz mono 16-bit WAV written by this class back into floats.
    static func readSamples(url: URL) throws -> [Float] {
        let data = try Data(contentsOf: url)
        guard data.count > 44 else { return [] }
        let body = data.subdata(in: 44..<data.count)
        let count = body.count / 2
        var out = [Float](repeating: 0, count: count)
        body.withUnsafeBytes { raw in
            let p = raw.bindMemory(to: Int16.self)
            for i in 0..<count { out[i] = Float(Int16(littleEndian: p[i])) / 32768 }
        }
        return out
    }
}
