import Foundation

/// A transcript entry as persisted to transcript.jsonl (one JSON object per line).
struct TranscriptEntry: Codable, Sendable {
    var channel: Channel
    var speaker: String          // resolved display label
    var start: Double
    var end: Double
    var text: String
    var confidence: Float
    var createdAt: Date
    /// Word-level timings (absolute session seconds), used to split an entry
    /// when diarization finds a speaker change inside it.
    var words: [WordStamp]?
}

struct WordStamp: Codable, Sendable {
    var word: String
    var start: Double
    var end: Double
}

struct SessionMeta: Codable {
    enum Status: String, Codable { case recording, finalizing, complete }
    var id: String
    var title: String
    var startedAt: Date
    var endedAt: Date?
    var status: Status
    var myName: String
    var otherName: String
    var language: String
    var micWav: String?
    var systemWav: String?
    var appVersion: String
    /// Custom display names entered for remote speakers, keyed by base label ("Speaker 1", …).
    /// Optional for backward compatibility with sessions written before this existed.
    var speakerNames: [String: String]?
    /// Names the user gave the current remote speaker during the call, with the stretch of the
    /// call they cover. Matched to diarization clusters when the recording is finalized.
    var speakerTags: [SpeakerTag]?
    /// Stretches in which the microphone was muted (session seconds; end nil while still muted).
    var muteIntervals: [TimeSpan]?
}

struct TimeSpan: Codable, Sendable, Equatable {
    var start: Double
    var end: Double?
}

/// "From `start` on, the remote speaker is `name`" – entered in the floating pill while recording.
/// `end` is nil while the tag is still active. Times are session seconds (system-audio timeline).
struct SpeakerTag: Codable, Sendable, Equatable {
    var name: String
    var start: Double
    var end: Double?
}

