import AVFoundation
import SwiftUI

/// Dictations that could not be inserted: the keyboard went away, the phone was locked, the network or
/// the service failed. The recording stays on this iPhone until it becomes text or is deleted.
/// Диктування, які не вдалося вставити: клавіатура зникла, телефон заблокувався, підвела мережа чи
/// сервіс. Запис лишається на цьому iPhone, доки не стане текстом або його не видалять.
@MainActor
final class MobileSavedDictations: ObservableObject {
    static let shared = MobileSavedDictations()
    static let maximumCount = 20
    static let maximumAge: TimeInterval = 7 * 86_400

    struct Item: Codable, Identifiable, Equatable {
        var id = UUID()
        var date = Date()
        var duration: TimeInterval = 0
        var language: String?
        /// nil while there is only a recording. / nil, доки є лише запис.
        var text: String?
    }

    @Published private(set) var items: [Item] = []
    @Published private(set) var working: Set<UUID> = []
    @Published private(set) var failure: String?

    private let directory: URL
    private var index: URL { directory.appendingPathComponent("index.json") }

    init(directory: URL = AppPaths.supportDirectory.appendingPathComponent("Saved", isDirectory: true)) {
        self.directory = directory
        items = (try? JSONDecoder().decode([Item].self, from: Data(contentsOf: index))) ?? []
        reconcileAudio()
        prune()
    }

    func audioURL(_ item: Item) -> URL { directory.appendingPathComponent(item.id.uuidString + ".wav") }

    /// Takes over the clip's file. / Забирає файл запису собі.
    @discardableResult
    func keep(_ clip: AudioClip, language: String?) -> Item? {
        let item = Item(duration: clip.duration, language: language)
        do {
            try prepareDirectory()
            try FileManager.default.moveItem(at: clip.url, to: audioURL(item))
        } catch {
            return nil
        }
        items.insert(item, at: 0)
        prune()
        return item
    }

    /// false means the text is only in memory: the caller must not discard the recording.
    /// false означає, що текст лише в пам'яті: запис викидати не можна.
    @discardableResult
    func keep(text: String, language: String? = nil) -> Bool {
        guard !text.isEmpty else { return false }
        items.insert(Item(language: language, text: text), at: 0)
        return prune()
    }

    func delete(_ item: Item) {
        try? FileManager.default.removeItem(at: audioURL(item))
        items.removeAll { $0.id == item.id }
        try? save()
    }

    func transcribe(_ item: Item) async {
        guard item.text == nil, MobileConsent.isGiven, working.insert(item.id).inserted else { return }
        defer { working.remove(item.id) }
        failure = nil
        let url = audioURL(item)
        do {
            let clip = try await Task.detached(priority: .userInitiated) { try AudioClip.load(url: url) }.value
            let transcript = try await MobileRecognition.transcribe(clip, languageHint: item.language,
                                                                    spokenLanguage: item.language)
            let text = transcript.local == nil ? await MobileTextOutput().prepare(transcript, target: nil).text : transcript.text
            try finish(item.id, text: text)
        } catch {
            failure = error.localizedDescription
        }
    }

    /// The recording goes only after its text is on disk.
    /// Запис зникає лише після того, як його текст збережено на диску.
    func finish(_ id: UUID, text: String) throws {
        guard !text.isEmpty, let position = items.firstIndex(where: { $0.id == id }) else { return }
        items[position].text = text
        try save()
        try? FileManager.default.removeItem(at: audioURL(items[position]))
    }

    /// Repairs what a crash between two file operations leaves behind: a recording the index never
    /// learned about comes back, and audio whose text is already stored goes.
    /// Виправляє сліди збою між двома файловими операціями: запис, якого немає в списку, повертається,
    /// а аудіо, текст якого вже збережено, видаляється.
    private func reconcileAudio() {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for url in files where url.pathExtension == "wav" {
            guard let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent) else { continue }
            if let item = items.first(where: { $0.id == id }) {
                if item.text != nil { try? FileManager.default.removeItem(at: url) }
                continue
            }
            let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()
            let duration = (try? AVAudioFile(forReading: url)).map { Double($0.length) / $0.fileFormat.sampleRate } ?? 0
            items.append(Item(id: id, date: date, duration: duration))
        }
        items.sort { $0.date > $1.date }
    }

    func transcribePending() async {
        for item in items where item.text == nil { await transcribe(item) }
    }

    @discardableResult
    private func prune() -> Bool {
        let cutoff = Date().addingTimeInterval(-Self.maximumAge)
        for item in items.enumerated().filter({ $0.offset >= Self.maximumCount || $0.element.date < cutoff }).map(\.element) {
            try? FileManager.default.removeItem(at: audioURL(item))
            items.removeAll { $0.id == item.id }
        }
        return (try? save()) != nil
    }

    private func prepareDirectory() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
    }

    private func save() throws {
        guard !items.isEmpty || FileManager.default.fileExists(atPath: index.path) else { return }
        try prepareDirectory()
        try JSONEncoder().encode(items).write(to: index, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}

struct MobileSavedDictationsSection: View {
    @ObservedObject var saved = MobileSavedDictations.shared
    var canTranscribe: Bool

    var body: some View {
        if !saved.items.isEmpty {
            Section {
                ForEach(saved.items) { item in
                    VStack(alignment: .leading, spacing: 8) {
                        if let text = item.text {
                            Text(text).lineLimit(6).textSelection(.enabled)
                        } else {
                            Label("Not transcribed yet", systemImage: "waveform")
                        }
                        Text(item.date, format: .dateTime.day().month().hour().minute())
                            .font(.footnote).foregroundStyle(.secondary)
                        HStack(spacing: 20) {
                            if let text = item.text {
                                Button("Copy") { UIPasteboard.general.string = text }
                            } else if saved.working.contains(item.id) {
                                ProgressView()
                            } else {
                                Button("Transcribe") { Task { await saved.transcribe(item) } }
                                    .disabled(!canTranscribe)
                            }
                            Spacer()
                            Button("Delete", role: .destructive) { saved.delete(item) }
                        }
                        .buttonStyle(.borderless)
                    }
                    .padding(.vertical, 2)
                }
                if let failure = saved.failure {
                    Text(failure).font(.footnote).foregroundStyle(.red)
                }
            } header: {
                Text("Saved dictations")
            } footer: {
                Text("Dictations that could not be inserted stay on this iPhone for 7 days or until you delete them.")
            }
        }
    }
}
