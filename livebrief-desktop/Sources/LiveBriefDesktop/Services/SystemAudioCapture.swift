@preconcurrency import AVFoundation
import CoreMedia
import Foundation
@preconcurrency import ScreenCaptureKit

final class SystemAudioCapture: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private let sampleQueue = DispatchQueue(label: "com.skyli.livebriefdesktop.audio-samples")
    private var stream: SCStream?
    private var writer: AudioChunkWriter?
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
        self.chunkSeconds = max(10, chunkSeconds)
        self.onChunkReady = onChunkReady
        self.onError = onError
        chunkNumber = 0

        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            throw LiveBriefError(message: "Allow Screen & System Audio Recording for LiveBrief Desktop in System Settings, then start again.")
        }

        guard let display = content.displays.first else {
            throw LiveBriefError(message: "No display is available for system audio capture.")
        }

        let filter = SCContentFilter(display: display, excludingWindows: [])
        let configuration = SCStreamConfiguration()
        configuration.width = 2
        configuration.height = 2
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 1)
        configuration.capturesAudio = true
        configuration.excludesCurrentProcessAudio = true
        configuration.sampleRate = 48_000
        configuration.channelCount = 2

        let stream = SCStream(filter: filter, configuration: configuration, delegate: self)
        try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: sampleQueue)
        self.stream = stream
        try await stream.startCapture()
    }

    func stop() async -> AudioChunk? {
        let streamToStop = stream
        stream = nil
        try? await streamToStop?.stopCapture()

        return await withCheckedContinuation { continuation in
            sampleQueue.async {
                self.finishCurrentChunk { chunk in
                    continuation.resume(returning: chunk)
                }
            }
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        onError?(error.localizedDescription)
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio else { return }

        do {
            if writer == nil {
                startNextChunk()
            }

            try writer?.append(sampleBuffer)

            if Date().timeIntervalSince(chunkStartedAt) >= TimeInterval(chunkSeconds) {
                finishCurrentChunk { [weak self] chunk in
                    if let chunk {
                        self?.onChunkReady?(chunk)
                    }
                    self?.startNextChunk()
                }
            }
        } catch {
            onError?(error.localizedDescription)
        }
    }

    private func startNextChunk() {
        chunkNumber += 1
        chunkStartedAt = Date()
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("livebrief-desktop-\(UUID().uuidString)")
            .appendingPathExtension("m4a")
        writer = AudioChunkWriter(outputURL: url, startedAt: chunkStartedAt)
    }

    private func finishCurrentChunk(completion: @escaping (AudioChunk?) -> Void) {
        guard let writer else {
            completion(nil)
            return
        }

        let number = chunkNumber
        let startedAt = chunkStartedAt
        self.writer = nil

        writer.finish { url in
            guard let url else {
                completion(nil)
                return
            }
            completion(AudioChunk(number: number, startedAt: startedAt, fileURL: url, mimeType: "audio/mp4", source: .system))
        }
    }
}