/// Owns one recording session folder:
///   session.json      – metadata + status (recording / complete)
///   transcript.jsonl  – append-only, fsync'ed per entry (crash safe)
///   transcript.md     – re-rendered after every entry
///   mic.wav / system.wav – raw 16 kHz audio (deleted later if "keep audio" is off)
final class SessionStore {
    let directory: URL
    private(set) var meta: SessionMeta
    private(set) var entries: [TranscriptEntry] = []
    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }()
    private let lock = NSLock()

    static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH-mm"
        return f
    }()

    /// Creates a new session folder inside `root`.
    init(root: URL, myName: String, otherName: String, language: String) throws {
        let start = Date()
        let folderName = SessionStore.dateFormatter.string(from: start)
        var dir = root.appendingPathComponent(folderName, isDirectory: true)
        var suffix = 2
        while FileManager.default.fileExists(atPath: dir.path) {
            dir = root.appendingPathComponent("\(folderName) (\(suffix))", isDirectory: true)
            suffix += 1
        }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        directory = dir
        meta = SessionMeta(id: UUID().uuidString, title: "", startedAt: start, endedAt: nil, status: .recording,
                           myName: myName, otherName: otherName, language: language,
                           micWav: nil, systemWav: nil,
                           appVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev")
        let jsonl = dir.appendingPathComponent("transcript.jsonl")
        FileManager.default.createFile(atPath: jsonl.path, contents: nil)
        try writeMeta()
    }

    /// Re-opens an existing session folder (recovery).
    init(existing directory: URL) throws {
        self.directory = directory
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        meta = try decoder.decode(SessionMeta.self, from: Data(contentsOf: directory.appendingPathComponent("session.json")))
        let jsonl = directory.appendingPathComponent("transcript.jsonl")
        if !FileManager.default.fileExists(atPath: jsonl.path) {
            FileManager.default.createFile(atPath: jsonl.path, contents: nil)
        }
        let text = (try? String(contentsOf: jsonl, encoding: .utf8)) ?? ""
        entries = text.split(separator: "\n").compactMap { line in
            try? decoder.decode(TranscriptEntry.self, from: Data(line.utf8))
        }
    }

    var micWavURL: URL { directory.appendingPathComponent("mic.wav") }
    var systemWavURL: URL { directory.appendingPathComponent("system.wav") }

    func registerAudioFiles(mic: Bool, system: Bool) {
        meta.micWav = mic ? "mic.wav" : nil
        meta.systemWav = system ? "system.wav" : nil
        try? writeMeta()
    }

    /// Appends an entry, fsyncs the JSONL file and re-renders the Markdown.
    func append(_ entry: TranscriptEntry) {
        lock.lock(); defer { lock.unlock() }
        entries.append(entry)
        if let data = try? encoder.encode(entry) {
            appendLineLocked(data + Data("\n".utf8))
        }
        renderMarkdownLocked()
    }

    /// Replaces every entry (after diarization relabelling) and rewrites files.
    func replaceEntries(_ newEntries: [TranscriptEntry]) {
        lock.lock(); defer { lock.unlock() }
        entries = newEntries.sorted { $0.start < $1.start }
        var blob = Data()
        for e in entries {
            if let d = try? encoder.encode(e) { blob.append(d); blob.append(Data("\n".utf8)) }
        }
        let jsonl = directory.appendingPathComponent("transcript.jsonl")
        try? blob.write(to: jsonl, options: .atomic)
        renderMarkdownLocked()
    }

    /// Opens the JSONL file per entry instead of holding a handle: a cloud File Provider
    /// (OneDrive) swaps in its own copy of a file after uploading it, and a held handle would
    /// then write into the replaced file.
    private func appendLineLocked(_ data: Data) {
        let jsonl = directory.appendingPathComponent("transcript.jsonl")
        if !FileManager.default.fileExists(atPath: jsonl.path) {
            FileManager.default.createFile(atPath: jsonl.path, contents: nil)
        }
        do {
            let handle = try FileHandle(forWritingTo: jsonl)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: data)
            try handle.synchronize()
        } catch {
            AppLog.write("SessionStore: appending to transcript.jsonl failed: \(error)")
        }
    }

    func setTitle(_ title: String) {
        meta.title = title
        try? writeMeta()
        lock.lock(); renderMarkdownLocked(); lock.unlock()
    }

    /// Stores the custom speaker names for this recording and re-renders the Markdown so the
    /// saved transcript shows them. Keys are base labels ("Speaker 1", …); blank values are dropped.
    func setSpeakerNames(_ names: [String: String]) {
        let cleaned = names.filter { !$0.value.trimmingCharacters(in: .whitespaces).isEmpty }
        meta.speakerNames = cleaned.isEmpty ? nil : cleaned
        try? writeMeta()
        lock.lock(); renderMarkdownLocked(); lock.unlock()
    }

    /// For imported audio: the recording "ends" when its audio does, not when it was imported.
    func setDuration(_ seconds: Double) {
        meta.endedAt = meta.startedAt.addingTimeInterval(seconds)
        try? writeMeta()
    }

    /// Reads a session's metadata without opening the session.
    static func readMeta(in directory: URL) -> SessionMeta? {
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: directory.appendingPathComponent("session.json")) else { return nil }
        return try? decoder.decode(SessionMeta.self, from: data)
    }

    /// Changes a session's metadata in place (sessions that are not open, e.g. audio cleanup).
    static func updateMeta(in directory: URL, _ change: (inout SessionMeta) -> Void) {
        guard var meta = readMeta(in: directory) else { return }
        change(&meta)
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        try? encoder.encode(meta).write(to: directory.appendingPathComponent("session.json"), options: .atomic)
    }

    func setMuteIntervals(_ spans: [TimeSpan]) {
        meta.muteIntervals = spans.isEmpty ? nil : spans
        try? writeMeta()
        lock.lock(); renderMarkdownLocked(); lock.unlock()
    }

    /// Notes that the audio files were deleted (retention), so the session no longer offers them.
    func forgetAudioFiles() {
        meta.micWav = nil
        meta.systemWav = nil
        try? writeMeta()
    }

    func setSpeakerTags(_ tags: [SpeakerTag]) {
        meta.speakerTags = tags.isEmpty ? nil : tags
        try? writeMeta()
    }

    func markFinalizing() {
        meta.status = .finalizing
        try? writeMeta()
    }

    func markComplete() {
        meta.status = .complete
        meta.endedAt = meta.endedAt ?? Date()
        try? writeMeta()
        lock.lock(); renderMarkdownLocked(); lock.unlock()
    }

    /// Nothing to release: the JSONL file is opened per entry. Kept for the callers' symmetry.
    func close() {}

    /// Latest transcribed timestamp per channel – used by recovery to know where to resume.
    func lastEnd(for channel: Channel) -> Double {
        entries.filter { $0.channel == channel }.map(\.end).max() ?? 0
    }

    // MARK: - Files

    private func writeMeta() throws {
        let data = try encoder.encode(meta)
        try data.write(to: directory.appendingPathComponent("session.json"), options: .atomic)
    }

    private func renderMarkdownLocked() {
        let md = TranscriptExporter.markdown(meta: meta, entries: entries.sorted { $0.start < $1.start })
        try? md.data(using: .utf8)?.write(to: directory.appendingPathComponent("transcript.md"), options: .atomic)
    }

    func exportExtras(json: Bool, srt: Bool) {
        let sorted = entries.sorted { $0.start < $1.start }
        if json {
            let payload = TranscriptExporter.JSONDocument(session: meta, entries: sorted)
            let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601; enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            try? enc.encode(payload).write(to: directory.appendingPathComponent("transcript.json"), options: .atomic)
        }
        if srt {
            try? TranscriptExporter.srt(entries: sorted, names: meta.speakerNames).data(using: .utf8)?
                .write(to: directory.appendingPathComponent("transcript.srt"), options: .atomic)
        }
    }

    /// Renames the folder to include the title (called at the very end).
    func renameFolderIfNeeded() -> URL {
        let title = meta.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return directory }
        let safe = title.components(separatedBy: CharacterSet(charactersIn: "/:\\?*|\"<>")).joined(separator: "-")
        let base = SessionStore.dateFormatter.string(from: meta.startedAt)
        let target = directory.deletingLastPathComponent().appendingPathComponent("\(base) \(safe)", isDirectory: true)
        guard target != directory, !FileManager.default.fileExists(atPath: target.path) else { return directory }
        do {
            try FileManager.default.moveItem(at: directory, to: target)
            return target
        } catch {
            return directory
        }
    }
}
