//
// Recorder.swift
//
// Live capture with AVAudioEngine. Audio is written to a temporary WAV that
// the engine transcribes in one shot. Pause actually pauses the engine — a
// paused strip must mean the microphone is not writing. The file is plaintext.
// It is deleted after the draft is produced and on a normal quit; a crash
// leaves it for the next launch's TemporaryAudio.sweepLeftovers.
//

import AVFoundation
import Foundation

@MainActor
final class Recorder: ObservableObject {
    static let shared = Recorder()

    @Published var isRecording = false
    @Published var isPaused = false
    @Published var inputLevel: Double = 0
    /// Oldest-first RMS samples for the strip's trace. Silence sits at zero.
    @Published var trace: [Double] = Array(repeating: 0, count: 64)
    /// A microphone check is running: the engine is live but nothing is
    /// being kept. Distinct from recording, because it must never look like
    /// a session is being captured.
    @Published private(set) var isPreviewing = false

    /// The input macOS will actually capture from. Shown before a first
    /// session: "listening is ready" is not the same fact as "the right
    /// microphone is selected", and the second is checkable before a patient
    /// is in the room.
    nonisolated static var inputDeviceName: String {
        AVCaptureDevice.default(for: .audio)?.localizedName ?? "the system default input"
    }

    /// A short level check before a first session. It confirms signal, never
    /// accuracy, and the screen that offers it says exactly that. The audio
    /// is a temp file deleted the moment the check stops — this is not a
    /// recording and never becomes one.
    func startPreview() throws {
        guard !isPreviewing else { return }
        _ = try start()
        isPreviewing = true
    }

    func stopPreview() {
        guard isPreviewing else { return }
        stop()
        cleanup()
        isPreviewing = false
    }

    private let engine = AVAudioEngine()
    private var file: AVAudioFile?
    private var tempURL: URL?
    private var tapInstalled = false

    private init() {}

    var permissionGranted: Bool {
        AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    }

    func requestPermission() async -> Bool {
        await AVCaptureDevice.requestAccess(for: .audio)
    }

    /// Begin capture. Returns the file URL the audio is being written to.
    func start() throws -> URL {
        if engine.isRunning || tapInstalled {
            stop()
        }

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        let sampleRate = format.sampleRate

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(TemporaryAudio.recordingPrefix)\(UUID().uuidString).wav")

        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatLinearPCM),
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
        ]

        let file = try AVAudioFile(forWriting: url, settings: settings)
        self.file = file

        input.installTap(onBus: 0, bufferSize: 4096, format: nil) { [weak self] buffer, _ in
            do {
                try file.write(from: buffer)
            } catch {
                NSLog("Klinote: could not write recording: \(error)")
            }

            let channel = buffer.floatChannelData?[0]
            guard let channel else { return }
            let count = Int(buffer.frameLength)
            var sum: Float = 0
            for i in 0..<count {
                sum += channel[i] * channel[i]
            }
            let rms = (sum / Float(max(count, 1))).squareRoot()
            let sample = Double(min(1, rms * 4))
            Task { @MainActor in
                guard let self else { return }
                self.inputLevel = sample
                var next = self.trace
                if next.count >= 64 { next.removeFirst() }
                next.append(sample)
                self.trace = next
            }
        }
        tapInstalled = true

        engine.prepare()
        try engine.start()

        tempURL = url
        isRecording = true
        isPaused = false
        isPreviewing = false
        return url
    }

    /// Pause the microphone. The file stays open so resume can continue it.
    func pause() {
        guard engine.isRunning else { return }
        engine.pause()
        isPaused = true
        isRecording = false
        inputLevel = 0
    }

    func resume() throws {
        guard isPaused else { return }
        try engine.start()
        isPaused = false
        isRecording = true
    }

    func stop() {
        if tapInstalled {
            engine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        if engine.isRunning {
            engine.stop()
        }
        // Closing the file flushes headers.
        file = nil
        isRecording = false
        isPaused = false
        inputLevel = 0
    }

    /// Milliseconds of audio actually written, from the file's own length —
    /// not the wall clock, which runs during a pause. This is the number a
    /// failed capture shows: "how much of the session do I have?"
    var capturedMilliseconds: UInt64? {
        guard let file else { return nil }
        let length = AVAudioFramePosition(file.length)
        guard length > 0 else { return nil }
        let rate = file.processingFormat.sampleRate
        guard rate > 0 else { return nil }
        return UInt64((Double(length) / rate) * 1000)
    }

    func capturedFile() -> URL? {
        tempURL
    }

    func cleanup() {
        if let tempURL {
            try? FileManager.default.removeItem(at: tempURL)
        }
        tempURL = nil
        file = nil
    }
}
