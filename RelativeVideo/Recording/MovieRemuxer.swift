import AVFoundation

/// Combines a video file and an audio file into one movie without re-encoding either, spreading
/// the video frames out in time along the way.
struct MovieRemuxer {
    let videoURL: URL
    let audioURL: URL?
    /// Ratio that video timestamps are multiplied by.
    let videoStretch: CMTime
    /// How players are to rotate the picture.
    let transform: CGAffineTransform
    /// Length of the finished movie.
    let duration: CMTime

    private struct Track {
        let reader: AVAssetReader
        let output: AVAssetReaderTrackOutput
        let input: AVAssetWriterInput
        let stretch: CMTime?
        var next: CMSampleBuffer?

        mutating func advance() throws {
            repeat {
                next = output.copyNextSampleBuffer()
            } while next?.numSamples == 0
            if let buffer = next, let stretch {
                next = try buffer.stretched(by: stretch)
            }
            if next == nil {
                if reader.status == .failed {
                    throw RecordingError.writerFailed(reader.error?.localizedDescription ?? "")
                }
                input.markAsFinished()
            }
        }
    }

    func write(to url: URL) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        var tracks = [try await track(.video, of: videoURL, stretch: videoStretch)]
        if let audioURL {
            tracks.append(try await track(.audio, of: audioURL, stretch: nil))
        }
        do {
            for track in tracks {
                guard writer.canAdd(track.input) else {
                    throw RecordingError.cannotConfigureWriter
                }
                writer.add(track.input)
                guard track.reader.startReading() else {
                    throw RecordingError.writerFailed(
                        track.reader.error?.localizedDescription ?? ""
                    )
                }
            }
            guard writer.startWriting() else { throw RecordingError.failure(of: writer) }
            writer.startSession(atSourceTime: .zero)
            for index in tracks.indices {
                try tracks[index].advance()
            }

            while tracks.contains(where: { $0.next != nil }) {
                var appended = false
                for index in tracks.indices {
                    guard let buffer = tracks[index].next,
                          tracks[index].input.isReadyForMoreMediaData
                    else { continue }
                    guard tracks[index].input.append(buffer) else {
                        throw RecordingError.failure(of: writer)
                    }
                    try tracks[index].advance()
                    appended = true
                }
                if writer.status == .failed {
                    throw RecordingError.failure(of: writer)
                }
                if !appended {
                    try await Task.sleep(for: .milliseconds(2))
                }
            }

            writer.endSession(atSourceTime: duration)
            await writer.finishWriting()
            guard writer.status == .completed else { throw RecordingError.failure(of: writer) }
        } catch {
            if writer.status == .writing {
                writer.cancelWriting()
            }
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }

    private func track(
        _ type: AVMediaType,
        of url: URL,
        stretch: CMTime?
    ) async throws -> Track {
        let asset = AVURLAsset(url: url)
        guard let source = try await asset.loadTracks(withMediaType: type).first else {
            throw RecordingError.noFrames
        }
        let formats = try await source.load(.formatDescriptions)
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: source, outputSettings: nil)
        reader.add(output)
        let input = AVAssetWriterInput(
            mediaType: type,
            outputSettings: nil,
            sourceFormatHint: formats.first
        )
        input.expectsMediaDataInRealTime = false
        if type == .video {
            input.transform = transform
        }
        return Track(reader: reader, output: output, input: input, stretch: stretch)
    }
}
