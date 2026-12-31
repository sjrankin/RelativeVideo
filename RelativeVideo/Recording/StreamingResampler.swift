import Accelerate

/// Changes the speed of mono audio the way a tape machine does: duration and pitch change together.
///
/// Uses windowed-sinc interpolation. When speeding up, the filter also removes the frequencies
/// that would otherwise alias. Audio can be supplied in pieces of any size.
///
/// This runs on the camera's queue, so it must stay far faster than real time even in a debug
/// build. The filter weights are therefore computed once, and Accelerate applies them.
struct StreamingResampler: Sendable {
    /// Output samples per `down` input samples.
    private let up: Int
    private let down: Int
    /// Input samples used on each side of an output sample's position.
    private let halfWidth: Int
    /// One set of filter weights for each position an output sample can have between two
    /// input samples.
    private let kernels: [[Float]]
    /// Input not yet used up, preceded at the start by silence.
    private var history: [Float]
    /// Absolute index in the input of `history[0]`.
    private var historyStart: Int
    private var inputCount = 0
    private var outputCount = 0

    /// - Parameter timeScale: Output duration divided by input duration. Must be a whole number
    ///   or one divided by a whole number.
    init(timeScale: Double) {
        let up = timeScale >= 1 ? Int(timeScale.rounded()) : 1
        let down = timeScale < 1 ? Int((1 / timeScale).rounded()) : 1
        let cutoff = 1 / Double(down)
        let halfWidth = 8 * down
        self.up = up
        self.down = down
        self.halfWidth = halfWidth
        kernels = (0..<up).map { phase in
            let weights = (-halfWidth...halfWidth).map { offset in
                let distance = Double(phase) / Double(up) - Double(offset)
                guard abs(distance) < Double(halfWidth) else { return 0.0 }
                let x = Double.pi * cutoff * distance
                let sinc = x == 0 ? 1 : sin(x) / x
                return sinc * (0.5 + 0.5 * cos(Double.pi * distance / Double(halfWidth)))
            }
            let total = weights.reduce(0, +)
            return weights.map { Float($0 / total) }
        }
        history = Array(repeating: 0, count: halfWidth)
        historyStart = -halfWidth
    }

    mutating func process(_ input: [Float]) -> [Float] {
        history.append(contentsOf: input)
        inputCount += input.count
        return render(limit: inputCount - halfWidth)
    }

    /// Returns the samples still held back. Call once, after the last input.
    mutating func finish() -> [Float] {
        history.append(contentsOf: repeatElement(0, count: halfWidth + 1))
        return render(limit: inputCount)
    }

    /// Produces output samples whose position in the input is below `limit`.
    private mutating func render(limit: Int) -> [Float] {
        // The number of output samples positioned below `limit`, rounded up.
        let end = (max(limit, 0) * up + down - 1) / down
        guard end > outputCount else { return [] }

        var output = [Float](repeating: 0, count: end - outputCount)
        let taps = vDSP_Length(2 * halfWidth + 1)
        history.withUnsafeBufferPointer { samples in
            output.withUnsafeMutableBufferPointer { result in
                guard let source = samples.baseAddress, let target = result.baseAddress else {
                    return
                }
                for index in 0..<result.count {
                    // The output sample's position in the input, in units of 1/up samples.
                    let position = (outputCount + index) * down
                    let first = position / up - halfWidth - historyStart
                    vDSP_dotpr(source + first, 1, kernels[position % up], 1, target + index, taps)
                }
            }
        }
        outputCount = end
        discardConsumedHistory()
        return output
    }

    private mutating func discardConsumedHistory() {
        let needed = outputCount * down / up - halfWidth
        let excess = min(needed - historyStart, history.count)
        if excess > 0 {
            history.removeFirst(excess)
            historyStart += excess
        }
    }
}
