import CoreMedia

extension CMSampleBuffer {
    /// A copy with every timestamp and duration multiplied by `factor`, a ratio such as 240/30.
    func stretched(by factor: CMTime) throws -> CMSampleBuffer {
        func stretch(_ time: CMTime) -> CMTime {
            guard time.isNumeric else { return time }
            return CMTime(
                value: time.value * factor.value,
                timescale: time.timescale * factor.timescale
            )
        }
        let timing = try sampleTimingInfos().map {
            CMSampleTimingInfo(
                duration: stretch($0.duration),
                presentationTimeStamp: stretch($0.presentationTimeStamp),
                decodeTimeStamp: stretch($0.decodeTimeStamp)
            )
        }
        return try CMSampleBuffer(copying: self, withNewTiming: timing)
    }
}
