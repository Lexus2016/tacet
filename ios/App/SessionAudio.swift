import AVFoundation
import Foundation

/// Holds the input open only for an explicitly armed session.
/// Тримає мікрофон відкритим лише під час явно ввімкненої сесії.
final class SessionAudio {
    /// The longest single dictation. / Найдовше одне диктування.
    static let longestDictation: TimeInterval = 15 * 60

    private let engine = AVAudioEngine()
    private let capture = Capture()
    private var hasTap = false

    var isRunning: Bool { engine.isRunning }

    func arm() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement)
        try session.setAllowHapticsAndSystemSoundsDuringRecording(true)
        try session.setActive(true)
        do {
            try connect()
        } catch {
            disarm()
            throw error
        }
    }

    /// Headphones connected or removed stop the engine. Go on with the new microphone; what was said
    /// so far stays in the recording. / Під'єднані чи від'єднані навушники зупиняють рушій.
    /// Продовжуємо з новим мікрофоном; уже сказане лишається в записі.
    func reconnect() -> Bool {
        do {
            try AVAudioSession.sharedInstance().setActive(true)
            engine.reset()
            try connect()
            return true
        } catch {
            return false
        }
    }

    private func connect() throws {
        let input = engine.inputNode
        if hasTap {
            input.removeTap(onBus: 0)
            hasTap = false
        }
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0, let resampler = Resampler(from: format) else {
            throw MobileDictationError.noInput
        }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [capture] buffer, _ in
            capture.append(resampler.convert(buffer))
        }
        hasTap = true
        try engine.start()
    }

    /// `time` is when the key was tapped: the command takes a moment to arrive, and words said
    /// meanwhile belong to the dictation. Nothing said before the tap is used.
    /// `time` — мить дотику до клавіші: команда надходить не одразу, а сказане тим часом належить
    /// диктуванню. Нічого, що пролунало до дотику, не використовуємо.
    func begin(since time: Date) {
        capture.begin(limit: Int(Self.longestDictation * AudioClip.sampleRate), earlier: Date().timeIntervalSince(time))
    }
    func finish() -> Recording { Recording(samples: capture.finish()) }
    func cancel() { capture.cancel() }

    func disarm() {
        capture.cancel()
        if hasTap {
            engine.inputNode.removeTap(onBus: 0)
            hasTap = false
        }
        engine.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    struct Recording: Sendable {
        /// 16 kHz mono. / 16 кГц, моно.
        let samples: [Float]

        var duration: TimeInterval { Double(samples.count) / AudioClip.sampleRate }

        func makeClip() throws -> AudioClip {
            guard duration >= 0.35,
                  let format = AVAudioFormat(standardFormatWithSampleRate: AudioClip.sampleRate, channels: 1),
                  let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
                  let data = buffer.floatChannelData else { throw MobileDictationError.tooShort }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
            let clip = AudioClip(url: url, duration: duration, samples: samples)
            guard !clip.isSilent else { throw RecognitionError.noSpeech }
            buffer.frameLength = AVAudioFrameCount(samples.count)
            samples.withUnsafeBufferPointer { sampleBuffer in
                if let source = sampleBuffer.baseAddress { data[0].update(from: source, count: samples.count) }
            }
            let settings: [String: Any] = [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: AudioClip.sampleRate,
                AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false
            ]
            do {
                try AVAudioFile(forWriting: url, settings: settings).write(from: buffer)
                return clip
            } catch {
                try? FileManager.default.removeItem(at: url)
                throw error
            }
        }
    }

    /// Converts as the sound arrives: fifteen minutes at the hardware rate would take 170 MB.
    /// Перетворює звук одразу: п'ятнадцять хвилин на частоті пристрою забрали б 170 МБ.
    final class Resampler: @unchecked Sendable {
        private let converter: AVAudioConverter
        private let target: AVAudioFormat

        init?(from source: AVAudioFormat) {
            guard let target = AVAudioFormat(standardFormatWithSampleRate: AudioClip.sampleRate, channels: 1),
                  let converter = AVAudioConverter(from: source, to: target) else { return nil }
            self.converter = converter
            self.target = target
        }

        func convert(_ buffer: AVAudioPCMBuffer) -> [Float] {
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * target.sampleRate / buffer.format.sampleRate) + 64
            guard let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return [] }
            var supplied = false
            var error: NSError?
            converter.convert(to: output, error: &error) { _, status in
                status.pointee = supplied ? .noDataNow : .haveData
                defer { supplied = true }
                return supplied ? nil : buffer
            }
            guard error == nil, let channel = output.floatChannelData?[0] else { return [] }
            return Array(UnsafeBufferPointer(start: channel, count: Int(output.frameLength)))
        }
    }

    final class Capture: @unchecked Sendable {
        /// Only this much is remembered between dictations, and it is overwritten all the time.
        /// Між диктуваннями пам'ятаємо лише стільки, і це постійно перезаписується.
        static let memory = Int(2 * AudioClip.sampleRate)

        private let lock = NSLock()
        private var limit = 0
        private var samples: [Float] = []
        private var recent: [Float] = []

        func begin(limit: Int, earlier: TimeInterval) {
            lock.withLock {
                self.limit = limit
                let count = min(Self.memory, Int(max(0, earlier) * AudioClip.sampleRate))
                samples = Array(recent.suffix(count))
                recent.removeAll(keepingCapacity: true)
            }
        }

        func append(_ sound: [Float]) {
            lock.withLock {
                if limit > 0 {
                    samples.append(contentsOf: sound.prefix(max(0, limit - samples.count)))
                } else {
                    recent.append(contentsOf: sound)
                    if recent.count > Self.memory { recent.removeFirst(recent.count - Self.memory) }
                }
            }
        }

        func finish() -> [Float] {
            lock.withLock {
                defer { samples = []; limit = 0 }
                return samples
            }
        }

        func cancel() {
            lock.withLock {
                samples = []
                recent = []
                limit = 0
            }
        }
    }
}
