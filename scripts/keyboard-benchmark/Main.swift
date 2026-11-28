import Foundation
import Darwin

struct RawSupplement: Codable { let input: String; let output: String }
struct RawManual: Codable { let input: String; let output: String }
struct Fixture: Codable {
    let supplementary: [RawSupplement]
    let manual: [RawManual]
    let words: [String: [String: KeyboardLearnedVocabulary.Word]]
    let contexts: [String: [String: [String: Int]]]
}
struct Query: Codable { let language: String; let label: String; let before: String }

// Isolated storage preserves Codable/validation costs, with no real Keychain or user data.
// Ізольоване сховище зберігає витрати кодування/перевірки без доступу до справжніх даних.
enum DictationBridge {
    static var settingsData = Data()
    static var learningData: [String: Data] = [:]
    static var counts: [String: Int] = [:]
    static func keyboardDictionarySettings() throws -> KeyboardDictionarySettings {
        counts["readSettings", default: 0] += 1
        return try JSONDecoder().decode(KeyboardDictionarySettings.self, from: settingsData).validated()
    }
    static func keyboardLearning(_ layout: KeyboardLayout, generation: UUID) throws -> KeyboardLearnedVocabulary {
        counts["readLearning", default: 0] += 1
        guard let data = learningData[layout.rawValue] else { return .init(generation: generation) }
        let value = try JSONDecoder().decode(KeyboardLearnedVocabulary.self, from: data)
        guard value.generation == generation else { return .init(generation: generation) }
        return value.validated()
    }
    static func setKeyboardLearning(_ value: KeyboardLearnedVocabulary, layout: KeyboardLayout) throws {
        let settings = try keyboardDictionarySettings()
        guard settings.learningEnabled, settings.generation == value.generation else { return }
        counts["writeLearning", default: 0] += 1
        learningData[layout.rawValue] = try JSONEncoder().encode(value.validated())
        let latest = try keyboardDictionarySettings()
        if latest.generation != value.generation || !latest.learningEnabled { learningData[layout.rawValue] = nil }
    }
}

func milliseconds(_ d: Duration) -> Double {
    let c = d.components; return Double(c.seconds) * 1_000 + Double(c.attoseconds) / 1e15
}
func distribution(_ values: [Double]) -> [String: Any] {
    let sorted = values.sorted()
    guard !sorted.isEmpty else { return ["count":0] }
    func p(_ quantile: Double) -> Double { sorted[min(sorted.count - 1, Int(Double(sorted.count - 1) * quantile))] }
    return ["count":sorted.count,"p50_ms":p(0.5),"p95_ms":p(0.95),"p99_ms":p(0.99),"max_ms":sorted.last!]
}

