import AVFoundation
import XCTest
@testable import Tacet

@MainActor
final class MobileLongDictationTests: XCTestCase {
    private func recording(seconds: Double) -> SessionAudio.Recording {
        let count = Int(seconds * AudioClip.sampleRate)
        return .init(samples: (0..<count).map { 0.2 * sin(Float($0) * 0.05) })
    }

    private func newDirectory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    func testFiveMinutesAreRecognisedInPartsWithoutLosingAny() async throws {
        let clip = try recording(seconds: 300).makeClip()
        defer { try? FileManager.default.removeItem(at: clip.url) }
        var total = 0.0
        var urls: [URL] = []
        let result = try await MobileRecognition.transcribe(clip) { part in
            XCTAssertLessThanOrEqual(part.duration, MobileRecognition.partDuration)
            total += part.duration
            urls.append(part.url)
            return .init(text: "part\(urls.count)", language: "en")
        }
        XCTAssertEqual(total, 300, accuracy: 0.01)
        XCTAssertGreaterThan(urls.count, 2)
        XCTAssertEqual(result.text, (1...urls.count).map { "part\($0)" }.joined(separator: " "))
        XCTAssertTrue(urls.allSatisfy { !FileManager.default.fileExists(atPath: $0.path) })
        XCTAssertTrue(FileManager.default.fileExists(atPath: clip.url.path))
    }

    func testANetworkHiccupIsRepeatedAndASecondOneIsReported() async throws {
        let clip = try recording(seconds: 2).makeClip()
        defer { try? FileManager.default.removeItem(at: clip.url) }
        var calls = 0
        let result = try await MobileRecognition.transcribe(clip, retryDelay: .milliseconds(1)) { _ in
            calls += 1
            if calls == 1 { throw URLError(.timedOut) }
            return .init(text: "ok")
        }
        XCTAssertEqual(result.text, "ok")
        do {
            _ = try await MobileRecognition.transcribe(clip, retryDelay: .milliseconds(1)) { _ in throw URLError(.timedOut) }
            XCTFail("The failure must reach the caller.")
        } catch {}
    }

    func testCaptureKeepsOnlySoundSinceTheTapAndRunsPastOneMinute() {
        let capture = SessionAudio.Capture()
        capture.append(Array(repeating: 1, count: 16_000))
        capture.append(Array(repeating: 2, count: 1_600))
        capture.begin(limit: 16_000 * 900, earlier: 0.1)
        for _ in 0..<120 { capture.append(Array(repeating: 3, count: 16_000)) }
        let samples = capture.finish()
        XCTAssertEqual(samples.count, 1_600 + 120 * 16_000)
        XCTAssertEqual(samples.first, 2)
        XCTAssertFalse(samples.contains(1))
    }

    func testResamplerKeepsTheLength() throws {
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1))
        let resampler = try XCTUnwrap(SessionAudio.Resampler(from: format))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4_800))
        buffer.frameLength = 4_800
        let count = (0..<50).reduce(0) { sum, _ in sum + resampler.convert(buffer).count }
        XCTAssertEqual(Double(count), 5 * AudioClip.sampleRate, accuracy: 200)
    }

    func testInterruptedDictationSurvivesARestartAndCanBeDeleted() throws {
        let directory = newDirectory()
        let store = MobileSavedDictations(directory: directory)
        let item = try XCTUnwrap(store.keep(try recording(seconds: 2).makeClip(), language: "uk"))
        let reopened = MobileSavedDictations(directory: directory)
        XCTAssertEqual(reopened.items.map(\.id), [item.id])
        XCTAssertEqual(try AudioClip.load(url: reopened.audioURL(item)).duration, 2, accuracy: 0.01)
        reopened.delete(item)
        XCTAssertTrue(reopened.items.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: reopened.audioURL(item).path))
    }

    func testAudioStaysUntilTheTextIsOnDisk() throws {
        let directory = newDirectory()
        let store = MobileSavedDictations(directory: directory)
        let item = try XCTUnwrap(store.keep(try recording(seconds: 2).makeClip(), language: "uk"))
        // A directory where the index belongs makes every write fail, as a full disk would.
        let index = directory.appendingPathComponent("index.json")
        try FileManager.default.removeItem(at: index)
        try FileManager.default.createDirectory(at: index, withIntermediateDirectories: false)
        XCTAssertThrowsError(try store.finish(item.id, text: "hello"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.audioURL(item).path))
    }

    func testTextIsStoredAndOnlyThenTheAudioGoes() throws {
        let directory = newDirectory()
        let store = MobileSavedDictations(directory: directory)
        let item = try XCTUnwrap(store.keep(try recording(seconds: 2).makeClip(), language: "uk"))
        try store.finish(item.id, text: "hello")
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.audioURL(item).path))
        XCTAssertEqual(MobileSavedDictations(directory: directory).items.map(\.text), ["hello"])
    }

    func testARecordingMissingFromTheIndexComesBack() throws {
        let directory = newDirectory()
        let store = MobileSavedDictations(directory: directory)
        let item = try XCTUnwrap(store.keep(try recording(seconds: 2).makeClip(), language: "uk"))
        // As after a crash between moving the file and writing the index.
        try FileManager.default.removeItem(at: directory.appendingPathComponent("index.json"))
        let reopened = MobileSavedDictations(directory: directory)
        XCTAssertEqual(reopened.items.map(\.id), [item.id])
        XCTAssertEqual(reopened.items.first?.duration ?? 0, 2, accuracy: 0.01)
    }

    func testOnlyRecentDictationsAreKept() {
        let store = MobileSavedDictations(directory: newDirectory())
        for number in 0..<25 { store.keep(text: "text \(number)") }
        XCTAssertEqual(store.items.count, MobileSavedDictations.maximumCount)
        XCTAssertEqual(store.items.first?.text, "text 24")
    }
}
