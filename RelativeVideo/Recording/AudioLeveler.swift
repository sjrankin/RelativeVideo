import Accelerate

/// Raises quiet sound toward a comfortable level, turning down quickly when it gets loud.
struct AudioLeveler: Sendable {
    static let maximumGain: Float = 8
    static let targetPeak: Float = 0.7

    private var envelope: Float = 0
    private var gain: Float = 1

    mutating func process(_ samples: [Float]) -> [Float] {
        var output: [Float] = []
        output.reserveCapacity(samples.count)
        for start in stride(from: 0, to: samples.count, by: 1024) {
            let block = Array(samples[start..<min(start + 1024, samples.count)])
            // Forgets a loud moment over about a second.
            let faded = envelope * exp(-Float(block.count) / 48_000)
            envelope = max(vDSP.maximumMagnitude(block), faded)
            let wanted = min(Self.maximumGain, Self.targetPeak / max(envelope, 0.001))
            // Down at once, up gradually.
            gain = wanted < gain ? wanted : gain + (wanted - gain) * 0.1
            output += vDSP.clip(vDSP.multiply(gain, block), to: -1...1)
        }
        return output
    }
}
