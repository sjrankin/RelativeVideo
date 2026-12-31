import AVFoundation

extension AVCaptureDevice {
    /// The best format, no larger than 1080p, that can capture at `frameRate`.
    func videoFormat(for frameRate: Int) -> Format? {
        formats
            .filter { format in
                let size = format.formatDescription.dimensions
                return size.width <= 1920 && size.height >= 720
                    && format.videoSupportedFrameRateRanges.contains {
                        $0.minFrameRate <= Double(frameRate) && $0.maxFrameRate >= Double(frameRate)
                    }
            }
            .max { $0.preference < $1.preference }
    }
}

private extension AVCaptureDevice.Format {
    /// Ranks widescreen first, then size, then standard 8-bit 4:2:0.
    var preference: (Int, Int32, Int) {
        let size = formatDescription.dimensions
        let isWidescreen = size.width * 9 == size.height * 16
        let subtype = formatDescription.mediaSubType.rawValue
        let isStandard = subtype == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        return (isWidescreen ? 1 : 0, size.width * size.height, isStandard ? 1 : 0)
    }
}
