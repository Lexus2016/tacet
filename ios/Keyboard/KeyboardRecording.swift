import Foundation

/// One dictation of the keyboard, written to disk while it is spoken. The files go only after the text is
/// stored, so a keyboard that was closed, killed or offline loses nothing (owner, 2026-12-31: a long dictation
/// was gone). Long ones are cut into parts at a pause: each part is recognised while the next is spoken.
/// Одне диктування клавіатури, яке пишеться на диск, доки його промовляють. Файли зникають лише після
/// збереження тексту, тож закрита, вбита чи офлайнова клавіатура нічого не губить. Довгі діляться на частини
/// в паузі: кожна розпізнається, доки промовляють наступну.
@MainActor
final class KeyboardRecording {
    static let bytesPerSecond = Int(WebAudioCapture.sampleRate) * 2
    private static let flushBytes = bytesPerSecond * 5
    private static let partSeconds = (quiet: 80, longest: 108)
    static let keptFor: TimeInterval = 7 * 86_400

    let id: UUID
    let layout: KeyboardLayout
    private(set) var parts: [URL] = []
    private var handle: FileHandle?
    private var buffer = Data()
    private var partBytes = 0
    private(set) var bytes = 0
    private var loudness: Float = 0

    init(layout: KeyboardLayout) {
        id = UUID()
        self.layout = layout
    }

    private init(id: UUID, layout: KeyboardLayout, parts: [URL]) {
        self.id = id
        self.layout = layout
        self.parts = parts
    }

    var seconds: Double { Double(bytes) / Double(Self.bytesPerSecond) }

    static var directory: URL {
        URL.applicationSupportDirectory.appendingPathComponent("Dictations", isDirectory: true)
    }

    /// Returns the part that has just been completed, if the sound was cut here.
    /// Повертає щойно завершену частину, якщо звук тут поділено.
    func append(_ data: Data, loudness level: Float) -> URL? {
        loudness = loudness == 0 ? level : loudness * 0.98 + level * 0.02
        buffer.append(data)
        bytes += data.count
        partBytes += data.count
        if buffer.count >= Self.flushBytes { flush() }
        let length = partBytes / Self.bytesPerSecond
        guard length >= Self.partSeconds.longest || (length >= Self.partSeconds.quiet && level < loudness * 0.3) else { return nil }
        let done = parts.count
        closePart()
        return parts.indices.contains(done - 1) ? parts[done - 1] : parts.last
    }

    private func flush() {
        guard !buffer.isEmpty else { return }
        if handle == nil {
            let url = Self.directory.appendingPathComponent("\(id.uuidString)_\(parts.count)_\(layout.rawValue).wav")
            try? FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)
            // Sizes of zero in the header: an unfinished file is repaired by WavRepair before it is read.
            // Нульові розміри в заголовку: незавершений файл перед читанням лагодить WavRepair.
            guard FileManager.default.createFile(atPath: url.path, contents: KeyboardVoice.wav(Data()),
                                                 attributes: [.protectionKey: FileProtectionType.completeUnlessOpen]),
                  let opened = try? FileHandle(forWritingTo: url) else { return }
            _ = try? opened.seekToEnd()
            handle = opened
            parts.append(url)
        }
        if (try? handle?.write(contentsOf: buffer)) != nil { buffer.removeAll(keepingCapacity: true) }
    }

    private func closePart() {
        flush()
        try? handle?.close()
        handle = nil
        partBytes = 0
        if let url = parts.last { WavRepair.repairIfNeeded(url: url) }
    }

    func close() { closePart() }

    func delete() {
        try? handle?.close()
        handle = nil
        for url in parts { try? FileManager.default.removeItem(at: url) }
        parts.removeAll()
    }

    private static let refusalsKey = "keyboard.recording-refusals"
    private static let maximumRefusals = 3

    func noteRefusal() {
        var all = UserDefaults.standard.dictionary(forKey: Self.refusalsKey) as? [String: Int] ?? [:]
        all[id.uuidString, default: 0] += 1
        UserDefaults.standard.set(all.count > 50 ? [id.uuidString: 1] : all, forKey: Self.refusalsKey)
    }

    private static func modified(_ url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()
    }

    /// Needs no sign-in, unlike recovering. / На відміну від відновлення, не потребує входу в обліковий запис.
    static func purgeExpired() {
        for url in (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        where Date().timeIntervalSince(modified(url)) >= keptFor { try? FileManager.default.removeItem(at: url) }
    }

    /// Recordings left by an earlier keyboard. / Записи, що лишилися від попередньої клавіатури.
    static func leftovers(except active: Set<UUID>) -> [KeyboardRecording] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        var groups: [UUID: (layout: KeyboardLayout, parts: [(Int, URL)])] = [:]
        for url in files {
            let names = url.deletingPathExtension().lastPathComponent.split(separator: "_").map(String.init)
            let date = modified(url)
            guard names.count == 3, let id = UUID(uuidString: names[0]), let number = Int(names[1]),
                  let layout = KeyboardLayout(rawValue: names[2]), Date().timeIntervalSince(date) < keptFor else {
                try? FileManager.default.removeItem(at: url)
                continue
            }
            if active.contains(id) { continue }
            groups[id, default: (layout, [])].parts.append((number, url))
        }
        let refusals = UserDefaults.standard.dictionary(forKey: refusalsKey) as? [String: Int] ?? [:]
        return groups.filter { refusals[$0.key.uuidString] ?? 0 < maximumRefusals }.map { id, group in
            let parts = group.parts.sorted { $0.0 < $1.0 }.map(\.1)
            for url in parts {
                // Repairing must not restart the week. / Лагодження не має починати тиждень спочатку.
                let date = modified(url)
                if WavRepair.repairIfNeeded(url: url) {
                    try? FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
                }
            }
            return KeyboardRecording(id: id, layout: group.layout, parts: parts)
        }
    }
}