@main struct Bench {
    static func main() async throws {
        let args = CommandLine.arguments
        let mode = args.count > 1 ? args[1] : "all"
        let iterations = args.count > 2 ? Int(args[2])! : 20
        let fixture = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: URL(fileURLWithPath:ProcessInfo.processInfo.environment["KEYBOARD_BENCHMARK_FIXTURE"]!)))
        let queries = try JSONDecoder().decode([Query].self, from: Data(contentsOf: URL(fileURLWithPath:ProcessInfo.processInfo.environment["KEYBOARD_BENCHMARK_QUERIES"]!)))
        let withManual = mode == "all" || mode == "manual"
        let withLearning = mode == "all" || mode == "learned"
        let withSupplementary = mode == "all" || mode == "supplementary"
        var settings = KeyboardDictionarySettings()
        if withManual {
            settings.entries = try fixture.manual.map { try KeyboardDictionaryEntry(layout:.english,input:$0.input,output:$0.output) }
        }
        DictationBridge.settingsData = try JSONEncoder().encode(settings)
        for language in ["en","uk"] {
            var value = KeyboardLearnedVocabulary(generation:settings.generation)
            if withLearning { value.words = fixture.words[language]!; value.contexts = fixture.contexts[language]! }
            DictationBridge.learningData[language] = try JSONEncoder().encode(value)
        }
        let lexicon = KeyboardCompletionLexicon()
        let clock = ContinuousClock()
        let supplementStart = clock.now
        if withSupplementary {
            await lexicon.setSupplementary(fixture.supplementary.map { .init(input:$0.input,output:$0.output) })
        }
        let supplementMs = milliseconds(supplementStart.duration(to:clock.now))
        var cold: [String: Double] = [:]
        for layout in [KeyboardLayout.english,.ukrainian] {
            let start = clock.now; await lexicon.prepare(layout)
            cold[layout.rawValue] = milliseconds(start.duration(to:clock.now))
        }
        var timings: [String:[Double]] = [:]
        var checksum = 0
        var observed: [[String: Any]] = []
        var warmStorageCalls: [String: Int] = [:]
        for layout in [KeyboardLayout.english,.ukrainian] {
            await lexicon.prepare(layout)
            let chosen = queries.filter { $0.language == layout.rawValue }
            for query in chosen {
                guard let word = KeyboardWord(before:query.before,after:"",selection:nil) else { fatalError("invalid query \(query.before)") }
                let match = await lexicon.match(for:word,layout:layout)
                observed.append(["language":query.language,"label":query.label,"before":query.before,
                    "known":match.known,"completions":match.completions,"corrections":match.corrections,
                    "predictions":match.predictions,"preferred":match.preferred])
            }
            let storageBefore = DictationBridge.counts
            for _ in 0..<iterations {
                for query in chosen {
                    let word = KeyboardWord(before:query.before,after:"",selection:nil)!
                    let start = clock.now
                    let match = await lexicon.match(for:word,layout:layout)
                    let elapsed = milliseconds(start.duration(to:clock.now))
                    timings[query.label,default:[]].append(elapsed)
                    timings["language-\(layout.rawValue)",default:[]].append(elapsed)
                    timings["all",default:[]].append(elapsed)
                    checksum += match.completions.count + match.corrections.count + match.predictions.count + match.preferred.count
                }
            }
            for (key,value) in DictationBridge.counts {
                warmStorageCalls[key,default:0] += value - storageBefore[key,default:0]
            }
        }
        var switchPrepare: [Double] = [], unpreparedFirstMatch: [Double] = []
        for _ in 0..<3 {
            for layout in [KeyboardLayout.english,.ukrainian] {
                let start = clock.now; await lexicon.prepare(layout)
                switchPrepare.append(milliseconds(start.duration(to:clock.now)))
            }
        }
        for _ in 0..<3 {
            for layout in [KeyboardLayout.english,.ukrainian] {
                let word = KeyboardWord(before:layout == .english ? "please connection" : "будь налаштування",after:"",selection:nil)!
                let start = clock.now
                let match = await lexicon.match(for:word,layout:layout)
                unpreparedFirstMatch.append(milliseconds(start.duration(to:clock.now)))
                checksum += match.completions.count
            }
        }
        await lexicon.prepare(.english)
        let recordStart = clock.now
        await lexicon.recordChoice("Learnedaaaa",after:"please",layout:.english)
        let recordMs = milliseconds(recordStart.duration(to:clock.now))
        let word = KeyboardWord(before:"please lea",after:"",selection:nil)!
        let afterChoiceStart = clock.now
        let afterChoice = await lexicon.match(for:word,layout:.english)
        let afterChoiceMs = milliseconds(afterChoiceStart.duration(to:clock.now))
        checksum += afterChoice.completions.count
        var usage = rusage(); getrusage(RUSAGE_SELF,&usage)
        let summary: [String: Any] = ["mode":mode,"query_count":queries.count,"iterations":iterations,
            "timed_queries":timings["all"]!.count,"checksum":checksum,
            "real_bundle":Bundle.main.bundleURL.path,
            "en_pack_present":KeyboardLexiconIndex.bundledURL(for:.english) != nil,
            "uk_pack_present":KeyboardLexiconIndex.bundledURL(for:.ukrainian) != nil,
            "fixture":["supplementary":withSupplementary ? fixture.supplementary.count : 0,
                       "manual_en":settings.entries.count,"learned_per_language":withLearning ? 256 : 0,
                       "contexts_per_language":withLearning ? 128 : 0],
            "supplementary_setup_ms":supplementMs,"cold_prepare_ms":cold,
            "warm_match":timings.mapValues(distribution),"warm_storage_calls":warmStorageCalls,
            "language_switch_prepare":distribution(switchPrepare),
            "language_switch_without_prepare_first_match":distribution(unpreparedFirstMatch),
            "record_choice_cpu_ms":recordMs,"first_match_after_choice_ms":afterChoiceMs,
            "peak_rss_bytes":usage.ru_maxrss,
            "bridge_calls":DictationBridge.counts,
            "limits":"Actual actor plus local/context/personal logic; fake in-memory DictationBridge includes Codable/validation CPU but excludes Keychain IPC/I/O. macOS native optimized, no UIKit/UI/touch-to-text/iPhone claim."]
        let encoder=JSONEncoder();encoder.outputFormatting=[.prettyPrinted,.sortedKeys]
        let output=try JSONSerialization.data(withJSONObject:summary,options:[.prettyPrinted,.sortedKeys])
        print(String(decoding:output,as:UTF8.self))
        let observations=try JSONSerialization.data(withJSONObject:observed,options:[.prettyPrinted,.sortedKeys])
        try observations.write(to:URL(fileURLWithPath:ProcessInfo.processInfo.environment["KEYBOARD_BENCHMARK_OBSERVATIONS"]!))
    }
}
