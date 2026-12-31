import AVFoundation
import Testing
@testable import RelativeVideo

/// Feeds synthetic camera and microphone buffers through the recorder and reads the file back.
@Suite(.serialized)
struct MovieRecorderTests {
    @Test(arguments: [
        (CaptureMode.slowMotion, 4),
        (CaptureMode.slowMotion, 8),
        (CaptureMode.slowMotion, 16),
        (CaptureMode.timeLapse, 5)
    ])
    func savedVideoAndSoundAreRetimedTogether(mode: CaptureMode, factor: Int) async throws {
        let timeScale = mode.timeScale(factor: factor)
        let seconds = mode == .slowMotion ? 1.0 : 5.0
        let url = try await record(mode: mode, factor: factor, seconds: seconds, sound: true)
        defer { try? FileManager.default.removeItem(at: url) }

        let asset = AVURLAsset(url: url)
        let video = try #require(try await asset.loadTracks(withMediaType: .video).first)
        let audio = try #require(try await asset.loadTracks(withMediaType: .audio).first)
        let videoLength = try await video.load(.timeRange).duration.seconds
        let audioLength = try await audio.load(.timeRange).duration.seconds
        let frameRate = try await video.load(.nominalFrameRate)

        #expect(abs(videoLength - seconds * timeScale) < 0.1)
        #expect(abs(audioLength - videoLength) < 0.1)
        // At 16 times slower each frame is held for two output frames, unless the device can
        // make new ones.
        let isHeld = factor == 16 && mode == .slowMotion && !FrameInterpolator.isSupported
        let expectedFrameRate: Float = isHeld ? 15 : 30
        #expect(abs(frameRate - expectedFrameRate) < 1)

        let transform = try await video.load(.preferredTransform)
        #expect(abs(transform.b - 1) < 0.001)

        let samples = try await decode(audio, of: asset)
        let expected = 400 / timeScale
        #expect(abs(samples.frequency(rate: 48_000) - expected) < expected * 0.03)
    }

    @Test(arguments: [
        (CaptureMode.slowMotion, 16, 200.0),
        (CaptureMode.timeLapse, 5, 800.0)
    ])
    func boostKeepsPitchWithinAnOctave(
        mode: CaptureMode,
        factor: Int,
        expected: Double
    ) async throws {
        let seconds = mode == .slowMotion ? 1.0 : 5.0
        let url = try await record(
            mode: mode, factor: factor, seconds: seconds, sound: true, boost: true
        )
        defer { try? FileManager.default.removeItem(at: url) }

        let asset = AVURLAsset(url: url)
        let audio = try #require(try await asset.loadTracks(withMediaType: .audio).first)
        let length = try await audio.load(.timeRange).duration.seconds
        #expect(abs(length - seconds * mode.timeScale(factor: factor)) < 0.1)
        let samples = try await decode(audio, of: asset)
        #expect(abs(samples.frequency(rate: 48_000) - expected) < expected * 0.05)
    }

    @Test func soundOffLeavesNoAudioTrack() async throws {
        let url = try await record(mode: .slowMotion, factor: 2, seconds: 0.5, sound: false)
        defer { try? FileManager.default.removeItem(at: url) }
        let tracks = try await AVURLAsset(url: url).loadTracks(withMediaType: .audio)
        #expect(tracks.isEmpty)
    }

    @Test func finishingWithoutFramesThrows() async throws {
        let recorder = try makeRecorder(mode: .slowMotion, factor: 2, sound: true)
        await #expect(throws: RecordingError.self) { try await recorder.finish() }
        #expect(!FileManager.default.fileExists(atPath: recorder.url.path()))
    }

    private func makeRecorder(
        mode: CaptureMode,
        factor: Int,
        sound: Bool,
        boost: Bool = false
    ) throws -> MovieRecorder {
        try MovieRecorder(
            url: .temporaryDirectory.appending(path: "\(UUID().uuidString).mov"),
            width: 640,
            height: 360,
            timeScale: mode.timeScale(factor: factor),
            captureFrameRate: mode.captureFrameRate(factor: factor),
            includesAudio: sound,
            boostsAudio: boost
        )
    }

    private func record(
        mode: CaptureMode,
        factor: Int,
        seconds: Double,
        sound: Bool,
        boost: Bool = false
    ) async throws -> URL {
        let recorder = try makeRecorder(mode: mode, factor: factor, sound: sound, boost: boost)
        recorder.rotationDegrees = 90
        let frameRate = mode.captureFrameRate(factor: factor)
        let tone = [Float].sine(400, seconds: seconds, rate: 48_000)
        let chunk = 1024
        var audioStart = 0
        // Capture clocks do not start at zero.
        let origin = 1_000.0

        for frame in 0..<Int(seconds * Double(frameRate)) {
            let time = Double(frame) / Double(frameRate)
            // The Simulator encodes slowly, so wait for it instead of dropping frames.
            while !recorder.isReadyForVideo {
                try await Task.sleep(for: .milliseconds(2))
            }
            try recorder.appendVideo(try videoFrame(at: origin + time))
            while sound, audioStart < tone.count, Double(audioStart) / 48_000 <= time {
                let piece = Array(tone[audioStart..<min(audioStart + chunk, tone.count)])
                let stamp = CMTime(
                    seconds: origin + Double(audioStart) / 48_000,
                    preferredTimescale: 48_000
                )
                try recorder.appendAudio(
                    .monoAudio(piece, sampleRate: 48_000, presentationTime: stamp)
                )
                audioStart += chunk
            }
        }
        return try await recorder.finish().url
    }

    private func videoFrame(at seconds: Double) throws -> CMSampleBuffer {
        var created: CVPixelBuffer?
        CVPixelBufferCreate(
            nil, 640, 360, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &created
        )
        let pixels = try #require(created)
        return try CMSampleBuffer(
            imageBuffer: pixels,
            formatDescription: CMVideoFormatDescription(imageBuffer: pixels),
            sampleTiming: CMSampleTimingInfo(
                duration: .invalid,
                presentationTimeStamp: CMTime(seconds: seconds, preferredTimescale: 600_000),
                decodeTimeStamp: .invalid
            )
        )
    }

    private func decode(_ track: AVAssetTrack, of asset: AVAsset) async throws -> [Float] {
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsNonInterleaved: false,
            AVSampleRateKey: 48_000,
            AVNumberOfChannelsKey: 1
        ])
        reader.add(output)
        #expect(reader.startReading())
        let extractor = MonoAudioExtractor()
        var samples: [Float] = []
        while let buffer = output.copyNextSampleBuffer() {
            if buffer.numSamples > 0 {
                samples += try extractor.samples(from: buffer).samples
            }
        }
        return samples
    }
}
