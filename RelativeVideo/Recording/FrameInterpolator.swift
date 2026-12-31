import AVFoundation
import VideoToolbox

/// Rewrites a slow-motion video that has empty frame slots, using the system's motion-aware
/// frame rate conversion to create a new picture for each one.
struct FrameInterpolator: Sendable {
    let sourceURL: URL
    let outputURL: URL
    /// Frame slots per second in the source. Each slot becomes one frame of the output.
    let sourceSlotRate: Int

#if targetEnvironment(simulator)
    // The Simulator's system libraries do not include frame rate conversion.
    static var isSupported: Bool { false }

    @concurrent
    func write(progress: @Sendable (Double) -> Void) async throws {
        throw RecordingError.interpolationFailed
    }
#else
    static var isSupported: Bool {
        VTFrameRateConversionConfiguration.isSupported
    }

    /// Writes the output at the playback frame rate.
    ///
    /// Runs away from the caller's actor so that it does not hold up the camera.
    /// - Parameter progress: Called with the fraction completed.
    @concurrent
    func write(progress: @Sendable (Double) -> Void) async throws {
        let asset = AVURLAsset(url: sourceURL)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw RecordingError.noFrames
        }
        let (size, transform, timeRange) = try await track.load(
            .naturalSize, .preferredTransform, .timeRange
        )
        let width = Int(size.width)
        let height = Int(size.height)
        guard let configuration = VTFrameRateConversionConfiguration(
            frameWidth: width,
            frameHeight: height,
            usePrecomputedFlow: false,
            qualityPrioritization: .normal,
            revision: VTFrameRateConversionConfiguration.defaultRevision
        ) else { throw RecordingError.interpolationFailed }

        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(
            track: track,
            outputSettings: configuration.sourcePixelBufferAttributes
        )
        output.alwaysCopiesSampleData = false
        reader.add(output)

        let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: width * height * 5]
        ])
        input.expectsMediaDataInRealTime = false
        input.transform = transform
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: configuration.destinationPixelBufferAttributes
        )
        writer.add(input)

        let processor = VTFrameProcessor()
        try processor.startSession(configuration: configuration)
        defer { processor.endSession() }

        do {
            guard reader.startReading(), writer.startWriting() else {
                throw RecordingError.interpolationFailed
            }
            writer.startSession(atSourceTime: .zero)
            guard let pool = adaptor.pixelBufferPool else {
                throw RecordingError.interpolationFailed
            }

            var previous: (pixels: CVPixelBuffer, slot: Int)?
            var isSequential = false
            let slotCount = max(1, timeRange.end.seconds * Double(sourceSlotRate))

            while let sample = output.copyNextSampleBuffer() {
                try Task.checkCancellation()
                guard let pixels = CMSampleBufferGetImageBuffer(sample) else { continue }
                let slot = Int(
                    (sample.presentationTimeStamp.seconds * Double(sourceSlotRate)).rounded()
                )
                if let previous {
                    try await append(previous.pixels, slot: previous.slot, to: adaptor)
                    let missing = slot - previous.slot - 1
                    if missing > 0 {
                        let created = try (0..<missing).map { _ in try makeBuffer(from: pool) }
                        try await interpolate(
                            from: (previous.pixels, previous.slot),
                            to: (pixels, slot),
                            into: created,
                            isSequential: isSequential,
                            processor: processor
                        )
                        for (offset, buffer) in created.enumerated() {
                            let target = previous.slot + offset + 1
                            try await append(buffer, slot: target, to: adaptor)
                        }
                    }
                    isSequential = missing > 0
                }
                previous = (pixels, slot)
                progress(min(1, Double(slot) / slotCount))
            }
            guard reader.status == .completed, let previous else {
                throw RecordingError.interpolationFailed
            }
            try await append(previous.pixels, slot: previous.slot, to: adaptor)

            input.markAsFinished()
            await writer.finishWriting()
            guard writer.status == .completed else { throw RecordingError.failure(of: writer) }
        } catch {
            reader.cancelReading()
            if writer.status == .writing {
                writer.cancelWriting()
            }
            throw error
        }
    }

    private func interpolate(
        from source: (pixels: CVPixelBuffer, slot: Int),
        to next: (pixels: CVPixelBuffer, slot: Int),
        into destinations: [CVPixelBuffer],
        isSequential: Bool,
        processor: VTFrameProcessor
    ) async throws {
        let gap = Float(next.slot - source.slot)
        let phases = destinations.indices.map { Float($0 + 1) / gap }
        let destinationFrames = try destinations.enumerated().map { offset, buffer in
            CVBufferPropagateAttachments(source.pixels, buffer)
            return try frame(buffer, slot: source.slot + offset + 1)
        }
        guard let parameters = VTFrameRateConversionParameters(
            sourceFrame: try frame(source.pixels, slot: source.slot),
            nextFrame: try frame(next.pixels, slot: next.slot),
            opticalFlow: nil,
            interpolationPhase: phases,
            submissionMode: isSequential ? .sequential : .random,
            destinationFrames: destinationFrames
        ) else { throw RecordingError.interpolationFailed }
        try await processor.process(parameters: parameters)
    }

    private func frame(_ pixels: CVPixelBuffer, slot: Int) throws -> VTFrameProcessorFrame {
        let time = CMTime(value: CMTimeValue(slot), timescale: CMTimeScale(sourceSlotRate))
        guard let frame = VTFrameProcessorFrame(buffer: pixels, presentationTimeStamp: time) else {
            throw RecordingError.interpolationFailed
        }
        return frame
    }

    private func makeBuffer(from pool: CVPixelBufferPool) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
        guard let buffer else { throw RecordingError.interpolationFailed }
        return buffer
    }

    private func append(
        _ pixels: CVPixelBuffer,
        slot: Int,
        to adaptor: AVAssetWriterInputPixelBufferAdaptor
    ) async throws {
        while !adaptor.assetWriterInput.isReadyForMoreMediaData {
            try await Task.sleep(for: .milliseconds(2))
        }
        let rate = CMTimeScale(CaptureMode.playbackFrameRate)
        let time = CMTime(value: CMTimeValue(slot), timescale: rate)
        guard adaptor.append(pixels, withPresentationTime: time) else {
            throw RecordingError.interpolationFailed
        }
    }
#endif
}
