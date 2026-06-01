@preconcurrency import AVFoundation
import Foundation

enum AudioRecordingExporter {
    static func export(chunks: [RecordingChunk], to outputURL: URL) async throws {
        let chunks = chunks
            .filter { FileManager.default.fileExists(atPath: $0.fileURL.path) }
            .sorted { $0.startedAt < $1.startedAt }
        guard !chunks.isEmpty else {
            throw LiveBriefError(message: "No captured audio was available to save.")
        }

        try FileManager.default.createDirectory(
            at: outputURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        if FileManager.default.fileExists(atPath: outputURL.path) {
            try FileManager.default.removeItem(at: outputURL)
        }

        let composition = AVMutableComposition()

        let sessionStart = chunks[0].startedAt
        var latestEnd = CMTime.zero
        for chunk in chunks {
            let asset = AVURLAsset(url: chunk.fileURL)
            guard let sourceTrack = try await asset.loadTracks(withMediaType: .audio).first else { continue }
            let duration = try await asset.load(.duration)
            guard duration.isValid, duration.seconds > 0 else { continue }
            guard let destinationTrack = composition.addMutableTrack(
                withMediaType: .audio,
                preferredTrackID: kCMPersistentTrackID_Invalid
            ) else {
                throw LiveBriefError(message: "Could not prepare the recording file.")
            }

            let offset = max(0, chunk.startedAt.timeIntervalSince(sessionStart))
            let startTime = CMTime(seconds: offset, preferredTimescale: duration.timescale)
            try destinationTrack.insertTimeRange(
                CMTimeRange(start: .zero, duration: duration),
                of: sourceTrack,
                at: startTime
            )
            latestEnd = max(latestEnd, startTime + duration)
        }

        guard latestEnd.seconds > 0 else {
            throw LiveBriefError(message: "The captured audio did not contain a playable recording.")
        }

        guard let exportSession = AVAssetExportSession(
            asset: composition,
            presetName: AVAssetExportPresetAppleM4A
        ) else {
            throw LiveBriefError(message: "Could not start the audio export.")
        }

        exportSession.outputURL = outputURL
        exportSession.outputFileType = .m4a

        if #available(macOS 15.0, *) {
            try await exportSession.export(to: outputURL, as: .m4a)
            return
        }

        try await exportLegacy(exportSession)
    }

    private static func exportLegacy(_ exportSession: AVAssetExportSession) async throws {
        let box = ExportSessionBox(exportSession)
        try await withCheckedThrowingContinuation { continuation in
            box.session.exportAsynchronously {
                switch box.session.status {
                case .completed:
                    continuation.resume()
                case .failed:
                    continuation.resume(throwing: box.session.error ?? LiveBriefError(message: "Recording export failed."))
                case .cancelled:
                    continuation.resume(throwing: LiveBriefError(message: "Recording export was cancelled."))
                default:
                    continuation.resume(throwing: LiveBriefError(message: "Recording export ended unexpectedly."))
                }
            }
        }
    }
}

private final class ExportSessionBox: @unchecked Sendable {
    let session: AVAssetExportSession

    init(_ session: AVAssetExportSession) {
        self.session = session
    }
}
