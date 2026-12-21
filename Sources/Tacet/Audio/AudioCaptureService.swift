import AudioToolbox
import AVFoundation
import CoreAudio
import Foundation

/// Captures the default input device into a 16 kHz mono WAV file.
///
/// An audio queue, not AVAudioEngine: measured on a MacBook Pro, the first sound arrives about 80 ms
/// after the start instead of 300 to 500 ms, so the first word is not lost, and the main thread is
/// not blocked meanwhile. The queue also delivers 16 kHz mono by itself.
/// Аудіочерга, а не AVAudioEngine: за виміром на MacBook Pro перший звук надходить приблизно через
/// 80 мс після старту замість 300–500 мс, тож перше слово не губиться, а головний потік тим часом
/// не заблокований. Черга також сама віддає 16 кГц моно.
///
/// - buffers are copied and metered on their own queue; disk writes go to another serial queue so a
///   slow disk can never stall the microphone;
/// - loudness is accumulated incrementally, so there is no post-pass over the recording when you stop.
final class AudioCaptureService {
    struct Result {
        let url: URL
        let duration: TimeInterval
        let samples: [Float]
        let peak: Float
        let rms: Double
    }

    enum CaptureError: LocalizedError {
        case noInput
        case noSound
        case engineStart(String)
        case tooShort
        case writeFailed(String)

        var errorDescription: String? {
            switch self {
            case .noInput: return String(localized: "No microphone is available.")
            case .noSound: return String(localized: "The microphone gave no sound. Check the input device.")
            case .engineStart(let reason): return String(localized: "The microphone could not start: \(reason)")
            case .tooShort: return String(localized: "The recording was too short.")
            case .writeFailed(let reason): return String(localized: "The recording could not be saved: \(reason)")
            }
        }
    }

    static let sampleRate: Double = 16_000
    /// Speech services refuse anything shorter than 0.3 s. / Служби розпізнавання відхиляють усе, що коротше за 0,3 с.
    static let minimumDuration: TimeInterval = 0.35
    private static let maximumReconnects = 8

    /// The file belongs to the write queue alone, so closing it can never race with a late buffer.
    /// Файл належить лише черзі запису, тож його закриття не зіткнеться із запізнілим буфером.
    private final class Sink {
        var file: AVAudioFile?
        init(file: AVAudioFile) { self.file = file }
    }

    /// 20 ms per buffer: a short buffer is also a short loss when the recording stops.
    /// 20 мс на буфер: короткий буфер — це й коротка втрата, коли запис зупиняється.
    private static let bufferFrames = 320
    private static let bufferCount = 8
    /// A running microphone that goes silent for this long has lost its device.
    /// Увімкнений мікрофон, що мовчить так довго, втратив свій пристрій.
    private static let stall: TimeInterval = 0.8

    /// A fresh queue per recording, so a device a call app left behind is never reused.
    /// Нова черга на кожен запис, щоб не використати пристрій, який лишив по собі застосунок для дзвінків.
    private var input: AudioQueueRef?
    private let inputQueue = DispatchQueue(label: "ua.rawira.tacet.microphone", qos: .userInteractive)
    private var watchdog: Timer?
    private var deviceListener: AudioObjectPropertyListenerBlock?
    private let writeQueue = DispatchQueue(label: "ua.rawira.tacet.wav-writer", qos: .utility)

    private var sink: Sink?
    private var reconnects = 0
    private var collected: [Float] = []
    private var fileURL: URL?
    private var startedAt: Date?

    private var squareSum: Double = 0
    private var sampleCount: Int = 0

    /// Guards `collected`, `squareSum` and `sampleCount`: the audio thread
    /// appends, the main thread drains on stop.
    private let bufferLock = NSLock()
    private var lastSoundAt: TimeInterval = 0

    private(set) var isRecording = false

    /// Called on an audio thread with a 0...1 level. Keep the handler cheap.
    var levelHandler: ((Float) -> Void)?
    /// Called when the input device is gone for good during a recording.
    var configurationChangeHandler: (() -> Void)?

    deinit { disconnect() }

    // MARK: Control

    func start() throws {
        guard !isRecording else { return }

        let url = AudioStore.makeRecordingURL()
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: Self.sampleRate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ]

