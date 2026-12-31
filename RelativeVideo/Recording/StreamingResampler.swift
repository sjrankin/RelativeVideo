import Foundation

/// Changes the speed of mono audio the way a tape machine does: duration and pitch change together.
///
/// Uses windowed-sinc interpolation. When speeding up, the filter also removes the frequencies
/// that would otherwise alias. Audio can be supplied in pieces of any size.
struct StreamingResampler: Sendable {
    /// Input samples consumed for each output sample. Below 1 slows the sound down.
    let step: Double

    private let cutoff: Double
    private let halfWidth: Int
    private var history: [Float] = []
    /// Absolute index of `history[0]` in the input.
    private var historyStart = 0
    private var inputCount = 0
    private var outputCount = 0

    /// - Parameter timeScale: Output duration divided by input duration.
    init(timeScale: Double) {
        step = 1 / timeScale
        cutoff = min(1, timeScale)
        halfWidth = Int((8 / cutoff).rounded(.up))
    }

    mutating func process(_ input: [Float]) -> [Float] {
        history.append(contentsOf: input)
        inputCount += input.count
        return render(limit: inputCount - halfWidth)
    }

    /// Returns the samples still held back. Call once, after the last input.
    mutating func finish() -> [Float] {
        render(limit: inputCount)
    }

    /// Produces output samples whose position in the input is below `limit`.
    private mutating func render(limit: Int) -> [Float] {
        var output: [Float] = []
        while true {
            let position = Double(outputCount) * step
            guard position < Double(limit) else { break }
            output.append(sample(at: position))
            outputCount += 1
        }
        discardConsumedHistory()
        return output
    }

    private func sample(at position: Double) -> Float {
        let first = Int((position - Double(halfWidth)).rounded(.up))
        let last = Int((position + Double(halfWidth)).rounded(.down))
        var sum = 0.0
        var totalWeight = 0.0
        for index in first...last {
            let distance = position - Double(index)
            let x = Double.pi * cutoff * distance
            let sinc = x == 0 ? 1 : sin(x) / x
            let window = 0.5 + 0.5 * cos(Double.pi * distance / Double(halfWidth))
            let weight = sinc * window
            totalWeight += weight
            let local = index - historyStart
            if local >= 0, local < history.count {
                sum += weight * Double(history[local])
            }
        }
        return Float(sum / totalWeight)
    }

    private mutating func discardConsumedHistory() {
        let needed = Int(Double(outputCount) * step) - halfWidth - 1
        let excess = min(needed - historyStart, history.count)
        if excess > 0 {
            history.removeFirst(excess)
            historyStart += excess
        }
    }
}
