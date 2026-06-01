@preconcurrency import AVFoundation
import Foundation

final class MicrophoneAudioCapture: @unchecked Sendable {
    private let sampleQueue = DispatchQueue(label: "com.skyli.livebriefdesktop.microphone-samples")
    private let engine = AVAudioEngine()
    private var writer: AVAudioFile?
    private var currentFileURL: URL?
    private var chunkSeconds = 30
    private var chunkNumber = 0
    private var chunkStartedAt = Date()
    private var onChunkReady: (@Sendable (AudioChunk) -> Void)?
    private var onError: (@Sendable (String) -> Void)?

    func start(
        chunkSeconds: Int,
        onChunkReady: @escaping @Sendable (AudioChunk) -> Void,
        onError: @escaping @Sendable (String) -> Void
    ) async throws {
        guard await requestMicrophoneAccess() else {
            throw LiveBriefError(message: "Allow Microphone access for LiveBrief Desktop in System Settings, then start again.")
        }

        self.chunkSeconds = max(10, chunkSeconds)
        self.onChunkReady = onChunkReady
        self.onError = onError
        chunkNumber = 0

        let inputNode = engine.inputNode
        let inputFormat = inputNode.outputFormat(forBus: 0)
        guard inputFormat.channelCount > 0, inputFormat.sampleRate > 0 else {
            throw LiveBriefError(message: "No microphone input is available.")
        }

        inputNode.removeTap(onBus: 0)
        startNextChunk(format: inputFormat)
        inputNode.installTap(onBus: 0, bufferSize: 4096, format: inputFormat) { [weak self] buffer, _ in
            self?.sampleQueue.async {
                self?.handle(buffer: buffer, format: inputFormat)
            }
        }

        engine.prepare()
        try engine.start()
    }

    func stop() async -> AudioChunk? {
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)

        return await withCheckedContinuation { continuation in
            sampleQueue.async {
                self.finishCurrentChunk { chunk in
                    continuation.resume(returning: chunk)
                }
            }
        }
    }

    private func requestMicrophoneAccess() async -> Bool {
        await withCheckedContinuation { continuation in
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                continuation.resume(returning: granted)
            }
        }
    }

    private func handle(buffer: AVAudioPCMBuffer, format: AVAudioFormat) {
        guard buffer.frameLength > 0 else { return }

        do {
            if writer == nil {
                startNextChunk(format: format)
            }

            try writer?.write(from: buffer)

            if Date().timeIntervalSince(chunkStartedAt) >= TimeInterval(chunkSeconds) {
                finishCurrentChunk { [weak self] chunk in
                    if let chunk {
                        self?.onChunkReady?(chunk)
                    }
                    self?.startNextChunk(format: format)
                }
            }
        } catch {
            onError?(error.localizedDescription)
        }
    }

    private func startNextChunk(format: AVAudioFormat) {
        chunkNumber += 1
        chunkStartedAt = Date()
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("livebrief-desktop-mic-\(UUID().uuidString)")
            .appendingPathExtension("m4a")

        do {
            writer = try AVAudioFile(
                forWriting: url,
                settings: outputSettings(for: format),
                commonFormat: format.commonFormat,
                interleaved: format.isInterleaved
            )
            currentFileURL = url
        } catch {
            writer = nil
            currentFileURL = nil
            onError?(error.localizedDescription)
        }
    }

    private func finishCurrentChunk(completion: @escaping (AudioChunk?) -> Void) {
        guard let url = currentFileURL, writer != nil else {
            completion(nil)
            return
        }

        let number = chunkNumber
        let startedAt = chunkStartedAt
        writer = nil
        currentFileURL = nil

        completion(AudioChunk(number: number, startedAt: startedAt, fileURL: url, mimeType: "audio/mp4", source: .microphone))
    }

    private func outputSettings(for format: AVAudioFormat) -> [String: Any] {
        [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: format.sampleRate,
            AVNumberOfChannelsKey: Int(format.channelCount),
            AVEncoderBitRateKey: 128_000
        ]
    }
}
