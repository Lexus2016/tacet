import Foundation

actor KeyboardPinyinLexicon {
    private var dictionary: KeyboardPinyinDictionary?
    private var settings = KeyboardDictionarySettings()
    private var learned: KeyboardLearnedVocabulary?

    func prepare() async {
        settings = (try? DictationBridge.keyboardDictionarySettings()) ?? settings
        learned = await KeyboardLearningStore.shared.load(.chinesePinyin, settings: settings, refresh: true)
        guard dictionary == nil else { return }
        let url = KeyboardLayout.chinesePinyin.resourceURL("pinyin-zh", withExtension: "txt")
        let contents = url.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        dictionary = KeyboardPinyinDictionary(contents: contents)
    }

    func candidates(for pinyin: String) async -> [String] {
        guard !Task.isCancelled else { return [] }
        if dictionary == nil { await prepare() }
        let manual = settings.entries.filter { $0.layout == .chinesePinyin && $0.key == pinyin }.map(\.output)
        let original = dictionary?.candidates(for: pinyin) ?? []
        let ordered: [String]
        if settings.learningEnabled, let words = learned?.words, !words.isEmpty {
            ordered = original.enumerated().sorted {
                let a = words[KeyboardWord.completionKey($0.element)]?.count ?? 0
                let b = words[KeyboardWord.completionKey($1.element)]?.count ?? 0
                return a == b ? $0.offset < $1.offset : a > b
            }.map(\.element)
        } else {
            ordered = original
        }
        var seen = Set<String>()
        return Array((manual + ordered).filter { seen.insert($0).inserted }.prefix(16))
    }

    func recordChoice(_ text: String) async {
        learned = await KeyboardLearningStore.shared.record(text, after: nil, layout: .chinesePinyin, settings: settings)
    }

    func release() { dictionary = nil; learned = nil }
}
