#if os(macOS) || TACET_IOS_TINYASR
import CryptoKit
import Foundation
import TinyASR
import zlib

enum TinyASRLanguageError: LocalizedError {
    case unsupported(String)
    case missingPack(String)
    case uncertain

    var fallbackLanguage: String? {
        switch self {
        case .unsupported(let code), .missingPack(let code): return code
        case .uncertain: return nil
        }
    }

    var errorDescription: String? {
        switch self {
        case .missingPack:
            String(localized: "Download the TinyASR language pack in Plan and usage.")
        case .unsupported, .uncertain:
            #if os(iOS)
            String(localized: "TinyASR could not determine a supported language. Choose the dictation language in Plan and usage.")
            #else
            String(localized: "TinyASR could not determine a supported language. Choose the dictation language in Settings.")
            #endif
        }
    }
}

actor TinyASRRecognizer: SpeechRecognizer {
    static let shared = TinyASRRecognizer()
    static let languageKey = "solo.tinyASRLanguage"
    static let automaticLanguage = "auto"
    static let languages = packs.flatMap(\.languages)

    nonisolated let id = EngineID.tinyASR
    nonisolated let displayName = "TinyASR"
    private var model: (pack: String, handle: OpaquePointer)?
    private var detector: OpaquePointer?
    private var installing = false

    private struct Asset: Sendable {
        let name: String
        let sha256: String
        let bytes: Int
        let downloadBytes: Int

        var compressedName: String { name + ".gz" }
    }

    private struct Word: Decodable {
        let text: String
        let join: Bool?
    }

    private struct Pack: Sendable {
        let languages: [String]
        let asset: Asset
    }

    private static let repository = "https://huggingface.co/TelegramMessenger/TinyASR/resolve/fd84d0d9d53869464859e521b7e783ddae89f056/models/"
    private static let packs = [
        Pack(languages: ["uk", "en", "ru"], asset: Asset(name: "en-ru-uk.tzf",
                sha256: "5215d4e6c90b9c119f1267862d83833ba5b6ea9c28c5df4ebefe4265e26f2f53",
                bytes: 38_257_705, downloadBytes: 33_400_935)),
        Pack(languages: ["de", "fr"], asset: Asset(name: "fr-de.tzf",
                sha256: "bad824503ae2250abab9004e36e863746e540209e01200a2294314e185a6b226",
                bytes: 37_013_290, downloadBytes: 32_274_593)),
        Pack(languages: ["es", "it", "pt"], asset: Asset(name: "en-es-it-pt.tzf",
                sha256: "7f2dcfcf16abd076769291aff538afa48ae08697c1ec69b90c7b9896f28b2e20",
                bytes: 36_923_569, downloadBytes: 32_201_841)),
        Pack(languages: ["pl", "cs"], asset: Asset(name: "pl-cs-sk.tzf",
                sha256: "66ecf9a7b787e9dc77e8b1eb56357e38f309101ea8c531825b34961f8da891fd",
                bytes: 39_697_123, downloadBytes: 31_813_763)),
        Pack(languages: ["tr"], asset: Asset(name: "tr-az.tzf",
                sha256: "8c24de3262e4615cb0734a32be7ebf9e48eaddf60d9a9bfd4f95d16bb0691a78",
                bytes: 37_020_527, downloadBytes: 31_313_496)),
        Pack(languages: ["hi"], asset: Asset(name: "hi-mr-ur.tzf",
                sha256: "e3e961db0dfb0fc7508b70015280a1e7aae97d5a458840ca08b7d475e59a94ed",
                bytes: 42_916_681, downloadBytes: 31_845_582)),
        Pack(languages: ["zh"], asset: Asset(name: "zh.tzf",
                sha256: "533cd1ccf30fc6f4e0308dfa81f80f0323bacc51a927c1850a24e7a8e176bb59",
                bytes: 49_852_403, downloadBytes: 37_248_428)),
        Pack(languages: ["nl", "sv"], asset: Asset(name: "nl-sv-no-da-is-af.tzf",
                sha256: "f3953e13b986071c11fc333ae6d9ca973fc0a67e9364fb5203e4ac7082e8d234",
                bytes: 42_774_575, downloadBytes: 38_278_216)),
    ]

    private static let vadAsset = Asset(name: "silero_vad.onnx",
                sha256: "4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13",
                bytes: 2_204_103, downloadBytes: 1_936_861)
    private static let detectorAsset = Asset(name: "tinylid.bin",
                sha256: "40237963d6012b31ac8a62a3efe887f0a1a1a07ed6dd99bf0b3e48b739029876",
                bytes: 4_443_098, downloadBytes: 3_877_996)

    private static func pack(for language: String) -> Pack? {
        packs.first { $0.languages.contains(language) }
    }

    /// The product language uses simplified written Chinese.
    /// Для китайської мови Tacet використовує спрощене письмо.
    nonisolated static func nativeLanguage(_ language: String) -> String {
        language == "zh" ? "zh-Hans" : language
    }

    private nonisolated static var directory: URL {
        AppPaths.supportDirectory.appendingPathComponent("TinyASR-v10", isDirectory: true)
    }

    nonisolated static var selectedLanguage: String? {
        UserDefaults.standard.string(forKey: languageKey).flatMap {
            isSelectableLanguage($0) ? $0 : nil
        }
    }

    nonisolated static func isSelectableLanguage(_ language: String) -> Bool {
        language == automaticLanguage || languages.contains(language)
    }

    /// The explicit dictation language wins. / Явно задана мова диктування має пріоритет.
    nonisolated static func language(override: String?, selected: String?) -> String? {
        if let override { return languages.contains(override) ? override : nil }
        return selected.flatMap { isSelectableLanguage($0) ? $0 : nil }
    }

    nonisolated func isConfigured() -> Bool {
        Self.isInstalled(Self.vadAsset) && Self.packs.contains { Self.isInstalled($0.asset) }
    }

    nonisolated func isConfigured(for language: String) -> Bool {
        if language == Self.automaticLanguage {
            return isConfigured() && Self.isInstalled(Self.detectorAsset)
        }
        guard let pack = Self.pack(for: language) else { return false }
        return Self.isInstalled(Self.vadAsset) && Self.isInstalled(pack.asset)
    }

    nonisolated var hasDownloadedAssets: Bool {
        Self.isInstalled(Self.vadAsset) || Self.isInstalled(Self.detectorAsset)
            || Self.packs.contains { Self.isInstalled($0.asset) }
    }

    nonisolated func downloadBytes(for language: String) -> Int {
        Self.pendingAssets(for: language).reduce(0) { $0 + $1.downloadBytes }
    }

    private static func pendingAssets(for language: String) -> [Asset] {
        let requested: [Asset]
        if language == automaticLanguage {
            requested = [vadAsset, detectorAsset] + packs.map(\.asset)
        } else if let pack = pack(for: language) {
            requested = [vadAsset, pack.asset]
        } else {
            return []
        }
        return requested.filter { !isInstalled($0) }
    }

    private nonisolated static func isInstalled(_ asset: Asset) -> Bool {
        let url = directory.appendingPathComponent(asset.name)
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        return values?.isRegularFile == true && values?.fileSize == asset.bytes
    }

    func download(for language: String = automaticLanguage) async throws {
        let pending = Self.pendingAssets(for: language)
        guard !installing, !pending.isEmpty else { return }
        installing = true
        defer { installing = false }

        let files = FileManager.default
        let directory = Self.directory
        let staging = directory.deletingLastPathComponent().appendingPathComponent(UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: staging) }
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        #if os(iOS)
        var modelFolder = directory
        var attributes = URLResourceValues()
        attributes.isExcludedFromBackup = true
        try modelFolder.setResourceValues(attributes)
        var stagingFolder = staging
        try stagingFolder.setResourceValues(attributes)
        #endif

        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }

        let vad = directory.appendingPathComponent(Self.vadAsset.name)
        for asset in pending {
            try await Self.fetch(asset, to: staging, session: session)
            let file = staging.appendingPathComponent(asset.name)
            if let pack = Self.packs.first(where: { $0.asset.name == asset.name }) {
                unloadModel()
                try Self.validate(pack, weightsAt: file, vadAt: vad)
            } else if asset.name == Self.detectorAsset.name {
                tinylid_free(try Self.loadDetector(from: file, vadAt: vad))
            }
            try Task.checkCancellation()
            try Self.install(file, at: directory.appendingPathComponent(asset.name))
        }
    }

    private static func fetch(_ asset: Asset, to directory: URL, session: URLSession) async throws {
        let url = URL(string: repository + asset.compressedName)!
        let (temporary, response) = try await session.download(from: url)
        defer { try? FileManager.default.removeItem(at: temporary) }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        try Task.checkCancellation()
        let data = try Data(contentsOf: temporary, options: .mappedIfSafe)
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard data.count == asset.downloadBytes, digest == asset.sha256 else { throw invalidPackage }
        try unpack(temporary, to: directory.appendingPathComponent(asset.name), size: asset.bytes)
    }

    /// Publish only validated assets. / Встановлюємо лише перевірені файли.
    private static func install(_ source: URL, at destination: URL) throws {
        let files = FileManager.default
        if files.fileExists(atPath: destination.path) {
            _ = try files.replaceItemAt(destination, withItemAt: source)
        } else {
            try files.moveItem(at: source, to: destination)
        }
    }

    func remove() throws {
        guard !installing else { return }
        unload()
        if FileManager.default.fileExists(atPath: Self.directory.path) {
            try FileManager.default.removeItem(at: Self.directory)
        }
    }

    func unload() {
        unloadModel()
        if let detector { tinylid_free(detector) }
        detector = nil
    }

    private func unloadModel() {
        if let model { tinyasr_free(model.handle) }
        model = nil
    }

    func transcribe(_ clip: AudioClip, language: String?) async throws -> Transcript {
        guard let language, Self.isSelectableLanguage(language) else {
            throw RecognitionError.notConfigured(displayName)
        }
        try Task.checkCancellation()
        let started = Date()
        let spokenLanguage = language == Self.automaticLanguage ? try detectLanguage(clip.samples) : language
        try Task.checkCancellation()
        guard let pack = Self.pack(for: spokenLanguage), isConfigured(for: spokenLanguage) else {
            throw TinyASRLanguageError.missingPack(spokenLanguage)
        }
        let model: OpaquePointer
        if let loaded = self.model, loaded.pack == pack.asset.name {
            model = loaded.handle
        } else {
            unloadModel()
            let directory = Self.directory
            model = try Self.load(weightsAt: directory.appendingPathComponent(pack.asset.name),
                                  vadAt: directory.appendingPathComponent(Self.vadAsset.name))
            tinyasr_set_threads(model, 2)
            self.model = (pack.asset.name, model)
        }

        guard let file = tinyasr_file_new(model, Self.nativeLanguage(spokenLanguage), 4, nil, 0) else {
            throw Self.invalidPackage
        }
        defer { tinyasr_file_free(file) }

        var text = ""
        let decoder = JSONDecoder()
        func drain() throws {
            while let result = tinyasr_file_next(file) {
                try Task.checkCancellation()
                let words = try decoder.decode([Word].self, from: Data(String(cString: result).utf8))
                for word in words {
                    if !text.isEmpty && word.join != true { text += " " }
                    text += word.text
                }
            }
        }

        try clip.samples.withUnsafeBufferPointer { samples in
            let chunkSize = Int(AudioClip.sampleRate)
            for offset in stride(from: 0, to: samples.count, by: chunkSize) {
                try Task.checkCancellation()
                tinyasr_file_push(file, samples.baseAddress?.advanced(by: offset), min(chunkSize, samples.count - offset))
                try drain()
            }
        }
        try Task.checkCancellation()
        tinyasr_file_finish(file)
        try drain()

        let result = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !result.isEmpty else { throw RecognitionError.noSpeech }
        return Transcript(text: result, language: spokenLanguage, engine: id, score: 0,
                          latency: Date().timeIntervalSince(started))
    }

    func detectLanguage(_ samples: [Float]) throws -> String {
        try Task.checkCancellation()
        guard !samples.isEmpty else { throw RecognitionError.noSpeech }
        let lid: OpaquePointer
        if let detector {
            lid = detector
        } else {
            let path = Self.directory
            lid = try Self.loadDetector(from: path.appendingPathComponent(Self.detectorAsset.name),
                                       vadAt: path.appendingPathComponent(Self.vadAsset.name))
            tinylid_set_threads(lid, 2)
            detector = lid
        }

        // Consider all languages so speech outside the pack can be rejected.
        // Розглядаємо всі мови, щоб відхилити мовлення поза межами пакета.
        var code = [CChar](repeating: 0, count: 32)
        var probability: Float = 0
        let status = samples.withUnsafeBufferPointer {
            tinylid_detect(lid, $0.baseAddress, $0.count, nil, &code, code.count, &probability)
        }
        if status == 0 { throw RecognitionError.noSpeech }
        let language = code.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
        guard status == 1 else { throw TinyASRLanguageError.uncertain }
        return try Self.acceptLanguage(language, probability: probability)
    }

    nonisolated static func acceptLanguage(_ language: String, probability: Float) throws -> String {
        guard probability.isFinite, probability >= 0.6 else { throw TinyASRLanguageError.uncertain }
        guard languages.contains(language) else { throw TinyASRLanguageError.unsupported(language) }
        return language
    }

    private static func loadDetector(from url: URL, vadAt vadURL: URL) throws -> OpaquePointer {
        let weights = try Data(contentsOf: url, options: .mappedIfSafe)
        let vad = try Data(contentsOf: vadURL, options: .mappedIfSafe)
        let detector = weights.withUnsafeBytes { tinylid_load($0.bindMemory(to: UInt8.self).baseAddress, $0.count) }
        guard let detector else { throw invalidPackage }
        guard vad.withUnsafeBytes({ tinylid_set_vad(detector, $0.bindMemory(to: UInt8.self).baseAddress, $0.count) }) == 0 else {
            tinylid_free(detector)
            throw invalidPackage
        }
        return detector
    }

    private static func validate(_ pack: Pack, weightsAt weights: URL, vadAt vad: URL) throws {
        let model = try load(weightsAt: weights, vadAt: vad)
        defer { tinyasr_free(model) }
        let available = (0..<tinyasr_lang_count(model)).compactMap { index in
            tinyasr_lang(model, index).map { String(cString: $0) }
        }
        guard pack.languages.map(nativeLanguage).allSatisfy(available.contains) else { throw invalidPackage }
    }

    private static func load(weightsAt weights: URL, vadAt vad: URL) throws -> OpaquePointer {
        guard tinyasr_version() == 10,
              let model = tinyasr_load_file(weights.path, vad.path, nil, 0) else { throw invalidPackage }
        return model
    }

    private static var invalidPackage: RecognitionError {
        .failed(String(localized: "The TinyASR package is damaged. Download it again."))
    }

    private static func unpack(_ source: URL, to destination: URL, size: Int) throws {
        guard let compressed = gzopen(source.path, "rb") else { throw invalidPackage }
        defer { gzclose(compressed) }
        guard FileManager.default.createFile(atPath: destination.path, contents: nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let output = try FileHandle(forWritingTo: destination)
        defer { try? output.close() }

        var written = 0
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            try Task.checkCancellation()
            let count = buffer.withUnsafeMutableBytes { gzread(compressed, $0.baseAddress, UInt32($0.count)) }
            guard count >= 0, written + Int(count) <= size else { throw invalidPackage }
            if count == 0 { break }
            try output.write(contentsOf: Data(buffer.prefix(Int(count))))
            written += Int(count)
        }
        guard written == size else { throw invalidPackage }
        try output.synchronize()
    }
}
#endif
