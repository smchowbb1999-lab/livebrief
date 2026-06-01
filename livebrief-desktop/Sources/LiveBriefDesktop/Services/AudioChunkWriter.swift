@preconcurrency import AVFoundation
import CoreMedia
import Foundation

final class AudioChunkWriter: @unchecked Sendable {
    private let outputURL: URL
    private let startedAt: Date
    private var assetWriter: AVAssetWriter?
    private var input: AVAssetWriterInput?
    private var didStartSession = false
    private var isFinishing = false

    init(outputURL: URL, startedAt: Date) {
        self.outputURL = outputURL
        self.startedAt = startedAt
    }

    func append(_ sampleBuffer: CMSampleBuffer) throws {
        guard CMSampleBufferDataIsReady(sampleBuffer), !isFinishing else { return }

        if assetWriter == nil {
            try configureWriter(from: sampleBuffer)
        }

        guard let assetWriter, let input else { return }
        if assetWriter.status == .unknown {
            assetWriter.startWriting()
            assetWriter.startSession(atSourceTime: CMSampleBufferGetPresentationTimeStamp(sampleBuffer))
            didStartSession = true
        }

        guard assetWriter.status == .writing else { return }
        if input.isReadyForMoreMediaData {
            input.append(sampleBuffer)
        }
    }

    func finish(completion: @escaping @Sendable (URL?) -> Void) {
        guard !isFinishing else {
            completion(nil)
            return
        }
        isFinishing = true

        guard let assetWriter else {
            completion(nil)
            return
        }

        input?.markAsFinished()
        if didStartSession {
            let box = AssetWriterBox(assetWriter)
            assetWriter.finishWriting { [outputURL] in
                completion(box.writer.status == .completed ? outputURL : nil)
            }
        } else {
            completion(nil)
        }
    }

    private func configureWriter(from sampleBuffer: CMSampleBuffer) throws {
        guard let formatDescription = CMSampleBufferGetFormatDescription(sampleBuffer),
              let streamDescription = CMAudioFormatDescriptionGetStreamBasicDescription(formatDescription) else {
            throw LiveBriefError(message: "Could not read the captured audio format.")
        }

        let sampleRate = streamDescription.pointee.mSampleRate > 0 ? streamDescription.pointee.mSampleRate : 48_000
        let channels = max(1, Int(streamDescription.pointee.mChannelsPerFrame))
        let outputSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: channels,
            AVEncoderBitRateKey: 128_000
        ]

        let assetWriter = try AVAssetWriter(outputURL: outputURL, fileType: .m4a)
        let input = AVAssetWriterInput(mediaType: .audio, outputSettings: outputSettings, sourceFormatHint: formatDescription)
        input.expectsMediaDataInRealTime = true

        guard assetWriter.canAdd(input) else {
            throw LiveBriefError(message: "Could not attach the audio encoder.")
        }

        assetWriter.add(input)
        self.assetWriter = assetWriter
        self.input = input
    }
}

private final class AssetWriterBox: @unchecked Sendable {
    let writer: AVAssetWriter

    init(_ writer: AVAssetWriter) {
        self.writer = writer
    }
}
