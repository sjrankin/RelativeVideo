import Accelerate

/// Changes how long mono audio lasts without changing its pitch.
///
/// Overlaps short windows of the input, nudging each one to the place where it best continues
/// the one before (waveform similarity overlap-add).
struct TimeStretcher: Sendable {
    /// Output duration divided by input duration.
    let stretch: Double

    /// Samples between windows in the output. Each window is twice this long.
    private let hop = 1024
    /// How far a window may be moved to find a good join.
    private let search = 512
    private let window: [Float]
    /// Input not yet used up, preceded at the start by silence.
    private var history: [Float]
    /// Absolute index in the input of `history[0]`.
    private var historyStart: Int
    private var inputCount = 0
    private var windowCount = 0
    private var outputCount = 0
    /// The second half of the last window, still to be mixed with the next one.
    private var tail: [Float]
    /// Where in the input the last window would have carried on.
    private var continuation: Int?

    init(stretch: Double) {
        self.stretch = stretch
        let length = 2 * hop
        window = (0..<length).map { Float(0.5 - 0.5 * cos(2 * .pi * Double($0) / Double(length))) }
        history = Array(repeating: 0, count: search)
        historyStart = -search
        tail = Array(repeating: 0, count: hop)
    }

    mutating func process(_ input: [Float]) -> [Float] {
        history.append(contentsOf: input)
        inputCount += input.count
        var output: [Float] = []
        while hasInputForNextWindow {
            output += nextWindow()
        }
        outputCount += output.count
        discardConsumedHistory()
        return output
    }

    /// Returns the rest of the output. Call once, after the last input.
    mutating func finish() -> [Float] {
        let wanted = Int((Double(inputCount) * stretch).rounded(.up))
        let missing = max(0, wanted - outputCount)
        var output: [Float] = []
        while output.count < missing {
            while !hasInputForNextWindow {
                history.append(contentsOf: repeatElement(0, count: 2 * hop))
            }
            output += nextWindow()
        }
        return Array(output.prefix(missing))
    }

    /// Where the next window is in the input before any nudging.
    private var position: Int {
        Int(Double(windowCount * hop) / stretch)
    }

    private var hasInputForNextWindow: Bool {
        let end = max(position + search + 2 * hop, (continuation ?? 0) + hop)
        return end <= historyStart + history.count
    }

    private mutating func nextWindow() -> [Float] {
        let start = position + bestOffset() - historyStart
        var output = [Float](repeating: 0, count: hop)
        for index in 0..<hop {
            output[index] = tail[index] + history[start + index] * window[index]
            tail[index] = history[start + hop + index] * window[hop + index]
        }
        continuation = start + historyStart + hop
        windowCount += 1
        return output
    }

    /// How far to move the next window so that it matches the audio it takes over from.
    private func bestOffset() -> Int {
        guard let continuation else { return 0 }
        var matches = [Float](repeating: 0, count: 2 * search + 1)
        history.withUnsafeBufferPointer { samples in
            guard let base = samples.baseAddress else { return }
            vDSP_conv(
                base + (position - search - historyStart), 1,
                base + (continuation - historyStart), 1,
                &matches, 1,
                vDSP_Length(matches.count), vDSP_Length(hop)
            )
        }
        let best = vDSP.indexOfMaximum(matches)
        return best.1 > 0 ? Int(best.0) - search : 0
    }

    private mutating func discardConsumedHistory() {
        let needed = min(position - search, continuation ?? 0)
        let excess = min(needed - historyStart, history.count)
        if excess > 0 {
            history.removeFirst(excess)
            historyStart += excess
        }
    }
}