        let sink: Sink
        do {
            sink = Sink(file: try AVAudioFile(forWriting: url, settings: settings,
                                              commonFormat: .pcmFormatFloat32, interleaved: false))
        } catch {
            throw CaptureError.writeFailed(error.localizedDescription)
        }

        bufferLock.lock()
        collected = []
        collected.reserveCapacity(Int(Self.sampleRate * 60))
        squareSum = 0
        sampleCount = 0
        bufferLock.unlock()

        do {
            try connect(to: sink)
        } catch {
            writeQueue.sync { sink.file = nil }
            try? FileManager.default.removeItem(at: url)
            throw error
        }
        self.sink = sink
        fileURL = url
        startedAt = Date()
        reconnects = 0
        isRecording = true
    }

    /// Opens the current input device and feeds it into the recording.
    /// Відкриває поточний вхідний пристрій і спрямовує його в запис.
    private func connect(to sink: Sink) throws {
        var format = AudioStreamBasicDescription(
            mSampleRate: Self.sampleRate, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kLinearPCMFormatFlagIsFloat | kLinearPCMFormatFlagIsPacked,
            mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4,
            mChannelsPerFrame: 1, mBitsPerChannel: 32, mReserved: 0
        )
        var created: AudioQueueRef?
        let status = AudioQueueNewInputWithDispatchQueue(&created, &format, 0, inputQueue) { [weak self] queue, buffer, _, _, _ in
            let count = Int(buffer.pointee.mAudioDataByteSize) / MemoryLayout<Float>.size
            if count > 0 {
                let samples = buffer.pointee.mAudioData.assumingMemoryBound(to: Float.self)
                self?.process(Array(UnsafeBufferPointer(start: samples, count: count)), sink: sink)
            }
            AudioQueueEnqueueBuffer(queue, buffer, 0, nil)
        }
        guard status == noErr, let queue = created else { throw CaptureError.noInput }

        for _ in 0..<Self.bufferCount {
            var buffer: AudioQueueBufferRef?
            guard AudioQueueAllocateBuffer(queue, UInt32(Self.bufferFrames * MemoryLayout<Float>.size), &buffer) == noErr,
                  let buffer, AudioQueueEnqueueBuffer(queue, buffer, 0, nil) == noErr
            else {
                AudioQueueDispose(queue, true)
                throw CaptureError.noInput
            }
        }
        let started = AudioQueueStart(queue, nil)
        guard started == noErr else {
            AudioQueueDispose(queue, true)
            throw CaptureError.engineStart("\(started)")
        }
        input = queue
        // Wireless microphones need a second or two before their first sound.
        // Бездротовим мікрофонам потрібна секунда-дві до першого звуку.
        bufferLock.withLock { self.lastSoundAt = ProcessInfo.processInfo.systemUptime + 3 }
        watchInput()
    }

    private func disconnect() {
        watchdog?.invalidate()
        watchdog = nil
        if let deviceListener {
            var address = Self.defaultInputAddress
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, deviceListener)
            self.deviceListener = nil
        }
        if let input {
            AudioQueueStop(input, true)
            AudioQueueDispose(input, true)
            self.input = nil
            // A buffer already being handled still belongs to this recording.
            // Буфер, який саме обробляється, ще належить цьому запису.
            inputQueue.sync {}
        }
    }

    private static var defaultInputAddress: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
                                   mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    /// Follows the default microphone, and notices a device that simply stopped delivering.
    /// Стежить за типовим мікрофоном і помічає пристрій, який просто перестав віддавати звук.
    private func watchInput() {
        var address = Self.defaultInputAddress
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.inputChanged() }
        if AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, listener) == noErr {
            deviceListener = listener
        }
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            guard let self, isRecording else { return }
            let last = bufferLock.withLock { self.lastSoundAt }
            if ProcessInfo.processInfo.systemUptime - last > Self.stall { inputChanged() }
        }
        RunLoop.main.add(timer, forMode: .common)
        watchdog = timer
    }

    /// Headphones connected or removed mid-sentence stop the microphone. Continue the same recording on
    /// the new device; only when that fails for good is what was said so far handed over.
    /// Під'єднані чи від'єднані посеред речення навушники зупиняють мікрофон. Продовжуємо той самий
    /// запис на новому пристрої; лише коли це остаточно не вдалося, віддаємо вже сказане.
    private func inputChanged(attempt: Int = 0) {
        guard isRecording, let sink else { return }
        if attempt == 0 { reconnects += 1 }
        guard reconnects <= Self.maximumReconnects, attempt < 5 else {
            configurationChangeHandler?()
            return
        }
        disconnect()
        do {
            try connect(to: sink)
        } catch {
            // The new device needs a moment to appear. / Новому пристрою потрібна мить, щоб з'явитися.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
                guard self?.sink === sink else { return }
                self?.inputChanged(attempt: attempt + 1)
            }
        }
    }

    /// Flushes the writer, then closes the file. / Дописуємо чергу, тоді закриваємо файл.
    private func closeFile() {
        let sink = sink
        writeQueue.sync { sink?.file = nil }
        self.sink = nil
    }

    /// Stops capture and returns what was recorded. Audio written before a
    /// device change or an error is still returned: partial text beats no text.
    @discardableResult
    func stop() throws -> Result? {
        guard isRecording else { return nil }
        isRecording = false

        disconnect()
        closeFile()

        guard let url = fileURL else { return nil }
        fileURL = nil

        bufferLock.lock()
        let samples = collected
        let rms = sampleCount > 0 ? (squareSum / Double(sampleCount)).squareRoot() : 0
        collected = []
        squareSum = 0
        sampleCount = 0
        bufferLock.unlock()

        let duration = Double(samples.count) / Self.sampleRate
        guard duration >= Self.minimumDuration, !samples.isEmpty else {
            try? FileManager.default.removeItem(at: url)
            // A long press that produced no samples is a dead microphone, not a short phrase.
            // Довге натискання без жодного звуку — це німий мікрофон, а не коротка фраза.
            let elapsed = startedAt.map { Date().timeIntervalSince($0) } ?? 0
            throw elapsed > 1.5 ? CaptureError.noSound : CaptureError.tooShort
        }

        var peak: Float = 0
        for index in stride(from: 0, to: samples.count, by: 16) {
            peak = max(peak, abs(samples[index]))
        }

        return Result(url: url, duration: duration, samples: samples, peak: peak, rms: rms)
    }

    /// Aborts and deletes the in-flight recording.
    func cancel() {
        guard isRecording else { return }
        isRecording = false
        disconnect()
        closeFile()
        if let url = fileURL { try? FileManager.default.removeItem(at: url) }
        fileURL = nil

        bufferLock.lock()
        collected = []
        squareSum = 0
        sampleCount = 0
        bufferLock.unlock()
    }

    #if DEBUG
    /// What losing the input device looks like to the recorder. / Так запис бачить втрату вхідного пристрою.
    func loseInputForTesting() {
        if let input { AudioQueueStop(input, true) }
    }
    #endif

    // MARK: Audio thread

    private func process(_ chunk: [Float], sink: Sink) {
        var peak: Float = 0
        var squares: Double = 0
        for value in chunk {
            peak = max(peak, abs(value))
            squares += Double(value * value)
        }
        levelHandler?(Self.meterLevel(forPeak: peak))

        bufferLock.lock()
        collected.append(contentsOf: chunk)
        squareSum += squares
        sampleCount += chunk.count
        lastSoundAt = ProcessInfo.processInfo.systemUptime
        bufferLock.unlock()

        writeQueue.async {
            guard let file = sink.file,
                  let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(chunk.count)),
                  let channel = buffer.floatChannelData?[0] else { return }
            buffer.frameLength = buffer.frameCapacity
            chunk.withUnsafeBufferPointer { source in
                if let base = source.baseAddress { channel.update(from: base, count: chunk.count) }
            }
            try? file.write(from: buffer)
        }
    }

    static func meterLevel(forPeak peak: Float) -> Float {
        guard peak.isFinite, peak > 0 else { return 0 }
        let floor: Float = -54
        let ceiling: Float = -6
        let decibels = 20 * log10(peak)
        return min(1, max(0, (decibels - floor) / (ceiling - floor)))
    }
}
